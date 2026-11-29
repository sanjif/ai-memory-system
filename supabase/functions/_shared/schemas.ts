// GENERATED from packages/db/src/schemas.ts by scripts/sync-functions.ts. Do not edit; run `pnpm sync:functions`.
// Zod schemas shared by the MCP server, the sign-in app and the UI (SPEC §5).
// The MCP tool input schemas live here so the behavior spec, the tools and their tests agree on one shape.
import { z } from 'zod'

// ── enums (mirror the Postgres enums in 0002_core.sql) ──────────────────────
export const TaskStatus = z.enum(['active', 'waiting', 'someday', 'done', 'cancelled'])
export const OpenTaskStatus = z.enum(['active', 'waiting', 'someday'])
export const ProjectStatus = z.enum(['active', 'paused', 'completed', 'cancelled'])
export const GlossaryKind = z.enum(['acronym', 'internal_term', 'nickname', 'codename'])
export const NoteKind = z.enum(['note', 'idea', 'meeting', 'decision', 'reference'])
export const IdeaStage = z.enum(['seed', 'exploring', 'parked', 'promoted', 'dropped'])
export const LinkTarget = z.enum(['person', 'project', 'task', 'note'])
export const CaptureSource = z.enum(['self', 'transcript', 'email', 'message'])
export const Actor = z.enum(['user', 'claude', 'chatgpt', 'system'])

const Id = z.uuid()
const LocalDate = z.iso.date().describe('A local calendar date, YYYY-MM-DD, in the user’s time zone')
const Instant = z.iso
  .datetime({ offset: true })
  .describe('An ISO 8601 time with an offset, e.g. 2026-12-03T09:00:00-05:00')
const Limit = z.number().int().min(1).max(200).optional().describe('Page size, default 50')
const Before = z.iso
  .datetime({ offset: true })
  .optional()
  .describe('Return rows updated before this time (paging)')
const Force = z
  .boolean()
  .optional()
  .describe('Overwrite a change another assistant made in the last 5 minutes. Only after the user said to.')

// ── capture payload (§4.2) ───────────────────────────────────────────────────
export const CaptureLink = z.object({ target_type: LinkTarget, target_id: Id })

export const CaptureNote = z.object({
  tmp_id: z.string().optional().describe('A local id other items in this payload can refer to'),
  kind: NoteKind.optional(),
  title: z.string().nullish(),
  body: z.string().min(1),
  stage: z.enum(['seed', 'exploring', 'parked']).nullish().describe('Ideas only; defaults to seed'),
  project_id: Id.nullish(),
  links: z.array(CaptureLink).optional(),
})

export const CaptureTask = z.object({
  tmp_id: z.string().optional(),
  title: z.string().min(1),
  context: z.string().nullish(),
  status: OpenTaskStatus.optional(),
  for_person_id: Id.nullish(),
  project_id: Id.nullish(),
  due_date: LocalDate.nullish(),
  note_tmp_id: z.string().nullish().describe('Links the task to a note in this payload'),
})

export const CaptureAgendaItem = z.object({
  person_id: Id,
  body: z.string().min(1),
  note_tmp_id: z.string().nullish(),
  task_tmp_id: z.string().nullish(),
})

export const CaptureReminder = z.object({
  remind_at: Instant,
  message: z.string().min(1),
  task_tmp_id: z.string().nullish(),
  note_tmp_id: z.string().nullish(),
  recurrence: z
    .string()
    .nullish()
    .describe('RRULE subset: FREQ=DAILY|WEEKLY|MONTHLY, optional INTERVAL=n, BYDAY=MO,TU,… (weekly only)'),
})

export const CapturePayload = z.object({
  source: CaptureSource.default('self'),
  confirmed: z
    .boolean()
    .optional()
    .describe('Required true when source is not self: the user confirmed the proposed list'),
  notes: z.array(CaptureNote).optional(),
  tasks: z.array(CaptureTask).optional(),
  agenda_items: z.array(CaptureAgendaItem).optional(),
  reminders: z.array(CaptureReminder).optional(),
})
export type CapturePayload = z.infer<typeof CapturePayload>

export const CaptureResult = z.object({
  note_ids: z.array(Id),
  task_ids: z.array(Id),
  agenda_item_ids: z.array(Id),
  reminder_ids: z.array(Id),
})
export type CaptureResult = z.infer<typeof CaptureResult>

export const WhoamiResult = z.object({
  user_id: Id,
  client_id: z.string().nullable(),
  actor: z.enum(['user', 'claude', 'chatgpt']),
})
export type WhoamiResult = z.infer<typeof WhoamiResult>

export const DecodeResult = z.object({
  matches: z.array(
    z.object({
      token: z.string(),
      type: z.enum(['person', 'project', 'glossary']),
      id: Id,
      display: z.string(),
      confidence: z.enum(['exact', 'trigram']),
    }),
  ),
  gaps: z.array(z.string()),
})
export type DecodeResult = z.infer<typeof DecodeResult>

export const RecentEditConflictDetail = z.object({ updated_by: Actor, updated_at: z.string() })

// ── MCP tool inputs (§6.2). Names are the contract. ─────────────────────────
const Empty = z.object({})

export const ToolInputs = {
  whoami: Empty,
  hot_cache: Empty,
  decode: z.object({
    tokens: z
      .array(z.string().min(1))
      .min(1)
      .max(100)
      .describe('Shorthand tokens from the message, e.g. ["JK", "atlas"]'),
  }),
  capture: CapturePayload,

  complete_task: z.object({ id: Id, force: Force }),
  cancel_task: z.object({ id: Id, reason: z.string().min(1).describe('Why it is cancelled (required)') }),
  set_task_status: z.object({
    id: Id,
    status: OpenTaskStatus.describe('active, waiting or someday; use complete_task / cancel_task to close'),
  }),
  update_task: z.object({
    id: Id,
    patch: z
      .object({
        title: z.string().min(1).optional(),
        context: z.string().nullable().optional(),
        due_date: LocalDate.nullable().optional(),
        for_person_id: Id.nullable().optional(),
        project_id: Id.nullable().optional(),
        sort_order: z.number().int().nullable().optional(),
      })
      .strict(),
    force: Force,
  }),
  my_plate: Empty,
  stale_tasks: z.object({ days: z.number().int().min(1).max(365).optional().describe('Default 30') }),
  stale_seeds: z.object({ days: z.number().int().min(1).max(365).optional().describe('Default 30') }),
  stale_agenda_items: Empty,
  diff_external_tasks: z.object({
    source: z.string().min(1).describe('Tracker name, e.g. linear'),
    incoming: z
      .array(
        z.object({ external_id: z.string().min(1), title: z.string().min(1), url: z.string().optional() }),
      )
      .max(500),
  }),

  search: z.object({
    query: z.string().min(1),
    limit: z.number().int().min(1).max(50).optional().describe('Default 10'),
    include_archived: z.boolean().optional(),
  }),
  related: z.object({
    type: LinkTarget,
    id: Id,
    limit: z.number().int().min(1).max(50).optional(),
  }),

  upsert_person: z.object({
    id: Id.optional().describe('Update this person; omit to match on full name or create'),
    full_name: z.string().min(1).optional(),
    nicknames: z
      .array(z.string().min(1))
      .optional()
      .describe('Required (non-empty) for a new person; merged on update'),
    role: z.string().nullable().optional(),
    team: z.string().nullable().optional(),
    reports_to: Id.nullable().optional(),
    communication_prefs: z.string().nullable().optional(),
    body: z.string().nullable().optional(),
  }),
  upsert_project: z.object({
    id: Id.optional(),
    name: z.string().min(1).optional(),
    aliases: z.array(z.string().min(1)).optional().describe('Merged on update'),
    status: z.enum(['active', 'paused']).optional().describe('Use close_project to complete or cancel'),
    summary: z.string().nullable().optional(),
    body: z.string().nullable().optional(),
  }),
  upsert_glossary: z.object({
    id: Id.optional(),
    term: z.string().min(1).optional(),
    kind: GlossaryKind.optional(),
    meaning: z.string().min(1).optional(),
    context: z.string().nullable().optional(),
    ref_person_id: Id.nullable().optional(),
    ref_project_id: Id.nullable().optional(),
  }),
  merge_people: z.object({ keep_id: Id, drop_id: Id }),
  close_project: z.object({
    id: Id,
    status: z.enum(['completed', 'cancelled']),
    reason: z.string().min(1),
    open_task_policy: z.enum(['cancel', 'someday']).describe('What happens to the project’s open tasks'),
  }),

  set_idea_stage: z.object({
    note_id: Id,
    stage: IdeaStage,
    reason: z.string().optional().describe('Required when dropping'),
  }),
  update_note: z.object({
    id: Id,
    patch: z
      .object({
        title: z.string().nullable().optional(),
        body: z.string().min(1).optional(),
        project_id: Id.nullable().optional(),
        kind: NoteKind.optional().describe('Cannot change to or from idea'),
      })
      .strict(),
    force: Force,
  }),
  archive_note: z.object({ id: Id }),
  restore_note: z.object({ id: Id }),
  link_note: z.object({ note_id: Id, target_type: LinkTarget, target_id: Id }),
  unlink_note: z.object({ note_id: Id, target_type: LinkTarget, target_id: Id }),

  set_preferences: z
    .object({
      me: z.string().nullable().optional(),
      items: z.array(z.string()).optional().describe('Standing preferences; replaces the whole list'),
      timezone: z.string().optional().describe('IANA zone name, e.g. America/New_York'),
      offer_reminders: z.boolean().optional(),
    })
    .strict(),

  add_agenda_item: z.object({
    person_id: Id,
    body: z.string().min(1),
    source_note_id: Id.optional(),
    source_task_id: Id.optional(),
  }),
  agenda_for: z.object({ person_id: Id }),
  close_agenda_items: z.object({
    person_id: Id,
    discussed: z.array(z.object({ id: Id, outcome: z.string() })).default([]),
    deferred: z.array(Id).default([]),
  }),
  drop_agenda_item: z.object({ id: Id, reason: z.string().min(1) }),

  snooze_reminder: z.object({ id: Id, until: Instant }),
  dismiss_reminder: z.object({ id: Id }),
  update_reminder: z.object({
    id: Id,
    patch: z
      .object({
        remind_at: Instant.optional(),
        message: z.string().min(1).optional(),
        recurrence: z.string().nullable().optional().describe('null removes the repeat'),
      })
      .strict(),
  }),

  list_tasks: z.object({
    statuses: z.array(TaskStatus).optional(),
    project_id: Id.optional(),
    limit: Limit,
    before: Before,
  }),
  list_notes: z.object({
    kind: NoteKind.optional(),
    stage: IdeaStage.optional(),
    include_archived: z.boolean().optional(),
    limit: Limit,
    before: Before,
  }),
  get_note: z.object({ id: Id }),
  list_people: z.object({ limit: Limit, before: Before }),
  list_projects: z.object({ include_closed: z.boolean().optional(), limit: Limit, before: Before }),
  list_glossary: z.object({ limit: Limit, before: Before }),
  list_reminders: z.object({
    include_fired: z.boolean().optional(),
    include_dismissed: z.boolean().optional(),
    limit: Limit,
    before: Before,
  }),
  get_preferences: Empty,
} as const

export type ToolName = keyof typeof ToolInputs
export type ToolInput<N extends ToolName> = z.infer<(typeof ToolInputs)[N]>

/** Render tools (show_plate, show_board, show_person, show_project) are added in Phase 4 with the MCP App. */
export const PHASE_4_RENDER_TOOLS = ['show_plate', 'show_board', 'show_person', 'show_project'] as const
