import 'server-only'
import { DbContractError } from '@ai-memory/db'
import { currentUser } from './supabase/server'
import type { DbClient } from '@ai-memory/db/rpc'

/** A text/markdown export, authenticated by the session cookie only (SPEC §9.1). */
export async function markdownExport(read: (client: DbClient) => Promise<string>) {
  const { supabase, user } = await currentUser()
  if (!user)
    return new Response('Sign in first.\n', {
      status: 401,
      headers: { 'content-type': 'text/plain; charset=utf-8' },
    })
  try {
    const body = await read(supabase as unknown as DbClient)
    return new Response(body, {
      headers: { 'content-type': 'text/markdown; charset=utf-8', 'cache-control': 'private, no-store' },
    })
  } catch (e) {
    const message = e instanceof DbContractError ? e.userMessage : 'Export failed.'
    return new Response(`${message}\n`, {
      status: 500,
      headers: { 'content-type': 'text/plain; charset=utf-8' },
    })
  }
}
