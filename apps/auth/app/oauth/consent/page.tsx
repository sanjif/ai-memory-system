import { redirect } from 'next/navigation'
import { Card, Notice } from '@/components/ui'
import { classifyRedirect } from '@/lib/assistant-hosts'
import { currentUser } from '@/lib/supabase/server'
import { ConsentForm } from './consent-form'

// Supabase Auth redirects here with ?authorization_id=… during an assistant's OAuth flow (SPEC §6.1).
export default async function ConsentPage({ searchParams }: PageProps<'/oauth/consent'>) {
  const params = await searchParams
  const authorizationId = typeof params.authorization_id === 'string' ? params.authorization_id : ''
  if (!authorizationId) {
    return (
      <Card>
        <h1 className="mb-3 text-xl font-semibold">No authorization request</h1>
        <Notice tone="error">
          This page is opened by an assistant when it connects. The link has no authorization id.
        </Notice>
      </Card>
    )
  }

  const { supabase, user } = await currentUser()
  if (!user)
    redirect(`/auth/login?next=${encodeURIComponent(`/oauth/consent?authorization_id=${authorizationId}`)}`)

  const { data, error } = await supabase.auth.oauth.getAuthorizationDetails(authorizationId)
  if (error || !data) {
    return (
      <Card>
        <h1 className="mb-3 text-xl font-semibold">This request can’t be used</h1>
        <Notice tone="error">
          {error?.message ?? 'The authorization request was not found or has expired.'} Start the connection
          again from the assistant.
        </Notice>
      </Card>
    )
  }
  // Already approved for these scopes: Supabase hands back the redirect straight away.
  if (!('authorization_id' in data)) redirect(data.redirect_url)

  const kind = classifyRedirect(data.redirect_uri)
  const scopes = data.scope.split(' ').filter(Boolean)

  return (
    <Card>
      <h1 className="mb-1 text-xl font-semibold">Connect an assistant to your memory</h1>
      <p className="mb-5 text-sm text-muted">Signed in as {data.user.email}</p>

      <dl className="mb-5 grid grid-cols-[auto_1fr] gap-x-4 gap-y-2 text-sm">
        <dt className="text-muted">Client name</dt>
        <dd data-testid="client-name">
          {data.client.name || 'Unnamed client'} <span className="text-muted">(self-declared)</span>
        </dd>
        <dt className="text-muted">Redirects to</dt>
        <dd data-testid="redirect-host" className="font-mono break-all">
          {kind.host}
        </dd>
        <dt className="text-muted">Scopes</dt>
        <dd>{scopes.length ? scopes.join(', ') : 'none requested'}</dd>
      </dl>

      {kind.kind === 'assistant' && (
        <Notice>
          This redirect belongs to <strong>{kind.actor === 'claude' ? 'Claude' : 'ChatGPT'}</strong>.
          Approving lets it read and write your memory as {kind.actor === 'claude' ? 'Claude' : 'ChatGPT'}.
        </Notice>
      )}
      {kind.kind === 'loopback' && (
        <Notice>
          This client redirects to your own computer (for example Claude Code or the MCP Inspector). Choose
          which assistant it should act as.
        </Notice>
      )}
      {kind.kind === 'unknown' && (
        <Notice tone="warn">
          <strong>Unrecognised redirect host.</strong> This is not a Claude or ChatGPT connector address. If
          you approve, the client is not mapped to an assistant, so it cannot call any memory function or read
          any table.
        </Notice>
      )}

      <ConsentForm authorizationId={authorizationId} askActor={kind.kind === 'loopback'} />
    </Card>
  )
}
