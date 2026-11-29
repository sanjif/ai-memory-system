'use server'

import { redirect } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'
import { requestOrigin } from '@/lib/origin'
import { safeNext } from '@/lib/safe-next'

export type LoginState = { step: 'email' | 'code'; email?: string; error?: string; sent?: boolean }

export async function sendCode(_prev: LoginState, form: FormData): Promise<LoginState> {
  const email = String(form.get('email') ?? '').trim()
  const next = safeNext(String(form.get('next') ?? ''))
  if (!/^[^@\s]+@[^@\s]+$/.test(email)) return { step: 'email', error: 'Enter a valid email address.' }

  const supabase = await createClient()
  const origin = await requestOrigin()
  // New sign-ups are turned off in the Auth settings once the owner exists (SPEC §9.1), so this
  // only ever reaches the owner. The email carries a code and a link; either signs in.
  const { error } = await supabase.auth.signInWithOtp({
    email,
    options: { emailRedirectTo: `${origin}/auth/callback?next=${encodeURIComponent(next)}` },
  })
  if (error) return { step: 'email', email, error: error.message }
  return { step: 'code', email, sent: true }
}

export async function verifyCode(prev: LoginState, form: FormData): Promise<LoginState> {
  const email = String(form.get('email') ?? prev.email ?? '').trim()
  const token = String(form.get('code') ?? '').replace(/\s+/g, '')
  const next = safeNext(String(form.get('next') ?? ''))
  if (!/^\d{6,10}$/.test(token)) return { step: 'code', email, error: 'Enter the code from the email.' }

  const supabase = await createClient()
  const { error } = await supabase.auth.verifyOtp({ email, token, type: 'email' })
  if (error) return { step: 'code', email, error: error.message }
  redirect(next)
}

export async function signOut() {
  const supabase = await createClient()
  await supabase.auth.signOut()
  redirect('/auth/login')
}
