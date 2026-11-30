/**
 * Returns `next` if it is a same-origin relative path, else `fallback`. Used after sign-in so a
 * crafted link cannot send the owner to another site (SPEC §9.1 "validated relative next path").
 */
export function safeNext(next: string | null | undefined, fallback = '/'): string {
  if (!next || typeof next !== 'string') return fallback
  if (!next.startsWith('/') || next.startsWith('//') || next.startsWith('/\\')) return fallback
  if (/[\u0000-\u001f]/.test(next)) return fallback
  try {
    const url = new URL(next, 'http://local.invalid')
    if (url.origin !== 'http://local.invalid') return fallback
    return url.pathname + url.search + url.hash
  } catch {
    return fallback
  }
}
