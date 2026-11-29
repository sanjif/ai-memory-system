import 'server-only'
import { headers } from 'next/headers'

/** The public origin from request headers (Vercel sets x-forwarded-host and -proto). */
export function originFrom(h: Headers): string {
  const host = h.get('x-forwarded-host') ?? h.get('host') ?? 'localhost:3000'
  const local = host.startsWith('localhost') || host.startsWith('127.') || host.startsWith('[::1]')
  const proto = h.get('x-forwarded-proto') ?? (local ? 'http' : 'https')
  return `${proto}://${host}`
}

/** This app's public origin, for links in emails. */
export async function requestOrigin(): Promise<string> {
  return originFrom(await headers())
}
