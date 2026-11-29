// Copies the runtime-neutral modules of packages/db into supabase/functions/_shared (SPEC §5).
// Edge Functions deploy only what is under supabase/functions, so the MCP function cannot import
// the workspace package directly. The copies are committed and must not be edited by hand:
// `pnpm check:functions` (part of the gate) fails when they drift from packages/db.
import { readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs'
import { join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..')
const src = join(root, 'packages/db/src')
const dest = join(root, 'supabase/functions/_shared')

/** Files the Deno function needs. Bare imports (zod, @supabase/supabase-js) resolve through deno.json. */
export const SHARED_FILES = [
  'database.types.ts',
  'errors.ts',
  'schemas.ts',
  'rpc.ts',
  'embedding.ts',
] as const

const header = (file: string) =>
  `// GENERATED from packages/db/src/${file} by scripts/sync-functions.ts. Do not edit; run \`pnpm sync:functions\`.\n`

const check = process.argv.includes('--check')
const drift: string[] = []

mkdirSync(dest, { recursive: true })
for (const file of SHARED_FILES) {
  const want = header(file) + readFileSync(join(src, file), 'utf8')
  const target = join(dest, file)
  const have = existsSync(target) ? readFileSync(target, 'utf8') : null
  if (have === want) continue
  if (check) drift.push(file)
  else writeFileSync(target, want)
}

if (check && drift.length > 0) {
  console.error(`supabase/functions/_shared is out of date: ${drift.join(', ')}. Run pnpm sync:functions.`)
  process.exit(1)
}
console.log(check ? 'supabase/functions/_shared is in sync.' : 'Synced supabase/functions/_shared.')
