'use client'

import { useActionState } from 'react'
import { Button, Notice } from '@/components/ui'
import { decide, type ConsentState } from './actions'

export function ConsentForm({ authorizationId, askActor }: { authorizationId: string; askActor: boolean }) {
  const [state, action, pending] = useActionState<ConsentState, FormData>(decide, {})
  return (
    <form action={action} className="mt-5 flex flex-col gap-4">
      <input type="hidden" name="authorization_id" value={authorizationId} />
      {askActor && (
        <fieldset className="flex flex-col gap-2 text-sm">
          <legend className="mb-1 font-medium">Which assistant is this?</legend>
          <label className="flex items-center gap-2">
            <input type="radio" name="actor" value="claude" /> Claude
          </label>
          <label className="flex items-center gap-2">
            <input type="radio" name="actor" value="chatgpt" /> ChatGPT
          </label>
        </fieldset>
      )}
      {state.error && <Notice tone="error">{state.error}</Notice>}
      <div className="flex gap-3">
        <Button type="submit" name="decision" value="approve" disabled={pending}>
          Approve
        </Button>
        <Button type="submit" name="decision" value="deny" variant="secondary" disabled={pending}>
          Deny
        </Button>
      </div>
    </form>
  )
}
