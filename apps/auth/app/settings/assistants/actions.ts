'use server'

import { revalidatePath } from 'next/cache'
import { redirect } from 'next/navigation'
import { DbContractError, rpc } from '@ai-memory/db'
import { currentUser } from '@/lib/supabase/server'

export type RevokeState = { error?: string; done?: string }

/**
 * Revoke one assistant (SPEC §6.1 "Separate grants"). `revoke_oauth_client` takes effect at once
 * for function calls and table reads. Revoking the Supabase grant as well ends the client's
 * sessions and refresh tokens, which SPEC §6.1 otherwise leaves to a dashboard step.
 */
export async function revoke(_prev: RevokeState, form: FormData): Promise<RevokeState> {
  const clientId = String(form.get('client_id') ?? '')
  const mapped = form.get('mapped') === 'true'
  const { supabase, user } = await currentUser()
  if (!user) redirect('/auth/login?next=/settings/assistants')

  if (mapped) {
    try {
      await rpc.revokeOauthClient(supabase, { p_client_id: clientId })
    } catch (e) {
      return { error: e instanceof DbContractError ? e.userMessage : 'Could not revoke the assistant.' }
    }
  }
  const { error } = await supabase.auth.oauth.revokeGrant({ clientId })
  revalidatePath('/settings/assistants')
  if (error && !mapped) return { error: error.message }
  return {
    done: error
      ? 'Revoked. Its sign-in could not be ended here, so also delete the client under Authentication → OAuth Apps.'
      : 'Revoked.',
  }
}
