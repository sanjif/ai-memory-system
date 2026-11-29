// Which assistant a redirect URI belongs to (SPEC §9.1 "Choosing the assistant on the consent page").
// The client's self-declared name never decides anything: any client can call itself Claude.
// Entries come from each vendor's connector documentation, checked 2026-11-29 (docs/DECISIONS.md):
// - Claude: https://claude.com/docs/connectors/building/authentication
// - ChatGPT: https://developers.openai.com/plugins/build/auth
// An entry matches on the exact origin and either an exact path or a path prefix.

export type Actor = 'claude' | 'chatgpt'

type Entry = { actor: Actor; origin: string; path?: string; pathPrefix?: string; source: string }

export const ASSISTANT_REDIRECTS: readonly Entry[] = [
  {
    actor: 'claude',
    origin: 'https://claude.ai',
    path: '/api/mcp/auth_callback',
    source: 'claude.ai web, desktop, mobile and Cowork connectors',
  },
  {
    actor: 'chatgpt',
    origin: 'https://chatgpt.com',
    path: '/connector_platform_oauth_redirect',
    source: 'ChatGPT connectors (stable redirect)',
  },
  {
    actor: 'chatgpt',
    origin: 'https://chatgpt.com',
    pathPrefix: '/connector/oauth/',
    source: 'ChatGPT connectors (per-callback redirect)',
  },
]

const LOOPBACK_HOSTS = new Set(['localhost', '127.0.0.1', '[::1]'])

export type RedirectKind =
  | { kind: 'assistant'; actor: Actor; host: string }
  | { kind: 'loopback'; host: string }
  | { kind: 'unknown'; host: string }

export function classifyRedirect(redirectUri: string): RedirectKind {
  let url: URL
  try {
    url = new URL(redirectUri)
  } catch {
    return { kind: 'unknown', host: redirectUri }
  }
  const host = url.host
  if (url.protocol === 'http:' && LOOPBACK_HOSTS.has(url.hostname)) return { kind: 'loopback', host }
  if (url.username || url.password) return { kind: 'unknown', host }
  for (const e of ASSISTANT_REDIRECTS) {
    if (url.origin !== e.origin) continue
    if (e.path !== undefined && url.pathname === e.path) return { kind: 'assistant', actor: e.actor, host }
    if (
      e.pathPrefix !== undefined &&
      url.pathname.startsWith(e.pathPrefix) &&
      url.pathname.length > e.pathPrefix.length
    )
      return { kind: 'assistant', actor: e.actor, host }
  }
  return { kind: 'unknown', host }
}

/** The actor to record on approval, or null when the client must stay unmapped. */
export function actorForApproval(kind: RedirectKind, chosen: string | null): Actor | null {
  if (kind.kind === 'assistant') return kind.actor
  if (kind.kind === 'loopback') return chosen === 'claude' || chosen === 'chatgpt' ? chosen : null
  return null
}
