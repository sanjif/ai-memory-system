import Link from 'next/link'
import { redirect } from 'next/navigation'
import { Card, Notice } from '@/components/ui'
import { currentUser } from '@/lib/supabase/server'
import { RevokeButton } from './revoke-button'

const ACTOR_NAME = { claude: 'Claude', chatgpt: 'ChatGPT' } as const

function when(ts: string | null) {
  return ts ? new Date(ts).toLocaleString('en-US', { dateStyle: 'medium', timeStyle: 'short' }) : ''
}

export default async function AssistantsPage() {
  const { supabase, user } = await currentUser()
  if (!user) redirect('/auth/login?next=/settings/assistants')

  const [{ data: clients, error }, { data: grants }] = await Promise.all([
    supabase
      .from('oauth_clients')
      .select('client_id, actor, label, created_at, revoked_at')
      .order('created_at'),
    supabase.auth.oauth.listGrants(),
  ])
  const mappedIds = new Set((clients ?? []).map((c) => c.client_id))
  const unmapped = (grants ?? []).filter((g) => !mappedIds.has(g.client.id))

  return (
    <>
      <Link href="/" className="text-sm text-accent">
        ← Home
      </Link>
      <Card>
        <h1 className="mb-1 text-xl font-semibold">Connected assistants</h1>
        <p className="mb-5 text-sm text-muted">
          Each assistant has its own grant. Revoking one stops it at once and leaves the other working.
        </p>
        {error && <Notice tone="error">{error.message}</Notice>}
        {clients && clients.length === 0 && <Notice>No assistant is connected yet.</Notice>}
        <ul className="flex flex-col divide-y divide-border">
          {(clients ?? []).map((c) => (
            <li
              key={c.client_id}
              data-testid="assistant-row"
              data-client-id={c.client_id}
              className="flex items-start justify-between gap-4 py-3"
            >
              <div className="text-sm">
                <div className="font-medium">
                  {ACTOR_NAME[c.actor as keyof typeof ACTOR_NAME] ?? c.actor}
                  {c.label ? <span className="text-muted"> · {c.label}</span> : null}
                </div>
                <div className="font-mono text-xs text-muted break-all">{c.client_id}</div>
                <div className="text-xs text-muted">
                  Connected {when(c.created_at)}
                  {c.revoked_at ? (
                    <span data-testid="status" className="ml-2 font-medium text-red-700 dark:text-red-300">
                      Revoked {when(c.revoked_at)}
                    </span>
                  ) : (
                    <span
                      data-testid="status"
                      className="ml-2 font-medium text-green-700 dark:text-green-300"
                    >
                      Active
                    </span>
                  )}
                </div>
              </div>
              {!c.revoked_at && <RevokeButton clientId={c.client_id} mapped label={c.label ?? c.actor} />}
            </li>
          ))}
        </ul>
      </Card>

      {unmapped.length > 0 && (
        <Card>
          <h2 className="mb-1 text-base font-semibold">Other approved clients</h2>
          <p className="mb-3 text-sm text-muted">
            These were approved but not mapped to an assistant, so they can’t use your memory. Remove them to
            end their sign-in.
          </p>
          <ul className="flex flex-col divide-y divide-border">
            {unmapped.map((g) => (
              <li key={g.client.id} className="flex items-start justify-between gap-4 py-3 text-sm">
                <div>
                  <div className="font-medium">{g.client.name || 'Unnamed client'}</div>
                  <div className="font-mono text-xs text-muted break-all">{g.client.id}</div>
                </div>
                <RevokeButton clientId={g.client.id} mapped={false} label={g.client.name || g.client.id} />
              </li>
            ))}
          </ul>
        </Card>
      )}
    </>
  )
}
