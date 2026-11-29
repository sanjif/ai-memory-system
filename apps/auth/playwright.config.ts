import { defineConfig } from '@playwright/test'

// Runs against the local stack (`supabase start`) and a production build of this app on :3000,
// which is the local Auth site_url (supabase/config.jsonc). SPEC §9.1 tests.
export default defineConfig({
  testDir: './tests',
  fullyParallel: false,
  workers: 1,
  timeout: 60_000,
  use: { baseURL: 'http://127.0.0.1:3000', trace: 'off' },
  webServer: {
    command: 'pnpm build && pnpm start --hostname 127.0.0.1 --port 3000',
    url: 'http://127.0.0.1:3000/auth/login',
    reuseExistingServer: true,
    timeout: 180_000,
  },
})
