// Phase gate (SPEC §10): `pnpm gate <n>` runs the local checks for a phase and prints what is left
// for the hosted project, which needs Sanji's approval (ground rule 3) and is never run from here.
import { execSync } from 'node:child_process'
import { readdirSync, readFileSync, statSync } from 'node:fs'
import { join } from 'node:path'

const phase = Number(process.argv[2] ?? '1')
const results: { name: string; ok: boolean; note?: string }[] = []

function run(name: string, cmd: string) {
  process.stdout.write(`\n▶ ${name}\n  $ ${cmd}\n`)
  try {
    execSync(cmd, { stdio: 'inherit' })
    results.push({ name, ok: true })
  } catch {
    results.push({ name, ok: false })
  }
}

function check(name: string, fn: () => string | null) {
  const problem = fn()
  results.push({ name, ok: problem === null, note: problem ?? undefined })
}

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((f) => {
    const p = join(dir, f)
    return statSync(p).isDirectory() ? files(p) : [p]
  })
}

// The MCP function acts only with the caller's token (SPEC §6, §6.4).
const SECRET_PATTERNS = [/SECRET_KEY/, /SERVICE_ROLE/i, /sb_secret_/, /supabaseAdmin/, /auth\.admin/]
const noSecretKeyInMcp = () => {
  const hits = files('supabase/functions/mcp')
    .filter((f) => f.endsWith('.ts'))
    .flatMap((f) =>
      SECRET_PATTERNS.filter((re) => re.test(readFileSync(f, 'utf8'))).map((re) => `${f} matches ${re}`),
    )
  return hits.length ? hits.join('; ') : null
}

if (phase >= 1) {
  run('database tests (pgTAP)', 'supabase test db')
  run(
    'generated types match the committed file',
    'supabase gen types typescript --local | prettier --stdin-filepath packages/db/src/database.types.ts | diff -q - packages/db/src/database.types.ts',
  )
  run('supabase/functions/_shared in sync with packages/db', 'tsx scripts/sync-functions.ts --check')
  run('typecheck', 'pnpm typecheck')
  run('lint and format', 'pnpm lint')
  run('packages/db unit tests', 'pnpm -r test')
  check('no secret or service-role key in supabase/functions/mcp', noSecretKeyInMcp)
}
// The sign-in app holds only the publishable key (SPEC §9.1).
const noSecretKeyInAuthApp = () => {
  const hits = files('apps/auth')
    .filter((f) => !f.includes('node_modules') && !f.includes('.next') && /\.(ts|tsx)$/.test(f))
    .filter((f) => !f.includes('/tests/'))
    .flatMap((f) =>
      SECRET_PATTERNS.filter((re) => re.test(readFileSync(f, 'utf8'))).map((re) => `${f} matches ${re}`),
    )
  return hits.length ? hits.join('; ') : null
}
const exists = (path: string, what: string) => () => {
  try {
    statSync(path)
    return null
  } catch {
    return `${what} not built yet (${path})`
  }
}

if (phase >= 2) {
  run('MCP tests, including OAuth against the local stack', 'pnpm test:mcp')
  run(
    'sign-in app: Playwright (sign-in, consent, revoke, /api/tasks.md through the stock parser)',
    'pnpm test:auth',
  )
  check('no secret or service-role key in apps/auth', noSecretKeyInAuthApp)
  check('behavior spec and plugin (SPEC §7)', exists('packages/behavior-spec', 'packages/behavior-spec'))
  check('parity script (SPEC §7.4)', exists('scripts/parity-test.ts', 'scripts/parity-test.ts'))
}

console.log('\n── results ──')
for (const r of results) console.log(`${r.ok ? '✓' : '✗'} ${r.name}${r.note ? ` — ${r.note}` : ''}`)

const hosted: Record<number, string[]> = {
  1: [
    'supabase db push --remote --yes, then supabase migration list --remote shows nothing pending',
    'on the hosted project: anon reads nothing; direct writes as authenticated are denied on every table',
    'vector >= 0.8 and pgmq present (list_extensions)',
    'Security and Performance Advisors: no ERROR; each WARN listed in docs/DECISIONS.md',
  ],
  2: [
    'Cloudflare Worker ai-memory-auth deployed (OpenNext; two public Supabase values only, no secrets)',
    'Auth settings in the dashboard: Site URL + redirect URL, OAuth server on, email template (docs/RUNBOOK.md)',
    'supabase functions deploy mcp (verify_jwt false), then a call with no token returns 401 with the discovery header',
    'owner signs in once; new sign-ups off',
    'both assistants connected through the consent page; whoami from each; then dynamic registration off',
    'claude plugin validate; parity script (SPEC §7.4)',
  ],
}
console.log('\nHosted steps (after approval, not run by this script):')
for (const step of hosted[phase] ?? []) console.log(`  ○ ${step}`)

process.exit(results.every((r) => r.ok) ? 0 : 1)
