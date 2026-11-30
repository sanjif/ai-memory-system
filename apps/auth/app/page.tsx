import Link from 'next/link'
import { redirect } from 'next/navigation'
import { Button, Card } from '@/components/ui'
import { DASHBOARD_ARTIFACT_URL } from '@/lib/links'
import { currentUser } from '@/lib/supabase/server'
import { signOut } from './auth/login/actions'

export default async function Home() {
  const { user } = await currentUser()
  if (!user) redirect('/auth/login')

  return (
    <Card>
      <h1 className="mb-1 text-xl font-semibold">AI Memory</h1>
      <p className="mb-5 text-sm text-muted">Signed in as {user.email}</p>
      <ul className="mb-6 flex flex-col gap-3 text-sm">
        <li>
          {DASHBOARD_ARTIFACT_URL ? (
            <a className="text-accent" href={DASHBOARD_ARTIFACT_URL}>
              Open the dashboard in Claude →
            </a>
          ) : (
            <span className="text-muted">The dashboard is not published yet.</span>
          )}
        </li>
        <li>
          <Link className="text-accent" href="/settings/assistants">
            Connected assistants →
          </Link>
        </li>
      </ul>
      <form action={signOut}>
        <Button type="submit" variant="secondary">
          Sign out
        </Button>
      </form>
    </Card>
  )
}
