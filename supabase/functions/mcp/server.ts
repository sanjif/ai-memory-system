// MCP server wiring (SPEC §6.1). Discovery and token checks come from @supabase/server; tools act
// only with the caller's token, so RLS applies to everything. No secret or service-role key here.
import { pipeline } from '@supabase/middleware'
import { withOAuthProtectedResource, withSupabase } from '@supabase/server'
import { createMcpHandler, McpServer } from '@modelcontextprotocol/server'
import type { Database } from '../_shared/database.types.ts'
import { ToolInputs } from '../_shared/schemas.ts'
import { DbContractError } from '../_shared/errors.ts'
import { call, type DbClient } from '../_shared/rpc.ts'
import { providerFromEnv, type EmbeddingProvider } from '../_shared/embedding.ts'
import { TOOLS, TOOL_NAMES, type Actor, type ToolContext } from './tools.ts'

export const SERVER_INFO = { name: 'memory', version: '0.1.0' } as const

export interface BuildOptions {
  client: DbClient
  /** The verified token's client_id claim. Null for a plain session token, which this endpoint refuses. */
  clientId: string | null
  embedder?: EmbeddingProvider | null
}

/** A tool result carrying a structured error the assistant can show: { code, user_message, detail }. */
export function toolError(err: unknown) {
  const e =
    err instanceof DbContractError
      ? err
      : new DbContractError('DB_ERROR', { message: err instanceof Error ? err.message : String(err) })
  const body = { code: e.code, user_message: e.userMessage, detail: e.detail ?? null }
  return { isError: true, content: [{ type: 'text' as const, text: JSON.stringify(body) }] }
}

function toolResult(data: unknown) {
  return { content: [{ type: 'text' as const, text: JSON.stringify(data ?? null) }] }
}

/** Resolves the actor once per request. Assistants must come through OAuth, so a token with no client_id is refused. */
export function actorResolver(client: DbClient, clientId: string | null): () => Promise<Actor> {
  let pending: Promise<Actor> | undefined
  return () => {
    pending ??= (async () => {
      if (!clientId) throw new DbContractError('CLIENT_ID_REQUIRED')
      const me = (await call(client, 'whoami', {})) as { actor: Actor }
      return me.actor
    })()
    return pending
  }
}

export function buildServer({ client, clientId, embedder = null }: BuildOptions): McpServer {
  const server = new McpServer(SERVER_INFO)
  const actor = actorResolver(client, clientId)
  const ctx: ToolContext = { client, actor, embedder }

  for (const name of TOOL_NAMES) {
    const def = TOOLS[name]
    server.registerTool(
      name,
      {
        description: def.description,
        inputSchema: ToolInputs[name],
        annotations: {
          readOnlyHint: def.readOnly,
          destructiveHint: false,
          idempotentHint: def.idempotent ?? false,
          openWorldHint: false,
        },
      },
      async (input: unknown) => {
        try {
          // Every call checks the connection first, reads included, so an unmapped or revoked
          // client gets a clear code instead of an empty result.
          await actor()
          // eslint-disable-next-line @typescript-eslint/no-explicit-any -- the input was validated against this tool’s own schema
          return toolResult(await (def.run as (i: any, c: ToolContext) => Promise<unknown>)(input, ctx))
        } catch (err) {
          return toolError(err)
        }
      },
    )
  }

  server.registerResource(
    'hot',
    'memory://hot',
    {
      title: 'Hot cache',
      description: 'What the user is working on now, as markdown',
      mimeType: 'text/markdown',
    },
    async (uri) => {
      await actor()
      const text = (await call(client, 'export_hot_md', {})) as string
      return { contents: [{ uri: uri.href, mimeType: 'text/markdown', text }] }
    },
  )
  server.registerResource(
    'plate',
    'memory://plate',
    {
      title: 'My plate',
      description: 'Open tasks grouped by urgency, as JSON',
      mimeType: 'application/json',
    },
    async (uri) => {
      await actor()
      const plate = await call(client, 'my_plate', {})
      return { contents: [{ uri: uri.href, mimeType: 'application/json', text: JSON.stringify(plate) }] }
    },
  )

  return server
}

export interface HandlerOptions {
  /** Overrides for running outside Edge Functions (tests); on Edge Functions both URLs are derived. */
  resourceServer?: string
  authorizationServer?: string
  embedder?: EmbeddingProvider | null
}

export function createHandler(opts: HandlerOptions = {}): (req: Request) => Promise<Response> {
  const issuer = opts.authorizationServer ?? Deno.env.get('MCP_AUTH_ISSUER')
  const embedder = opts.embedder !== undefined ? opts.embedder : providerFromEnv((k) => Deno.env.get(k))
  return pipeline(
    [
      withOAuthProtectedResource({
        ...(opts.resourceServer ? { resourceServer: opts.resourceServer } : {}),
        // MCP_AUTH_ISSUER is set only if the project gets a custom domain (SPEC §6.5).
        ...(issuer ? { authorizationServer: issuer } : {}),
      }),
      withSupabase<Database>({ auth: 'user' }),
    ],
    async (req, { supabase, jwtClaims }) => {
      const clientId = typeof jwtClaims?.client_id === 'string' ? jwtClaims.client_id : null
      const handler = createMcpHandler(
        () => buildServer({ client: supabase as DbClient, clientId, embedder }),
        { onerror: (error) => console.error('MCP request failed', error) },
      )
      return handler.fetch(req)
    },
  )
}
