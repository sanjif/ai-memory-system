import { describe, expect, it } from 'vitest'
import { safeNext } from '../safe-next'

describe('safeNext', () => {
  it('keeps relative paths with query and hash', () => {
    expect(safeNext('/oauth/consent?authorization_id=abc')).toBe('/oauth/consent?authorization_id=abc')
    expect(safeNext('/settings/assistants#x')).toBe('/settings/assistants#x')
  })
  it.each([
    null,
    '',
    'https://evil.example.com',
    '//evil.example.com/x',
    '/\\evil.example.com',
    'javascript:alert(1)',
    'settings',
    '/\u0000x',
  ])('falls back for %j', (v) => {
    expect(safeNext(v)).toBe('/')
  })
})
