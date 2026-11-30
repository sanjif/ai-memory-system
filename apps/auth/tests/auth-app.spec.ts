// SPEC §9.1 tests for the sign-in app, against the local stack. One owner per run; the steps share
// it, so they run in order.
import { expect, test, type Page } from '@playwright/test'
import { assertStockRoundTrip } from '../../../scripts/stock-parser.ts'
import {
  authorizeForTokens,
  authorizeThroughConsent,
  refresh,
  restAs,
  emailedLink,
  freshEmail,
  registerClient,
  requestCode,
  rpcAs,
  signIn,
  signInHere,
  type TestClient,
} from './_helpers'

test.describe.configure({ mode: 'serial' })

const email = freshEmail()
let page: Page
let claude: TestClient
let claudeToken = ''
let claudeRefresh = ''
let chatgptToken = ''

test.beforeAll(async ({ browser }) => {
  page = await browser.newPage()
})
test.afterAll(async () => {
  await page.close()
})

test('signed out, the home page and the assistants page send you to sign in', async ({ browser }) => {
  const p = await browser.newPage()
  await p.goto('/settings/assistants')
  await expect(p).toHaveURL(/\/auth\/login\?next=(%2F|\/)settings(%2F|\/)assistants/)
  const res = await p.request.get('/api/tasks.md')
  expect(res.status()).toBe(401)
  await p.close()
})

test('sign in with the emailed code and return to a relative next path only', async () => {
  await signIn(page, email, '/settings/assistants')
  await expect(page).toHaveURL(/\/settings\/assistants$/)
  await expect(page.getByRole('heading', { name: 'Connected assistants' })).toBeVisible()
  await expect(page.getByText('No assistant is connected yet.')).toBeVisible()
})

test('the emailed link signs in too, and an off-site next is ignored', async ({ browser }) => {
  const p = await browser.newPage()
  await p.goto(`/auth/login?next=${encodeURIComponent('//evil.example.com/x')}`)
  const since = await requestCode(p, email)
  await p.goto(await emailedLink(email, since))
  await expect(p).toHaveURL('http://127.0.0.1:3000/')
  await expect(p.getByText(`Signed in as ${email}`)).toBeVisible()
  await p.close()
})

test('a signed-out visitor to the consent page signs in and comes back to it', async ({ browser }) => {
  const client = await registerClient('Claude', 'https://claude.ai/api/mcp/auth_callback')
  const p = await browser.newPage()
  await p.goto(client.authorizeUrl)
  await expect(p).toHaveURL(/\/auth\/login\?next=(%2F|\/)oauth(%2F|\/)consent/)
  await signInHere(p, email)
  await expect(p).toHaveURL(/\/oauth\/consent\?authorization_id=/)
  await expect(p.getByText('This redirect belongs to')).toBeVisible()
  await p.getByRole('button', { name: 'Deny' }).click()
  await p.close()
})

test('a client on an allow-listed host is mapped to its assistant on approve', async () => {
  claude = await registerClient('Claude', 'https://claude.ai/api/mcp/auth_callback')
  const tokens = await authorizeForTokens(page, claude, async (p) => {
    await expect(p.getByTestId('redirect-host')).toHaveText('claude.ai')
    await expect(p.getByText('This redirect belongs to Claude')).toBeVisible()
    await expect(p.getByRole('radio')).toHaveCount(0)
    await p.getByRole('button', { name: 'Approve' }).click()
  })
  claudeToken = tokens.access_token
  claudeRefresh = tokens.refresh_token
  const who = await rpcAs(claudeToken, 'whoami')
  expect(who.status).toBe(200)
  expect(who.body.actor).toBe('claude')

  await page.goto('/settings/assistants')
  const row = page.locator(`[data-client-id="${claude.clientId}"]`)
  await expect(row).toContainText('Claude')
  await expect(row.getByTestId('status')).toHaveText('Active')
})

test('a client on an unlisted host gets a warning and no oauth_clients row', async () => {
  const stranger = await registerClient('Claude', 'https://evil.example.com/callback')
  const token = await authorizeThroughConsent(page, stranger, async (p) => {
    await expect(p.getByText('Unrecognised redirect host.')).toBeVisible()
    await expect(p.getByRole('radio')).toHaveCount(0)
    await p.getByRole('button', { name: 'Approve' }).click()
  })
  const who = await rpcAs(token, 'whoami')
  expect(who.body.message).toBe('UNKNOWN_CLIENT')
  const rows = await rpcAs(token, 'list_tasks')
  expect(rows.body.message).toBe('UNKNOWN_CLIENT')

  await page.goto('/settings/assistants')
  await expect(page.locator(`[data-client-id="${stranger.clientId}"]`)).toHaveCount(0)
  await expect(page.getByText('Other approved clients')).toBeVisible()
})

test('a loopback client must be told which assistant it is', async () => {
  const local = await registerClient('MCP Inspector', 'http://127.0.0.1:8787/callback')
  chatgptToken = await authorizeThroughConsent(page, local, async (p) => {
    await expect(p.getByText('Which assistant is this?')).toBeVisible()
    await p.getByRole('button', { name: 'Approve' }).click()
    await expect(p.getByText('Choose which assistant this is.')).toBeVisible()
    await p.getByLabel('ChatGPT').check()
    await p.getByRole('button', { name: 'Approve' }).click()
  })
  expect((await rpcAs(chatgptToken, 'whoami')).body.actor).toBe('chatgpt')
})

test('/api/tasks.md is the stock TASKS.md format and round-trips through the stock parser', async () => {
  const cap = await rpcAs(claudeToken, 'capture', {
    p_actor: 'claude',
    p_payload: { source: 'self', tasks: [{ title: 'Send the Atlas brief' }, { title: 'Book the venue' }] },
  })
  expect(cap.status, JSON.stringify(cap.body)).toBe(200)

  const res = await page.request.get('/api/tasks.md')
  expect(res.status()).toBe(200)
  expect(res.headers()['content-type']).toContain('text/markdown')
  const md = await res.text()
  const parsed = assertStockRoundTrip(md)
  expect(parsed.tasks['active']!.map((t) => t.title).sort()).toEqual([
    'Book the venue',
    'Send the Atlas brief',
  ])

  const hot = await page.request.get('/api/memory/hot.md')
  expect(hot.status()).toBe(200)
  expect(hot.headers()['content-type']).toContain('text/markdown')
})

test('revoking one assistant stops its calls and leaves the other working', async () => {
  await page.goto('/settings/assistants')
  const row = page.locator(`[data-client-id="${claude.clientId}"]`)
  await row.getByRole('button', { name: /Revoke/ }).click()
  await expect(row.getByTestId('status')).toContainText('Revoked')

  expect((await rpcAs(claudeToken, 'whoami')).body.message).toBe('CLIENT_REVOKED')
  expect((await rpcAs(claudeToken, 'list_tasks')).body.message).toBe('CLIENT_REVOKED')
  expect((await restAs(claudeToken, 'tasks?select=id')).body).toEqual([])
  expect(await refresh(claude, claudeRefresh)).toBeGreaterThanOrEqual(400)
  expect((await restAs(chatgptToken, 'tasks?select=id')).body).toHaveLength(2)
  expect((await rpcAs(chatgptToken, 'whoami')).body.actor).toBe('chatgpt')
})
