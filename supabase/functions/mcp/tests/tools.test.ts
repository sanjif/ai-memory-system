// Unit tests: drive the MCP server over HTTP with a fake database client and check the RPC each
// tool makes. No network or database. Run with `pnpm test:mcp`.
import { assert, assertEquals, assertExists } from '@std/assert'
import { createMcpHandler } from '@modelcontextprotocol/server'
import { buildServer } from '../server.ts'
import { TOOL_NAMES } from '../tools.ts'
import { ToolInputs, PHASE_4_RENDER_TOOLS } from '../../_shared/schemas.ts'
import type { DbClient } from '../../_shared/rpc.ts'
import type { EmbeddingProvider } from '../../_shared/embedding.ts'

type Call = { fn: string; args: Record<string, unknown> }
type Responder = (fn: string, args: Record<string, unknown>) => { data?: unknown; error?: unknown }

function fakeClient(respond: Responder = () => ({ data: { ok: true } })) {
  const calls: Call[] = []
  const client = {
    rpc(fn: string, args: Record<string, unknown>) {
      calls.push({ fn, args })
      if (fn === 'whoami')
        return Promise.resolve({ data: { user_id: 'u', client_id: 'c', actor: 'claude' }, error: null })
      const r = respond(fn, args)
      return Promise.resolve({ data: r.data ?? null, error: r.error ?? null })
    },
  } as unknown as DbClient
  return { client, calls }
}

let rpcId = 0
async function mcp(
  client: DbClient,
  method: string,
  params: unknown,
  opts: { clientId?: string | null; embedder?: EmbeddingProvider | null } = {},
) {
  const handler = createMcpHandler(() =>
    buildServer({
      client,
      clientId: opts.clientId === undefined ? 'client-1' : opts.clientId,
      embedder: opts.embedder,
    }),
  )
  const res = await handler.fetch(
    new Request('http://localhost/mcp', {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        accept: 'application/json, text/event-stream',
        'mcp-protocol-version': '2025-06-18',
      },
      body: JSON.stringify({ jsonrpc: '2.0', id: ++rpcId, method, params }),
    }),
  )
  const text = await res.text()
  // Streamable HTTP may answer as SSE; take the last data line.
  const payload = res.headers.get('content-type')?.includes('text/event-stream')
    ? text
        .split('\n')
        .filter((l) => l.startsWith('data:'))
        .map((l) => l.slice(5).trim())
        .pop()!
    : text
  return JSON.parse(payload)
}

async function callTool(client: DbClient, name: string, args: unknown, opts = {}) {
  const res = await mcp(client, 'tools/call', { name, arguments: args }, opts)
  assertExists(res.result, `tools/call ${name} returned ${JSON.stringify(res)}`)
  const text = res.result.content[0].text as string
  return { isError: res.result.isError === true, body: JSON.parse(text) }
}

const ID = '00000000-0000-4000-8000-000000000001'
const ID2 = '00000000-0000-4000-8000-000000000002'

Deno.test('tools/list exposes every Phase 1-3 tool from the spec, with read-only hints', async () => {
  const { client } = fakeClient()
  const res = await mcp(client, 'tools/list', {})
  const tools = res.result.tools as Array<{ name: string; annotations?: { readOnlyHint?: boolean } }>
  const names = tools.map((t) => t.name).sort()
  assertEquals(names, Object.keys(ToolInputs).sort())
  assertEquals(names.length, 42)
  for (const r of PHASE_4_RENDER_TOOLS) assert(!names.includes(r), `${r} is a Phase 4 tool`)
  const ro = (n: string) => tools.find((t) => t.name === n)!.annotations?.readOnlyHint
  for (const n of [
    'hot_cache',
    'my_plate',
    'search',
    'related',
    'agenda_for',
    'list_tasks',
    'get_preferences',
  ]) {
    assertEquals(ro(n), true, n)
  }
  for (const n of ['capture', 'complete_task', 'update_note', 'set_preferences', 'merge_people']) {
    assertEquals(ro(n), false, n)
  }
})

Deno.test('writes pass the actor from whoami, never from the input', async () => {
  const { client, calls } = fakeClient()
  const r = await callTool(client, 'capture', { source: 'self', notes: [{ body: 'hello' }] })
  assertEquals(r.isError, false)
  const cap = calls.find((c) => c.fn === 'capture')!
  assertEquals(cap.args.p_actor, 'claude')
  assertEquals((cap.args.p_payload as { notes: unknown[] }).notes.length, 1)
  // whoami is called once per request even when a tool needs the actor twice.
  assertEquals(calls.filter((c) => c.fn === 'whoami').length, 1)
})

Deno.test('an extra actor field in the input is rejected by the schema', async () => {
  const { client, calls } = fakeClient()
  const r = await mcp(client, 'tools/call', {
    name: 'set_preferences',
    arguments: { timezone: 'Europe/London', actor: 'chatgpt' },
  })
  const failed = r.error !== undefined || r.result?.isError === true
  assert(failed, JSON.stringify(r))
  assertEquals(calls.filter((c) => c.fn === 'set_preferences').length, 0)
})

Deno.test('a token without client_id is refused with CLIENT_ID_REQUIRED, reads included', async () => {
  const { client, calls } = fakeClient()
  for (const name of ['my_plate', 'capture']) {
    const r = await callTool(client, name, name === 'capture' ? { notes: [{ body: 'x' }] } : {}, {
      clientId: null,
    })
    assertEquals(r.isError, true)
    assertEquals(r.body.code, 'CLIENT_ID_REQUIRED')
  }
  assertEquals(calls.length, 0)
})

Deno.test('contract errors come back as { code, user_message, detail }', async () => {
  const { client } = fakeClient((fn) =>
    fn === 'update_task'
      ? {
          error: {
            code: 'P0001',
            message: 'RECENT_EDIT_CONFLICT',
            details: JSON.stringify({ updated_by: 'chatgpt', updated_at: '2026-11-29T10:00:00Z' }),
          },
        }
      : { data: { ok: true } },
  )
  const r = await callTool(client, 'update_task', { id: ID, patch: { title: 'New' } })
  assertEquals(r.isError, true)
  assertEquals(r.body.code, 'RECENT_EDIT_CONFLICT')
  assertEquals(r.body.detail, { updated_by: 'chatgpt', updated_at: '2026-11-29T10:00:00Z' })
  assert(typeof r.body.user_message === 'string' && r.body.user_message.length > 0)
})

Deno.test('unknown database errors are DB_ERROR, not a crash', async () => {
  const { client } = fakeClient(() => ({ error: { code: '42501', message: 'permission denied' } }))
  const r = await callTool(client, 'list_people', {})
  assertEquals(r.isError, true)
  assertEquals(r.body.code, 'DB_ERROR')
})

Deno.test('force is passed through on the clobber-guarded tools', async () => {
  const { client, calls } = fakeClient()
  await callTool(client, 'update_task', { id: ID, patch: { due_date: null }, force: true })
  await callTool(client, 'update_note', { id: ID, patch: { body: 'b' } })
  await callTool(client, 'complete_task', { id: ID, force: true })
  assertEquals(calls.find((c) => c.fn === 'update_task')!.args, {
    p_id: ID,
    p_patch: { due_date: null },
    p_force: true,
    p_actor: 'claude',
  })
  assertEquals(calls.find((c) => c.fn === 'update_note')!.args.p_force, false)
  assertEquals(calls.find((c) => c.fn === 'complete_task')!.args.p_force, true)
})

Deno.test('close_agenda_items splits discussed items into ids and outcomes', async () => {
  const { client, calls } = fakeClient()
  await callTool(client, 'close_agenda_items', {
    person_id: ID,
    discussed: [{ id: ID2, outcome: 'agreed' }],
    deferred: [],
  })
  assertEquals(calls.find((c) => c.fn === 'close_agenda_items')!.args, {
    p_person_id: ID,
    p_discussed: [ID2],
    p_outcomes: ['agreed'],
    p_deferred: [],
    p_actor: 'claude',
  })
})

Deno.test(
  'search ranks on full text when no embedder is configured, and embeds the query when one is',
  async () => {
    const { client, calls } = fakeClient(() => ({ data: [] }))
    await callTool(client, 'search', { query: 'pricing' }, { embedder: null })
    let args = calls.find((c) => c.fn === 'hybrid_search')!.args
    assertEquals(args, { p_query: 'pricing', p_limit: 10, p_include_archived: false })

    const embedder: EmbeddingProvider = {
      name: 'openai',
      dimensions: 3,
      embed: (t) => Promise.resolve(t.map(() => [0.1, 0.2, 0.3])),
    }
    const second = fakeClient(() => ({ data: [] }))
    await callTool(second.client, 'search', { query: 'pricing', include_archived: true }, { embedder })
    args = second.calls.find((c) => c.fn === 'hybrid_search')!.args
    assertEquals(args.p_query_embedding, '[0.1,0.2,0.3]')
    assertEquals(args.p_include_archived, true)
  },
)

Deno.test('diff_external_tasks embeds incoming titles when an embedder is configured', async () => {
  const embedder: EmbeddingProvider = {
    name: 'openai',
    dimensions: 2,
    embed: (t) => Promise.resolve(t.map(() => [1, 0])),
  }
  const { client, calls } = fakeClient(() => ({ data: { new: [] } }))
  await callTool(
    client,
    'diff_external_tasks',
    { source: 'linear', incoming: [{ external_id: 'L-1', title: 'Ship' }] },
    { embedder },
  )
  const args = calls.find((c) => c.fn === 'diff_external_tasks')!.args
  assertEquals(args.p_incoming, [{ external_id: 'L-1', title: 'Ship', embedding: '[1,0]' }])
})

Deno.test('every tool maps to a granted database function', async () => {
  // Minimal valid input per tool; the call must reach exactly one non-whoami RPC.
  const inputs: Record<string, unknown> = {
    whoami: {},
    hot_cache: {},
    decode: { tokens: ['JK'] },
    capture: { notes: [{ body: 'x' }] },
    complete_task: { id: ID },
    cancel_task: { id: ID, reason: 'r' },
    set_task_status: { id: ID, status: 'waiting' },
    update_task: { id: ID, patch: { title: 't' } },
    my_plate: {},
    stale_tasks: {},
    stale_seeds: { days: 10 },
    stale_agenda_items: {},
    diff_external_tasks: { source: 'linear', incoming: [] },
    search: { query: 'q' },
    related: { type: 'person', id: ID },
    upsert_person: { full_name: 'Jane Kim', nicknames: ['JK'] },
    upsert_project: { name: 'Atlas' },
    upsert_glossary: { term: 'ARR', kind: 'acronym', meaning: 'Annual recurring revenue' },
    merge_people: { keep_id: ID, drop_id: ID2 },
    close_project: { id: ID, status: 'completed', reason: 'done', open_task_policy: 'someday' },
    set_idea_stage: { note_id: ID, stage: 'exploring' },
    update_note: { id: ID, patch: { body: 'b' } },
    archive_note: { id: ID },
    restore_note: { id: ID },
    link_note: { note_id: ID, target_type: 'person', target_id: ID2 },
    unlink_note: { note_id: ID, target_type: 'person', target_id: ID2 },
    set_preferences: { offer_reminders: false },
    add_agenda_item: { person_id: ID, body: 'raise x' },
    agenda_for: { person_id: ID },
    close_agenda_items: { person_id: ID },
    drop_agenda_item: { id: ID, reason: 'moot' },
    snooze_reminder: { id: ID, until: '2026-12-03T09:00:00-05:00' },
    dismiss_reminder: { id: ID },
    update_reminder: { id: ID, patch: { recurrence: null } },
    list_tasks: { statuses: ['active'] },
    list_notes: { kind: 'idea' },
    get_note: { id: ID },
    list_people: {},
    list_projects: { include_closed: true },
    list_glossary: {},
    list_reminders: {},
    get_preferences: {},
  }
  assertEquals(Object.keys(inputs).sort(), [...TOOL_NAMES].sort())
  const expectedFn: Record<string, string> = { search: 'hybrid_search' }
  for (const name of TOOL_NAMES) {
    const { client, calls } = fakeClient()
    const r = await callTool(client, name, inputs[name])
    assertEquals(r.isError, false, `${name}: ${JSON.stringify(r.body)}`)
    const fns = calls.map((c) => c.fn).filter((f) => f !== 'whoami')
    if (name === 'whoami') assertEquals(fns, [])
    else assertEquals(fns, [expectedFn[name] ?? name], name)
  }
})

Deno.test('resources memory://hot and memory://plate are readable', async () => {
  const { client } = fakeClient((fn) => (fn === 'export_hot_md' ? { data: '# Hot\n' } : { data: [] }))
  const list = await mcp(client, 'resources/list', {})
  const uris = (list.result.resources as Array<{ uri: string }>).map((r) => r.uri).sort()
  assertEquals(uris, ['memory://hot', 'memory://plate'])
  const hot = await mcp(client, 'resources/read', { uri: 'memory://hot' })
  assertEquals(hot.result.contents[0].text, '# Hot\n')
})
