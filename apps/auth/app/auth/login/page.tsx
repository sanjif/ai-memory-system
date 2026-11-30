import { redirect } from 'next/navigation'
import { Card, Notice } from '@/components/ui'
import { currentUser } from '@/lib/supabase/server'
import { safeNext } from '@/lib/safe-next'
import { LoginForm } from './login-form'

export default async function LoginPage({ searchParams }: PageProps<'/auth/login'>) {
  const params = await searchParams
  const next = safeNext(typeof params.next === 'string' ? params.next : null)
  const { user } = await currentUser()
  if (user) redirect(next)

  return (
    <Card>
      <h1 className="mb-1 text-xl font-semibold">Sign in to AI Memory</h1>
      <p className="mb-5 text-sm text-muted">This app has one account. Sign in with its email address.</p>
      {params.error === 'link' && (
        <div className="mb-4">
          <Notice tone="error">That sign-in link has expired or was already used. Ask for a new code.</Notice>
        </div>
      )}
      <LoginForm next={next} />
    </Card>
  )
}
