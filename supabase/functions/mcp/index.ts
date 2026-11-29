// The assistant access layer (SPEC §6): one stateless MCP endpoint at /functions/v1/mcp.
import { createHandler } from './server.ts'

Deno.serve(createHandler())
