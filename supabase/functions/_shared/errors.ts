// GENERATED from packages/db/src/errors.ts by scripts/sync-functions.ts. Do not edit; run `pnpm sync:functions`.
// Maps Postgres contract errors (errcode P0001, message = a stable code) to typed errors (SPEC §4, §5).
// Runtime-neutral: imported by Node code and, through supabase/functions/_shared, by the Deno MCP function.

export const CONTRACT_CODES = [
  'NOT_AUTHENTICATED',
  'UNKNOWN_CLIENT',
  'CLIENT_REVOKED',
  'ACTOR_MISMATCH',
  'SIGN_IN_APP_ONLY',
  'INVALID_ACTOR',
  'CLIENT_ID_REQUIRED',
  'INVALID_PAYLOAD',
  'INVALID_PATCH',
  'UNKNOWN_FIELD',
  'UNKNOWN_PREFERENCE',
  'INVALID_PREFERENCE',
  'INVALID_TIMEZONE',
  'CAPTURE_UNCONFIRMED',
  'UNKNOWN_TMP_ID',
  'REFERENCE_NOT_FOUND',
  'UNKNOWN_REFERENCE_TYPE',
  'RECENT_EDIT_CONFLICT',
  'UNKNOWN_GUARDED_TABLE',
  'TASK_NOT_FOUND',
  'TASK_TITLE_REQUIRED',
  'INVALID_TASK_STATUS',
  'CANCEL_REASON_REQUIRED',
  'USE_DEDICATED_FUNCTION',
  'PERSON_NOT_FOUND',
  'PERSON_REQUIRED',
  'FULL_NAME_REQUIRED',
  'NICKNAMES_REQUIRED',
  'MERGE_SAME_PERSON',
  'PROJECT_NOT_FOUND',
  'PROJECT_NAME_REQUIRED',
  'USE_CLOSE_PROJECT',
  'INVALID_PROJECT_STATUS',
  'CLOSE_REASON_REQUIRED',
  'INVALID_OPEN_TASK_POLICY',
  'GLOSSARY_TERM_NOT_FOUND',
  'TERM_REQUIRED',
  'MEANING_REQUIRED',
  'NOTE_NOT_FOUND',
  'NOTE_BODY_REQUIRED',
  'NOTE_ARCHIVED',
  'NOT_AN_IDEA',
  'INVALID_KIND_CHANGE',
  'INVALID_STAGE_TRANSITION',
  'DROP_REASON_REQUIRED',
  'LINK_TARGET_NOT_FOUND',
  'LINK_NOT_FOUND',
  'AGENDA_BODY_REQUIRED',
  'AGENDA_ITEM_NOT_FOUND',
  'ARRAY_LENGTH_MISMATCH',
  'REMINDER_NOT_FOUND',
  'REMINDER_MESSAGE_REQUIRED',
  'REMINDER_DISMISSED',
  'INVALID_REMINDER',
  'INVALID_RECURRENCE',
  'SNOOZE_UNTIL_IN_PAST',
] as const

export type ContractCode = (typeof CONTRACT_CODES)[number]

/** One line an assistant can show the user as-is. */
export const USER_MESSAGES: Record<ContractCode, string> = {
  NOT_AUTHENTICATED: 'You are not signed in.',
  UNKNOWN_CLIENT: 'This assistant is not connected to your memory yet. Approve it on the consent page first.',
  CLIENT_REVOKED: 'This assistant’s access to your memory was revoked.',
  ACTOR_MISMATCH: 'This connection cannot write on behalf of another assistant.',
  SIGN_IN_APP_ONLY: 'That can only be done from the sign-in app.',
  INVALID_ACTOR: 'The assistant must be Claude or ChatGPT.',
  CLIENT_ID_REQUIRED: 'A client id is required.',
  INVALID_PAYLOAD: 'The request was not in the expected shape.',
  INVALID_PATCH: 'The changes were not in the expected shape.',
  UNKNOWN_FIELD: 'One of the fields cannot be changed this way.',
  UNKNOWN_PREFERENCE: 'That preference does not exist or cannot be changed.',
  INVALID_PREFERENCE: 'That preference value is not valid.',
  INVALID_TIMEZONE: 'That is not a recognised time zone (use an IANA name like America/New_York).',
  CAPTURE_UNCONFIRMED:
    'Items from a transcript, email or someone else’s message need your confirmation before they are saved.',
  UNKNOWN_TMP_ID: 'An item referred to another item that is not in the same request.',
  REFERENCE_NOT_FOUND: 'A referenced person, project, task or note was not found.',
  UNKNOWN_REFERENCE_TYPE: 'Unknown record type.',
  RECENT_EDIT_CONFLICT: 'Someone else changed this in the last few minutes. Overwrite their change?',
  UNKNOWN_GUARDED_TABLE: 'Internal error: unknown table.',
  TASK_NOT_FOUND: 'That task was not found.',
  TASK_TITLE_REQUIRED: 'A task needs a title.',
  INVALID_TASK_STATUS: 'New tasks cannot start as done or cancelled.',
  CANCEL_REASON_REQUIRED: 'Cancelling a task needs a reason.',
  USE_DEDICATED_FUNCTION: 'Use complete or cancel for that status change.',
  PERSON_NOT_FOUND: 'That person was not found.',
  PERSON_REQUIRED: 'An agenda item needs a person.',
  FULL_NAME_REQUIRED: 'A person needs a full name.',
  NICKNAMES_REQUIRED: 'A person needs at least one nickname.',
  MERGE_SAME_PERSON: 'Cannot merge a person into themselves.',
  PROJECT_NOT_FOUND: 'That project was not found.',
  PROJECT_NAME_REQUIRED: 'A project needs a name.',
  USE_CLOSE_PROJECT: 'Use close project to complete or cancel a project.',
  INVALID_PROJECT_STATUS: 'A project can be closed as completed or cancelled.',
  CLOSE_REASON_REQUIRED: 'Closing a project needs a reason.',
  INVALID_OPEN_TASK_POLICY: 'Say whether the project’s open tasks should be cancelled or moved to someday.',
  GLOSSARY_TERM_NOT_FOUND: 'That glossary term was not found.',
  TERM_REQUIRED: 'A glossary entry needs a term.',
  MEANING_REQUIRED: 'A glossary entry needs a meaning.',
  NOTE_NOT_FOUND: 'That note was not found.',
  NOTE_BODY_REQUIRED: 'A note cannot be empty.',
  NOTE_ARCHIVED: 'That note is archived. Restore it first.',
  NOT_AN_IDEA: 'Only ideas have stages.',
  INVALID_KIND_CHANGE: 'A note cannot be turned into an idea, or an idea into a note.',
  INVALID_STAGE_TRANSITION: 'An idea cannot move to that stage from where it is.',
  DROP_REASON_REQUIRED: 'Dropping needs a reason.',
  LINK_TARGET_NOT_FOUND: 'The record to link to was not found.',
  LINK_NOT_FOUND: 'That link does not exist.',
  AGENDA_BODY_REQUIRED: 'An agenda item needs some text.',
  AGENDA_ITEM_NOT_FOUND: 'That agenda item was not found or is already closed.',
  ARRAY_LENGTH_MISMATCH: 'Each discussed item needs an outcome.',
  REMINDER_NOT_FOUND: 'That reminder was not found.',
  REMINDER_MESSAGE_REQUIRED: 'A reminder needs a message.',
  REMINDER_DISMISSED: 'That reminder was dismissed and cannot be changed.',
  INVALID_REMINDER: 'A reminder needs a time and a message.',
  INVALID_RECURRENCE: 'Repeats can be daily, weekly (optionally on given days) or monthly.',
  SNOOZE_UNTIL_IN_PAST: 'Snooze until a time in the future.',
}

export class DbContractError extends Error {
  readonly code: ContractCode | 'DB_ERROR'
  readonly detail: unknown
  readonly pgCode: string | undefined

  constructor(code: ContractCode | 'DB_ERROR', detail?: unknown, pgCode?: string, message?: string) {
    super(message ?? code)
    this.name = 'DbContractError'
    this.code = code
    this.detail = detail
    this.pgCode = pgCode
  }

  get userMessage(): string {
    return this.code === 'DB_ERROR'
      ? 'Something went wrong saving or reading your memory.'
      : USER_MESSAGES[this.code]
  }
}

export function isContractCode(value: string): value is ContractCode {
  return (CONTRACT_CODES as readonly string[]).includes(value)
}

/** The shape of a PostgREST error from supabase-js. */
export interface PostgrestLikeError {
  code?: string
  message: string
  details?: string | null
  hint?: string | null
}

function parseDetail(details: string | null | undefined): unknown {
  if (details == null || details === '') return undefined
  try {
    return JSON.parse(details)
  } catch {
    return details
  }
}

export function toDbError(error: PostgrestLikeError): DbContractError {
  if (error.code === 'P0001' && isContractCode(error.message)) {
    return new DbContractError(error.message, parseDetail(error.details), error.code)
  }
  return new DbContractError(
    'DB_ERROR',
    { message: error.message, details: error.details ?? null },
    error.code,
  )
}
