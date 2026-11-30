'use server'

import { redirect } from 'next/navigation'
import { DbContractError, rpc } from '@ai-memory/db'
import { actorForApproval, classifyRedirect } from '@/lib/assistant-hosts'
import { currentUser } from '@/lib/supabase/server'

export type ConsentState = { error?: string }

/**
 * Approve or deny an assistant's authorization request (SPEC §6.1, §9.1). Everything that decides
 * the outcome is re-read on the server from the authorization itself; the form carries only the
 * authorization id, the decision and, for a loopback redirect, the owner's choice of assistant.
 */
export async function decide(_prev: ConsentState, form: FormData): Promise<ConsentState> {
  const authorizationId = String(form.get('authorization_id') ?? '')
  const decision = String(form.get('decision') ?? '')
  if (!authorizationId) return { error: 'This request has no authorization id.' }

  const { supabase, user } = await currentUser()
  if (!user)
    redirect(`/auth/login?next=${encodeURIComponent(`/oauth/consent?authorization_id=${authorizationId}`)}`)

  if (decision !== 'approve') {
    const { data, error } = await supabase.auth.oauth.denyAuthorization(authorizationId, {
      skipBrowserRedirect: true,
    })
    if (error || !data) return { error: error?.message ?? 'Could not deny the request.' }
    redirect(data.redirect_url)
  }

  const { data: details, error: detailsError } =
    await supabase.auth.oauth.getAuthorizationDetails(authorizationId)
  if (detailsError || !details)
    return { error: detailsError?.message ?? 'This authorization request has expired.' }
  if (!('authorization_id' in details)) redirect(details.redirect_url)

  const kind = classifyRedirect(details.redirect_uri)
  const chosen = form.get('actor')
  const actor = actorForApproval(kind, typeof chosen === 'string' ? chosen : null)
  if (kind.kind === 'loopback' && !actor) return { error: 'Choose which assistant this is.' }

  if (actor) {
    try {
      await rpc.mapOauthClient(supabase, {
        p_client_id: details.client.id,
        p_actor: actor,
        p_label: details.client.name || undefined,
      })
    } catch (e) {
      return { error: e instanceof DbContractError ? e.userMessage : 'Could not record the assistant.' }
    }
  }

  const { data, error } = await supabase.auth.oauth.approveAuthorization(authorizationId, {
    skipBrowserRedirect: true,
  })
  if (error || !data) return { error: error?.message ?? 'Could not approve the request.' }
  redirect(data.redirect_url)
}
