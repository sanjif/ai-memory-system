import { describe, expect, it } from 'vitest'
import { CapturePayload, ToolInputs } from '../src/schemas.ts'

const id = '00000000-0000-4000-8000-00000000a11c'

describe('CapturePayload', () => {
  it('defaults source to self', () => {
    expect(CapturePayload.parse({ tasks: [{ title: 'x' }] }).source).toBe('self')
  })
  it('rejects a done task', () => {
    expect(() => CapturePayload.parse({ tasks: [{ title: 'x', status: 'done' }] })).toThrow()
  })
  it('requires an offset on remind_at', () => {
    expect(() =>
      CapturePayload.parse({ reminders: [{ remind_at: '2026-12-01T09:00:00', message: 'm' }] }),
    ).toThrow()
    expect(
      CapturePayload.parse({ reminders: [{ remind_at: '2026-12-01T09:00:00-05:00', message: 'm' }] }),
    ).toBeTruthy()
  })
})

describe('ToolInputs', () => {
  it('has 42 tools before the Phase 4 render tools', () => {
    expect(Object.keys(ToolInputs)).toHaveLength(42)
  })
  it('update_task rejects status in the patch', () => {
    expect(() => ToolInputs.update_task.parse({ id, patch: { status: 'done' } })).toThrow()
  })
  it('set_task_status rejects done', () => {
    expect(() => ToolInputs.set_task_status.parse({ id, status: 'done' })).toThrow()
  })
  it('set_preferences rejects reminder_offers_declined', () => {
    expect(() => ToolInputs.set_preferences.parse({ reminder_offers_declined: 0 })).toThrow()
  })
})
