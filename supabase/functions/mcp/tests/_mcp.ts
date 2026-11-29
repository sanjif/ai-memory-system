/* eslint-disable @typescript-eslint/no-explicit-any -- test helper over untyped JSON-RPC bodies */
// Test helper: one JSON-RPC call to an MCP fetch handler or URL, unwrapping an SSE answer.
let rpcId = 0

export type Fetcher = (req: Request) => Promise<Response>

export async function mcpRequest(
  fetcher: Fetcher,
  url: string,
  method: string,
  params: unknown,
  token?: string,
): Promise<{ status: number; headers: Headers; body: any }> {
  const res = await fetcher(
    new Request(url, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        accept: 'application/json, text/event-stream',
        'mcp-protocol-version': '2025-06-18',
        ...(token ? { authorization: `Bearer ${token}` } : {}),
      },
      body: JSON.stringify({ jsonrpc: '2.0', id: ++rpcId, method, params }),
    }),
  )
  const text = await res.text()
  const payload = res.headers.get('content-type')?.includes('text/event-stream')
    ? (text
        .split('\n')
        .filter((l) => l.startsWith('data:'))
        .map((l) => l.slice(5).trim())
        .pop() ?? 'null')
    : text
  let body: any = null
  try {
    body = JSON.parse(payload)
  } catch {
    body = payload
  }
  return { status: res.status, headers: res.headers, body }
}

/** Calls a tool and parses its JSON text result. */
export async function callTool(fetcher: Fetcher, url: string, name: string, args: unknown, token?: string) {
  const r = await mcpRequest(fetcher, url, 'tools/call', { name, arguments: args }, token)
  if (!r.body?.result) throw new Error(`tools/call ${name}: ${r.status} ${JSON.stringify(r.body)}`)
  return { isError: r.body.result.isError === true, body: JSON.parse(r.body.result.content[0].text) }
}
