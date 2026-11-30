import { describe, expect, it } from 'vitest'
import { actorForApproval, classifyRedirect } from '../assistant-hosts'

describe('classifyRedirect', () => {
  it('recognises the documented connector callbacks', () => {
    expect(classifyRedirect('https://claude.ai/api/mcp/auth_callback')).toMatchObject({
      kind: 'assistant',
      actor: 'claude',
    })
    expect(classifyRedirect('https://chatgpt.com/connector_platform_oauth_redirect')).toMatchObject({
      kind: 'assistant',
      actor: 'chatgpt',
    })
    expect(classifyRedirect('https://chatgpt.com/connector/oauth/abc123')).toMatchObject({
      kind: 'assistant',
      actor: 'chatgpt',
    })
  })
  it('treats loopback redirects as needing a choice', () => {
    for (const u of [
      'http://localhost:3118/callback',
      'http://127.0.0.1:8787/callback',
      'http://[::1]:5000/cb',
    ]) {
      expect(classifyRedirect(u).kind).toBe('loopback')
    }
  })
  it.each([
    'https://claude.ai.evil.com/api/mcp/auth_callback',
    'https://evil.com/api/mcp/auth_callback',
    'http://claude.ai/api/mcp/auth_callback',
    'https://claude.ai/other',
    'https://chatgpt.com/connector/oauth/',
    'https://user@claude.ai/api/mcp/auth_callback',
    'https://localhost/callback',
    'not a url',
  ])('does not trust %s', (u) => {
    expect(classifyRedirect(u).kind).toBe('unknown')
  })
})

describe('actorForApproval', () => {
  it('uses the allow-list actor and ignores the form', () => {
    expect(actorForApproval({ kind: 'assistant', actor: 'claude', host: 'claude.ai' }, 'chatgpt')).toBe(
      'claude',
    )
  })
  it('takes the owner choice for loopback only when it is valid', () => {
    expect(actorForApproval({ kind: 'loopback', host: '127.0.0.1' }, 'chatgpt')).toBe('chatgpt')
    expect(actorForApproval({ kind: 'loopback', host: '127.0.0.1' }, 'user')).toBeNull()
    expect(actorForApproval({ kind: 'loopback', host: '127.0.0.1' }, null)).toBeNull()
  })
  it('never maps an unknown host', () => {
    expect(actorForApproval({ kind: 'unknown', host: 'evil.com' }, 'claude')).toBeNull()
  })
})
