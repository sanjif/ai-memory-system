import { NextResponse, type NextRequest } from 'next/server'
import type { EmailOtpType } from '@supabase/supabase-js'
import { createClient } from '@/lib/supabase/server'
import { originFrom } from '@/lib/origin'
import { safeNext } from '@/lib/safe-next'

// The link in the sign-in email lands here: either a PKCE `code` or a `token_hash` (SPEC §9.1).
export async function GET(request: NextRequest) {
  const url = request.nextUrl
  const next = safeNext(url.searchParams.get('next'))
  const code = url.searchParams.get('code')
  const tokenHash = url.searchParams.get('token_hash')
  const type = url.searchParams.get('type') as EmailOtpType | null
  const supabase = await createClient()

  let failed = true
  if (code) failed = Boolean((await supabase.auth.exchangeCodeForSession(code)).error)
  else if (tokenHash && type)
    failed = Boolean((await supabase.auth.verifyOtp({ token_hash: tokenHash, type })).error)

  const target = failed ? `/auth/login?next=${encodeURIComponent(next)}&error=link` : next
  return NextResponse.redirect(new URL(target, originFrom(request.headers)))
}
