'use client'

import { useActionState } from 'react'
import { Button } from '@/components/ui'
import { revoke, type RevokeState } from './actions'

export function RevokeButton({
  clientId,
  mapped,
  label,
}: {
  clientId: string
  mapped: boolean
  label: string
}) {
  const [state, action, pending] = useActionState<RevokeState, FormData>(revoke, {})
  return (
    <form action={action} className="flex flex-col items-end gap-1">
      <input type="hidden" name="client_id" value={clientId} />
      <input type="hidden" name="mapped" value={String(mapped)} />
      <Button type="submit" variant="danger" disabled={pending} aria-label={`Revoke ${label}`}>
        {pending ? 'Revoking…' : 'Revoke'}
      </Button>
      {state.error && <span className="text-xs text-red-700 dark:text-red-300">{state.error}</span>}
      {state.done && <span className="text-xs text-muted">{state.done}</span>}
    </form>
  )
}
