import type { Metadata } from 'next'
import './globals.css'

export const metadata: Metadata = {
  title: 'AI Memory',
  description: 'Sign-in, assistant consent and connected assistants for AI Memory',
  robots: { index: false, follow: false },
}

export default function RootLayout({ children }: LayoutProps<'/'>) {
  return (
    <html lang="en" className="h-full antialiased">
      <body className="min-h-full">
        <main className="mx-auto flex w-full max-w-xl flex-col gap-6 px-4 py-12">{children}</main>
      </body>
    </html>
  )
}
