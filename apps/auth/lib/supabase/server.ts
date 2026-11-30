import 'server-only'
import { createServerClient } from '@supabase/ssr'
import { cookies } from 'next/headers'
import type { Database } from '@ai-memory/db'
import { SUPABASE_PUBLISHABLE_KEY, SUPABASE_URL, assertEnv } from '../env'

/** A Supabase client acting as the signed-in owner, from the session cookie. */
export async function createClient() {
  assertEnv()
  const cookieStore = await cookies()
  return createServerClient<Database>(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
    cookies: {
      getAll: () => cookieStore.getAll(),
      setAll: (toSet) => {
        try {
          for (const { name, value, options } of toSet) cookieStore.set(name, value, options)
        } catch {
          // Called from a Server Component, which cannot set cookies. proxy.ts refreshes the session.
        }
      },
    },
  })
}

/** The signed-in user, verified with Supabase Auth, or null. */
export async function currentUser() {
  const supabase = await createClient()
  const { data } = await supabase.auth.getUser()
  return { supabase, user: data.user }
}
