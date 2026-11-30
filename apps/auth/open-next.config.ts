import { defineCloudflareConfig } from '@opennextjs/cloudflare'

// Every page reads the session cookie, so nothing is statically cached: no R2 incremental cache.
export default defineCloudflareConfig({})
