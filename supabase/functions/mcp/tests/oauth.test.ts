// Integration tests against the local stack (SPEC §6.4): real OAuth 2.1 tokens from Supabase Auth,
// the real database, and the MCP handler served in-process. Needs `supabase start` with the OAuth
// server enabled (supabase/config.jsonc). Skipped when the local stack is not running.
//
// Each run signs up a fresh user and registers fresh clients through dynamic registration, so runs
// do not interfere. No secret key is used: the consent step is the user's own session, as on the
// sign-in app's consent page.
import { assert, assertEquals, assertMatch } from '@std/assert'
import { createHandler } from '../server.ts'
import { callTool, mcpRequest } from './_mcp.ts'

const API = Deno.env.get('SUPABASE_URL') ?? 'http://127.0.0.1:54321'
const AUTH = `${API}/auth/v1`
const REDIRECT = 'http://127.0.0.1:8787/callback'

async function localPublishableKey(): Promise<string | null> {
  const fromEnv = Deno.env.get('SUPABASE_PUBLISHABLE_KEY')
  if (fromEnv) return fromEnv
  try {
    const out = await new Deno.Command('supabase', {
      args: ['status', '-o', 'json'],
      stdout: 'piped',
      stderr: 'null',
    }).output()
    if (!out.success) return null
    return JSON.parse(new TextDecoder().decode(out.stdout)).PUBLISHABLE_KEY ?? null
  } catch {
    return null
  }
}

async function stackUp(): Promise<boolean> {
  try {
    const r = await fetch(`${AUTH}/.well-known/oauth-authorization-server`)
    const ok = r.ok
    await r.body?.cancel()
    return ok
  } catch {
    return false
  }
}

const KEY = await localPublishableKey()
const UP = KEY !== null && (await stackUp())

async function json(res: Response) {
  const text = await res.text()
  try {
    return JSON.parse(text)
  } catch {
    return text
  }
}

function b64url(bytes: Uint8Array) {
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '')
}

async function signUp(): Promise<string> {
  const email = `mcp-test-${crypto.randomUUID()}@example.com`
  const res = await fetch(`${AUTH}/signup`, {
    method: 'POST',
    headers: { apikey: KEY!, 'content-type': 'application/json' },
    body: JSON.stringify({ email, password: 'correct-horse-battery-staple' }),
  })
  const body = await json(res)
  if (!body.access_token) throw new Error(`signup failed: ${res.status} ${JSON.stringify(body)}`)
  return body.access_token
}

async function registerClient(name: string): Promise<string> {
  const res = await fetch(`${AUTH}/oauth/clients/register`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      client_name: name,
      redirect_uris: [REDIRECT],
      token_endpoint_auth_method: 'none',
      grant_types: ['authorization_code', 'refresh_token'],
      response_types: ['code'],
    }),
  })
  const body = await json(res)
  if (!body.client_id) throw new Error(`registration failed: ${res.status} ${JSON.stringify(body)}`)
  return body.client_id
}

/** Authorization-code flow with PKCE, consenting as the signed-in user. Returns the access token. */
async function authorize(clientId: string, session: string, resource: string): Promise<string> {
  const verifier = b64url(crypto.getRandomValues(new Uint8Array(32)))
  const challenge = b64url(
    new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier))),
  )
  const q = new URLSearchParams({
    response_type: 'code',
    client_id: clientId,
    redirect_uri: REDIRECT,
    code_challenge: challenge,
    code_challenge_method: 'S256',
    state: 'test',
    resource,
  })
  const auth = await fetch(`${AUTH}/oauth/authorize?${q}`, { redirect: 'manual' })
  await auth.body?.cancel()
  const location = auth.headers.get('location')
  if (!location) throw new Error(`authorize: ${auth.status}, no redirect`)
  const authorizationId = new URL(location).searchParams.get('authorization_id')
  if (!authorizationId) throw new Error(`authorize redirected to ${location}`)

  // The consent page first loads the request as the signed-in user, which binds it to that user.
  const details = await fetch(`${AUTH}/oauth/authorizations/${authorizationId}`, {
    headers: { apikey: KEY!, authorization: `Bearer ${session}` },
  })
  if (!details.ok) throw new Error(`authorization details: ${details.status} ${await details.text()}`)
  await details.body?.cancel()

  const consent = await fetch(`${AUTH}/oauth/authorizations/${authorizationId}/consent`, {
    method: 'POST',
    headers: { apikey: KEY!, authorization: `Bearer ${session}`, 'content-type': 'application/json' },
    body: JSON.stringify({ action: 'approve' }),
  })
  const consentBody = await json(consent)
  if (!consentBody.redirect_url) throw new Error(`consent: ${consent.status} ${JSON.stringify(consentBody)}`)
  const code = new URL(consentBody.redirect_url).searchParams.get('code')!

  const token = await fetch(`${AUTH}/oauth/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'authorization_code',
      code,
      redirect_uri: REDIRECT,
      client_id: clientId,
      code_verifier: verifier,
    }),
  })
  const tokenBody = await json(token)
  if (!tokenBody.access_token) throw new Error(`token: ${token.status} ${JSON.stringify(tokenBody)}`)
  return tokenBody.access_token
}

async function rest(path: string, token: string, init: RequestInit = {}) {
  const res = await fetch(`${API}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: KEY!,
      authorization: `Bearer ${token}`,
      'content-type': 'application/json',
      ...init.headers,
    },
  })
  return { status: res.status, body: await json(res) }
}

const mapClient = (session: string, clientId: string, actor: string) =>
  rest('rpc/map_oauth_client', session, {
    method: 'POST',
    body: JSON.stringify({ p_client_id: clientId, p_actor: actor, p_label: `${actor} (test)` }),
  })

Deno.test({
  name: 'MCP over real OAuth tokens on the local stack',
  ignore: !UP,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn(t) {
    Deno.env.set('SUPABASE_URL', API)
    Deno.env.set('SUPABASE_PUBLISHABLE_KEYS', JSON.stringify({ default: KEY }))

    // The handler runs in-process; the resource URL only has to be stable for the metadata and tokens.
    const url = 'http://127.0.0.1:8000/functions/v1/mcp'
    const handler = createHandler({ resourceServer: url, authorizationServer: AUTH, embedder: null })
    const fetcher = (req: Request) => handler(req)

    const session = await signUp()
    const [claudeId, chatgptId, strangerId] = await Promise.all([
      registerClient('Claude (test)'),
      registerClient('ChatGPT (test)'),
      registerClient('Unmapped (test)'),
    ])
    for (const [id, actor] of [
      [claudeId, 'claude'],
      [chatgptId, 'chatgpt'],
    ]) {
      const m = await mapClient(session, id, actor)
      assertEquals(m.status, 200, JSON.stringify(m.body))
    }
    const claude = await authorize(claudeId, session, url)
    const chatgpt = await authorize(chatgptId, session, url)
    const stranger = await authorize(strangerId, session, url)

    await t.step('no token: 401 with a WWW-Authenticate header pointing at the metadata', async () => {
      const r = await mcpRequest(fetcher, url, 'tools/list', {})
      assertEquals(r.status, 401)
      const www = r.headers.get('www-authenticate') ?? ''
      assertMatch(www, /^Bearer /)
      const metadataUrl = www.match(/resource_metadata="([^"]+)"/)?.[1]
      assert(metadataUrl, www)
      const meta = await handler(new Request(metadataUrl))
      assertEquals(meta.status, 200)
      const doc = await meta.json()
      assertEquals(doc.resource, url)
      assertEquals(doc.authorization_servers, [AUTH])
    })

    await t.step('a plain session token (no client_id) is refused', async () => {
      const r = await callTool(fetcher, url, 'my_plate', {}, session)
      assertEquals(r.body.code, 'CLIENT_ID_REQUIRED')
    })

    await t.step('whoami maps each token to its assistant', async () => {
      assertEquals((await callTool(fetcher, url, 'whoami', {}, claude)).body.actor, 'claude')
      assertEquals((await callTool(fetcher, url, 'whoami', {}, chatgpt)).body.actor, 'chatgpt')
    })

    let taskId = ''
    let noteId = ''
    await t.step('a row written through one client is read through the other, with updated_by', async () => {
      const cap = await callTool(
        fetcher,
        url,
        'capture',
        { source: 'self', tasks: [{ title: 'Send the Atlas brief' }], notes: [{ body: 'Pricing thoughts' }] },
        claude,
      )
      assertEquals(cap.isError, false, JSON.stringify(cap.body))
      taskId = cap.body.task_ids[0]
      noteId = cap.body.note_ids[0]
      const list = await callTool(fetcher, url, 'list_tasks', {}, chatgpt)
      const rows = (Array.isArray(list.body) ? list.body : (list.body.items ?? list.body.tasks)) as Array<
        Record<string, unknown>
      >
      const row = rows.find((r) => r.id === taskId)
      assert(row, JSON.stringify(list.body))
      assertEquals(row.updated_by, 'claude')
    })

    await t.step('capture from a transcript without confirmation is rejected', async () => {
      const r = await callTool(
        fetcher,
        url,
        'capture',
        { source: 'transcript', confirmed: false, tasks: [{ title: 'From the call' }] },
        claude,
      )
      assertEquals(r.body.code, 'CAPTURE_UNCONFIRMED')
    })

    await t.step('clobber guard: conflict, then force, for update_task and update_note', async () => {
      for (const [tool, id, patch] of [
        ['update_task', taskId, { title: 'Send the Atlas brief today' }],
        ['update_note', noteId, { body: 'Pricing thoughts, revised' }],
      ] as const) {
        const conflict = await callTool(fetcher, url, tool, { id, patch }, chatgpt)
        assertEquals(conflict.body.code, 'RECENT_EDIT_CONFLICT', tool)
        assertEquals(conflict.body.detail.updated_by, 'claude')
        const forced = await callTool(fetcher, url, tool, { id, patch, force: true }, chatgpt)
        assertEquals(forced.isError, false, `${tool}: ${JSON.stringify(forced.body)}`)
      }
    })

    await t.step('an unmapped client gets UNKNOWN_CLIENT and reads zero rows over REST', async () => {
      assertEquals((await callTool(fetcher, url, 'my_plate', {}, stranger)).body.code, 'UNKNOWN_CLIENT')
      const r = await rest('tasks?select=id', stranger)
      assertEquals(r.body, [])
    })

    await t.step('revoking one client stops it and leaves the other working', async () => {
      const rv = await rest('rpc/revoke_oauth_client', session, {
        method: 'POST',
        body: JSON.stringify({ p_client_id: chatgptId }),
      })
      assertEquals(rv.status, 200, JSON.stringify(rv.body))
      assertEquals((await callTool(fetcher, url, 'my_plate', {}, chatgpt)).body.code, 'CLIENT_REVOKED')
      assertEquals((await rest('tasks?select=id', chatgpt)).body, [])
      const still = await callTool(fetcher, url, 'complete_task', { id: taskId, force: true }, claude)
      assertEquals(still.isError, false, JSON.stringify(still.body))
    })

    await t.step('every tool is callable with a real token', async () => {
      const r = await mcpRequest(fetcher, url, 'tools/list', {}, claude)
      assertEquals(r.body.result.tools.length, 42)
      for (const name of [
        'hot_cache',
        'my_plate',
        'search',
        'get_preferences',
        'list_notes',
        'stale_tasks',
      ]) {
        const res = await callTool(fetcher, url, name, name === 'search' ? { query: 'pricing' } : {}, claude)
        assertEquals(res.isError, false, `${name}: ${JSON.stringify(res.body)}`)
      }
      const hot = await mcpRequest(fetcher, url, 'resources/read', { uri: 'memory://hot' }, claude)
      assert(typeof hot.body.result.contents[0].text === 'string')
    })
  },
})
