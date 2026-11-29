import { rpc } from '@ai-memory/db'
import { markdownExport } from '@/lib/markdown-route'

export function GET() {
  return markdownExport((client) => rpc.exportTasksMd(client, {}))
}
