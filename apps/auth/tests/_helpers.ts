import { execSync } from 'node:child_process'
import { createHash, randomBytes } from 'node:crypto'
import { expect, type Page } from '@playwright/test'

export const API = process.env.SUPABASE_URL ?? 'http://127.0.0.1:54321'
export const AUTH = `${API}/auth/v1`
const MAILPIT = process.env.MAILPIT_URL ?? 'http://127.0.0.1:54324'

export const KEY: string =
  process.env.SUPABASE_PUBLISHABLE_KEY ??
  JSON.parse(execSync('supabase status -o json', { stdio: ['ignore', 'pipe', 'ignore'] }).toString())
    .PUBLISHABLE_KEY

const b64url = (b: Buffer) => b.toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')

/** The newest email to `to` received after `since`, polling Mailpit. */
async function latestEmail(to: string, since: number) {
  for (let i = 0; i < 40; i++) {
    const list = await (
      await fetch(`${MAILPIT}/api/v1/search?query=${encodeURIComponent(`to:${to}`)}`)
    ).json()
    const msg = (list.messages ?? []).find((m: { Created: string }) => Date.parse(m.Created) >= since - 1000)
    if (msg) return (await fetch(`${MAILPIT}/api/v1/message/${msg.ID}`)).json() as Promise<{ Text: string }>
    await new Promise((r) => setTimeout(r, 250))
  }
  throw new Error(`no email to ${to}`)
}

/** Signs in through /auth/login with the emailed code; ends on `next` (or /). */
export async function signIn(page: Page, email: string, next?: string) {
  await page.goto(next ? `/auth/login?next=${encodeURIComponent(next)}` : '/auth/login')
  await signInHere(page, email)
}

let lastSend = 0

/** Fills the email step and asks for a code. Local Auth allows one email per address per second. */
export async function requestCode(page: Page, email: string): Promise<number> {
  const wait = lastSend + 1500 - Date.now()
  if (wait > 0) await new Promise((r) => setTimeout(r, wait))
  const since = Date.now()
  lastSend = since
  await page.getByLabel('Email').fill(email)
  await page.getByRole('button', { name: 'Email me a sign-in code' }).click()
  await expect(page.getByLabel('Code')).toBeVisible()
  return since
}

/** Completes the sign-in form on the current page. */
export async function signInHere(page: Page, email: string) {
  const since = await requestCode(page, email)
  const mail = await latestEmail(email, since)
  const code = mail.Text.match(/\b(\d{6})\b/)?.[1]
  if (!code) throw new Error(`no code in email: ${mail.Text}`)
  await page.getByLabel('Code').fill(code)
  await page.getByRole('button', { name: 'Sign in' }).click()
}

/** The sign-in link from the newest email, for the link path. */
export async function emailedLink(email: string, since: number) {
  const mail = await latestEmail(email, since)
  const link = mail.Text.match(/(http[^\s()]+\/auth\/v1\/verify[^\s()]+)/)?.[1]
  if (!link) throw new Error(`no link in email: ${mail.Text}`)
  return link
}

export type TestClient = { clientId: string; redirectUri: string; verifier: string; authorizeUrl: string }

/** Registers a client by dynamic registration and builds its PKCE authorization URL. */
export async function registerClient(name: string, redirectUri: string): Promise<TestClient> {
  const res = await fetch(`${AUTH}/oauth/clients/register`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      client_name: name,
      redirect_uris: [redirectUri],
      token_endpoint_auth_method: 'none',
      grant_types: ['authorization_code', 'refresh_token'],
      response_types: ['code'],
    }),
  })
  const body = await res.json()
  if (!body.client_id) throw new Error(`registration failed: ${res.status} ${JSON.stringify(body)}`)
  const verifier = b64url(randomBytes(32))
  const challenge = b64url(createHash('sha256').update(verifier).digest())
  const q = new URLSearchParams({
    response_type: 'code',
    client_id: body.client_id,
    redirect_uri: redirectUri,
    code_challenge: challenge,
    code_challenge_method: 'S256',
    state: 'pw',
  })
  return { clientId: body.client_id, redirectUri, verifier, authorizeUrl: `${AUTH}/oauth/authorize?${q}` }
}

/**
 * Walks the client's authorization through the consent page as the signed-in owner and returns the
 * access token. `consent` clicks whatever the test needs on the page; the client's redirect is
 * intercepted, since claude.ai and chatgpt.com are not reachable from the test.
 */
export async function authorizeThroughConsent(
  page: Page,
  client: TestClient,
  consent: (page: Page) => Promise<void>,
): Promise<string> {
  return (await authorizeForTokens(page, client, consent)).access_token
}

export async function authorizeForTokens(
  page: Page,
  client: TestClient,
  consent: (page: Page) => Promise<void>,
): Promise<{ access_token: string; refresh_token: string }> {
  const redirect = new URL(client.redirectUri)
  let callback: URL | null = null
  await page.route(`${redirect.origin}/**`, async (route) => {
    callback = new URL(route.request().url())
    await route.fulfill({ status: 200, contentType: 'text/plain', body: 'callback reached' })
  })
  await page.goto(client.authorizeUrl)
  await expect(page).toHaveURL(/\/oauth\/consent\?authorization_id=/)
  await consent(page)
  await expect.poll(() => callback?.toString() ?? '', { timeout: 15_000 }).toContain('code=')
  await page.unroute(`${redirect.origin}/**`)
  const code = (callback as URL | null)!.searchParams.get('code')!

  const token = await fetch(`${AUTH}/oauth/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'authorization_code',
      code,
      redirect_uri: client.redirectUri,
      client_id: client.clientId,
      code_verifier: client.verifier,
    }),
  })
  const body = await token.json()
  if (!body.access_token) throw new Error(`token: ${token.status} ${JSON.stringify(body)}`)
  return body
}

/** Exchanges a refresh token; returns the HTTP status. */
export async function refresh(client: TestClient, refreshToken: string): Promise<number> {
  const res = await fetch(`${AUTH}/oauth/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'refresh_token',
      refresh_token: refreshToken,
      client_id: client.clientId,
    }),
  })
  await res.body?.cancel()
  return res.status
}

/** Reads a table through the Data API as an OAuth client. */
export async function restAs(token: string, path: string) {
  const res = await fetch(`${API}/rest/v1/${path}`, {
    headers: { apikey: KEY, authorization: `Bearer ${token}` },
  })
  return { status: res.status, body: await res.json() }
}

/** Calls a database function as an OAuth client, the way the MCP server does. */
export async function rpcAs(token: string, fn: string, args: Record<string, unknown> = {}) {
  const res = await fetch(`${API}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: { apikey: KEY, authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify(args),
  })
  const text = await res.text()
  return { status: res.status, body: text ? JSON.parse(text) : null }
}

export const freshEmail = () => `owner-${Date.now()}-${randomBytes(3).toString('hex')}@example.com`
