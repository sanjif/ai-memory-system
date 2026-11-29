import { describe, expect, it } from 'vitest'
import { DbContractError, toDbError, USER_MESSAGES, CONTRACT_CODES } from '../src/errors.ts'

describe('toDbError', () => {
  it('maps a P0001 contract error with JSON detail', () => {
    const err = toDbError({
      code: 'P0001',
      message: 'RECENT_EDIT_CONFLICT',
      details: '{"updated_by":"chatgpt","updated_at":"2026-11-29T19:00:00+00:00"}',
    })
    expect(err).toBeInstanceOf(DbContractError)
    expect(err.code).toBe('RECENT_EDIT_CONFLICT')
    expect(err.detail).toEqual({ updated_by: 'chatgpt', updated_at: '2026-11-29T19:00:00+00:00' })
    expect(err.userMessage).toMatch(/Overwrite/)
  })

  it('keeps a non-JSON detail as text', () => {
    expect(toDbError({ code: 'P0001', message: 'INVALID_RECURRENCE', details: 'FREQ=HOURLY' }).detail).toBe(
      'FREQ=HOURLY',
    )
  })

  it('maps anything else to DB_ERROR', () => {
    const err = toDbError({ code: '42501', message: 'permission denied for table tasks' })
    expect(err.code).toBe('DB_ERROR')
    expect(err.pgCode).toBe('42501')
  })

  it('has a user message for every code', () => {
    for (const code of CONTRACT_CODES) expect(USER_MESSAGES[code].length).toBeGreaterThan(5)
  })
})
