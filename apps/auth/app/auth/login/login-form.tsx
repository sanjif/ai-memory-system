'use client'

import { useActionState } from 'react'
import { Button, Input, Notice } from '@/components/ui'
import { sendCode, verifyCode, type LoginState } from './actions'

export function LoginForm({ next }: { next: string }) {
  const [sendState, send, sending] = useActionState<LoginState, FormData>(sendCode, { step: 'email' })
  const [verifyState, verify, verifying] = useActionState<LoginState, FormData>(verifyCode, { step: 'code' })

  if (sendState.step === 'email') {
    return (
      <form action={send} className="flex flex-col gap-3">
        <input type="hidden" name="next" value={next} />
        <label className="text-sm font-medium" htmlFor="email">
          Email
        </label>
        <Input
          id="email"
          name="email"
          type="email"
          autoComplete="email"
          required
          defaultValue={sendState.email}
        />
        {sendState.error && <Notice tone="error">{sendState.error}</Notice>}
        <Button type="submit" disabled={sending}>
          {sending ? 'Sending…' : 'Email me a sign-in code'}
        </Button>
      </form>
    )
  }

  return (
    <form action={verify} className="flex flex-col gap-3">
      <input type="hidden" name="next" value={next} />
      <input type="hidden" name="email" value={sendState.email} />
      <Notice>
        We sent a code to <strong>{sendState.email}</strong>. Enter it below, or open the link in the email.
      </Notice>
      <label className="text-sm font-medium" htmlFor="code">
        Code
      </label>
      <Input id="code" name="code" inputMode="numeric" autoComplete="one-time-code" required autoFocus />
      {verifyState.error && <Notice tone="error">{verifyState.error}</Notice>}
      <Button type="submit" disabled={verifying}>
        {verifying ? 'Checking…' : 'Sign in'}
      </Button>
    </form>
  )
}
