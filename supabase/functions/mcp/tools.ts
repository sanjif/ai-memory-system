// Tool table (SPEC §6.2). Names are the contract: the behavior spec references them verbatim.
// Every tool calls one Postgres function through the caller's RLS-scoped client. Writes pass the
// caller's actor as p_actor; the database checks it again in private.assert_caller.
import type { z } from 'zod'
import { ToolInputs, type ToolName } from '../_shared/schemas.ts'
import { call, type DbClient, type RpcArgs, type RpcName } from '../_shared/rpc.ts'
import { toVectorLiteral, type EmbeddingProvider } from '../_shared/embedding.ts'
import type { Json } from '../_shared/database.types.ts'

export type Actor = 'claude' | 'chatgpt' | 'user'

export interface ToolContext {
  client: DbClient
  /** Resolves the caller's actor (memoised per request). Throws CLIENT_ID_REQUIRED, UNKNOWN_CLIENT or CLIENT_REVOKED. */
  actor(): Promise<Actor>
  embedder: EmbeddingProvider | null
}

export interface ToolDef<N extends ToolName> {
  description: string
  readOnly: boolean
  /** Safe to repeat with the same input (MCP idempotentHint). */
  idempotent?: boolean
  run(input: z.infer<(typeof ToolInputs)[N]>, ctx: ToolContext): Promise<unknown>
}

type ToolTable = { [N in ToolName]: ToolDef<N> }

const rpc = <F extends RpcName>(ctx: ToolContext, fn: F, args: RpcArgs<F>) => call(ctx.client, fn, args)
const json = (v: unknown) => v as Json

async function embedOne(ctx: ToolContext, text: string): Promise<string | undefined> {
  if (!ctx.embedder) return undefined
  const [v] = await ctx.embedder.embed([text])
  return v ? toVectorLiteral(v) : undefined
}

const CONFLICT_NOTE =
  'If another assistant edited it in the last 5 minutes this fails with RECENT_EDIT_CONFLICT: show the user who changed it and when, and retry with force: true only if they say so.'

export const TOOLS: ToolTable = {
  // ── session ────────────────────────────────────────────────────────────────
  whoami: {
    description:
      'Returns the signed-in user id, this connection’s OAuth client id and which assistant it is mapped to. Use it to check a new connection.',
    readOnly: true,
    idempotent: true,
    run: (_i, ctx) => rpc(ctx, 'whoami', {}),
  },
  hot_cache: {
    description:
      'Loads what the user is working on now: preferences, active projects, key people, glossary, open tasks due soon, due reminders and seeds. Call once at the start of a session.',
    readOnly: true,
    idempotent: true,
    run: (_i, ctx) => rpc(ctx, 'hot_cache', {}),
  },
  decode: {
    description:
      'Resolves shorthand in the user’s message (initials, nicknames, project codenames, acronyms) to people, projects and glossary terms. Returns matches and the tokens it could not resolve (gaps); ask the user about gaps rather than guessing.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) => rpc(ctx, 'decode', { p_tokens: i.tokens, p_actor: await ctx.actor() }),
  },
  capture: {
    description:
      'Saves notes, ideas, tasks, agenda items and reminders in one call. Items can refer to each other by tmp_id. For anything extracted from a transcript, email or message (source not "self"), first show the user the proposed list and pass confirmed: true only after they agree.',
    readOnly: false,
    run: async (i, ctx) => rpc(ctx, 'capture', { p_payload: json(i), p_actor: await ctx.actor() }),
  },

  // ── tasks ──────────────────────────────────────────────────────────────────
  complete_task: {
    description: `Marks a task done. ${CONFLICT_NOTE}`,
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'complete_task', { p_id: i.id, p_force: i.force ?? false, p_actor: await ctx.actor() }),
  },
  cancel_task: {
    description: 'Cancels a task with a reason (required). The task is kept, never deleted.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'cancel_task', { p_id: i.id, p_reason: i.reason, p_actor: await ctx.actor() }),
  },
  set_task_status: {
    description:
      'Moves an open task between active, waiting and someday. Use complete_task or cancel_task to close it.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'set_task_status', { p_id: i.id, p_status: i.status, p_actor: await ctx.actor() }),
  },
  update_task: {
    description: `Changes a task’s title, context, due date, person, project or order. Only the fields passed change; null clears one. ${CONFLICT_NOTE}`,
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'update_task', {
        p_id: i.id,
        p_patch: json(i.patch),
        p_force: i.force ?? false,
        p_actor: await ctx.actor(),
      }),
  },
  my_plate: {
    description: 'Lists the user’s open tasks grouped as overdue, due this week, waiting and the rest.',
    readOnly: true,
    idempotent: true,
    run: (_i, ctx) => rpc(ctx, 'my_plate', {}),
  },
  stale_tasks: {
    description: 'Lists open tasks not touched in the given number of days (default 30), for a review.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) => rpc(ctx, 'stale_tasks', i.days === undefined ? {} : { p_days: i.days }),
  },
  stale_seeds: {
    description: 'Lists idea seeds not touched in the given number of days (default 30), for a review.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) => rpc(ctx, 'stale_seeds', i.days === undefined ? {} : { p_days: i.days }),
  },
  stale_agenda_items: {
    description: 'Lists open agenda items that have been waiting a long time, grouped by person.',
    readOnly: true,
    idempotent: true,
    run: (_i, ctx) => rpc(ctx, 'stale_agenda_items', {}),
  },
  diff_external_tasks: {
    description:
      'Compares tasks from an external tracker with stored tasks and returns which are new, already linked or likely duplicates. Read-only: save the ones the user picks with capture.',
    readOnly: true,
    idempotent: true,
    run: async (i, ctx) => {
      let incoming: Array<Record<string, unknown>> = i.incoming
      if (ctx.embedder && incoming.length > 0) {
        const vectors = await ctx.embedder.embed(incoming.map((t) => String(t.title)))
        incoming = incoming.map((t, n) => ({
          ...t,
          embedding: vectors[n] ? toVectorLiteral(vectors[n]) : undefined,
        }))
      }
      return rpc(ctx, 'diff_external_tasks', { p_source: i.source, p_incoming: json(incoming) })
    },
  },

  // ── search ─────────────────────────────────────────────────────────────────
  search: {
    description:
      'Searches notes, tasks, projects and people by meaning and keywords. Archived notes are left out unless include_archived is true.',
    readOnly: true,
    idempotent: true,
    run: async (i, ctx) => {
      const embedding = await embedOne(ctx, i.query)
      return rpc(ctx, 'hybrid_search', {
        p_query: i.query,
        p_limit: i.limit ?? 10,
        p_include_archived: i.include_archived ?? false,
        ...(embedding ? { p_query_embedding: embedding } : {}),
      })
    },
  },
  related: {
    description:
      'Returns what is linked to a person, project, task or note, plus its nearest neighbours by meaning. Use before a meeting or when picking a task back up.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) =>
      rpc(ctx, 'related', { p_type: i.type, p_id: i.id, ...(i.limit ? { p_limit: i.limit } : {}) }),
  },

  // ── people, projects, glossary ─────────────────────────────────────────────
  upsert_person: {
    description:
      'Creates or updates a person. A new person needs full_name and at least one nickname; nicknames are merged on update. Pass id to update a known person.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) => rpc(ctx, 'upsert_person', { p: json(i), p_actor: await ctx.actor() }),
  },
  upsert_project: {
    description:
      'Creates or updates a project (status active or paused). Aliases are merged on update. Use close_project to complete or cancel one.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) => rpc(ctx, 'upsert_project', { p: json(i), p_actor: await ctx.actor() }),
  },
  upsert_glossary: {
    description:
      'Creates or updates a glossary term (acronym, internal term, nickname or codename) and what it means.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) => rpc(ctx, 'upsert_glossary', { p: json(i), p_actor: await ctx.actor() }),
  },
  merge_people: {
    description:
      'Merges a duplicate person (drop_id) into another (keep_id): links, tasks and agenda items move over and the duplicate is archived. Confirm with the user first.',
    readOnly: false,
    run: async (i, ctx) =>
      rpc(ctx, 'merge_people', { p_keep: i.keep_id, p_drop: i.drop_id, p_actor: await ctx.actor() }),
  },
  close_project: {
    description:
      'Completes or cancels a project with a reason. open_task_policy says whether its open tasks are cancelled or moved to someday. Confirm the policy with the user first.',
    readOnly: false,
    run: async (i, ctx) =>
      rpc(ctx, 'close_project', {
        p_id: i.id,
        p_status: i.status,
        p_reason: i.reason,
        p_open_task_policy: i.open_task_policy,
        p_actor: await ctx.actor(),
      }),
  },

  // ── notes and ideas ────────────────────────────────────────────────────────
  set_idea_stage: {
    description:
      'Moves an idea between seed, exploring, parked, promoted and dropped. Dropping needs a reason.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'set_idea_stage', {
        p_note_id: i.note_id,
        p_stage: i.stage,
        ...(i.reason ? { p_reason: i.reason } : {}),
        p_actor: await ctx.actor(),
      }),
  },
  update_note: {
    description: `Changes a note’s title, body, project or kind. Only the fields passed change. ${CONFLICT_NOTE}`,
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'update_note', {
        p_id: i.id,
        p_patch: json(i.patch),
        p_force: i.force ?? false,
        p_actor: await ctx.actor(),
      }),
  },
  archive_note: {
    description: 'Archives a note. It stays searchable with include_archived and can be restored.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) => rpc(ctx, 'archive_note', { p_id: i.id, p_actor: await ctx.actor() }),
  },
  restore_note: {
    description: 'Restores an archived note.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) => rpc(ctx, 'restore_note', { p_id: i.id, p_actor: await ctx.actor() }),
  },
  link_note: {
    description: 'Links a note to a person, project, task or another note.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'link_note', {
        p_note_id: i.note_id,
        p_target_type: i.target_type,
        p_target_id: i.target_id,
        p_actor: await ctx.actor(),
      }),
  },
  unlink_note: {
    description: 'Removes a link between a note and a person, project, task or note.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'unlink_note', {
        p_note_id: i.note_id,
        p_target_type: i.target_type,
        p_target_id: i.target_id,
        p_actor: await ctx.actor(),
      }),
  },

  // ── preferences ────────────────────────────────────────────────────────────
  set_preferences: {
    description:
      'Changes the user’s preferences: who they are (me), standing preferences (items, replaces the list), time zone and whether to offer reminders. Only the keys passed change.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) => rpc(ctx, 'set_preferences', { p_patch: json(i), p_actor: await ctx.actor() }),
  },

  // ── agenda ─────────────────────────────────────────────────────────────────
  add_agenda_item: {
    description:
      'Adds something to raise with a person next time you meet, optionally tied to a note or task.',
    readOnly: false,
    run: async (i, ctx) =>
      rpc(ctx, 'add_agenda_item', {
        p_person_id: i.person_id,
        p_body: i.body,
        ...(i.source_note_id ? { p_source_note_id: i.source_note_id } : {}),
        ...(i.source_task_id ? { p_source_task_id: i.source_task_id } : {}),
        p_actor: await ctx.actor(),
      }),
  },
  agenda_for: {
    description: 'Lists the open agenda items for a person, oldest first.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) => rpc(ctx, 'agenda_for', { p_person_id: i.person_id }),
  },
  close_agenda_items: {
    description:
      'After a meeting: marks agenda items discussed (each with an outcome) and leaves deferred ones open for next time.',
    readOnly: false,
    run: async (i, ctx) =>
      rpc(ctx, 'close_agenda_items', {
        p_person_id: i.person_id,
        p_discussed: i.discussed.map((d) => d.id),
        p_outcomes: i.discussed.map((d) => d.outcome),
        p_deferred: i.deferred,
        p_actor: await ctx.actor(),
      }),
  },
  drop_agenda_item: {
    description: 'Drops an agenda item that no longer needs raising, with a reason.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'drop_agenda_item', { p_id: i.id, p_reason: i.reason, p_actor: await ctx.actor() }),
  },

  // ── reminders ──────────────────────────────────────────────────────────────
  snooze_reminder: {
    description: 'Moves a reminder to a later time.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'snooze_reminder', { p_id: i.id, p_until: i.until, p_actor: await ctx.actor() }),
  },
  dismiss_reminder: {
    description: 'Dismisses a reminder. A repeating reminder stops repeating.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) => rpc(ctx, 'dismiss_reminder', { p_id: i.id, p_actor: await ctx.actor() }),
  },
  update_reminder: {
    description: 'Changes a reminder’s time, message or repeat rule. recurrence null removes the repeat.',
    readOnly: false,
    idempotent: true,
    run: async (i, ctx) =>
      rpc(ctx, 'update_reminder', { p_id: i.id, p_patch: json(i.patch), p_actor: await ctx.actor() }),
  },

  // ── dashboard reads (§4.9) ─────────────────────────────────────────────────
  list_tasks: {
    description: 'Lists tasks, newest change first, optionally by status or project. Page with before.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) =>
      rpc(ctx, 'list_tasks', {
        ...(i.statuses ? { p_statuses: i.statuses } : {}),
        ...(i.project_id ? { p_project_id: i.project_id } : {}),
        ...(i.limit ? { p_limit: i.limit } : {}),
        ...(i.before ? { p_before: i.before } : {}),
      }),
  },
  list_notes: {
    description:
      'Lists notes and ideas, newest change first, optionally by kind or idea stage. Page with before.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) =>
      rpc(ctx, 'list_notes', {
        ...(i.kind ? { p_kind: i.kind } : {}),
        ...(i.stage ? { p_stage: i.stage } : {}),
        ...(i.include_archived !== undefined ? { p_include_archived: i.include_archived } : {}),
        ...(i.limit ? { p_limit: i.limit } : {}),
        ...(i.before ? { p_before: i.before } : {}),
      }),
  },
  get_note: {
    description: 'Returns one note with its links.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) => rpc(ctx, 'get_note', { p_id: i.id }),
  },
  list_people: {
    description: 'Lists people, newest change first. Page with before.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) =>
      rpc(ctx, 'list_people', {
        ...(i.limit ? { p_limit: i.limit } : {}),
        ...(i.before ? { p_before: i.before } : {}),
      }),
  },
  list_projects: {
    description:
      'Lists projects, newest change first; closed ones only with include_closed. Page with before.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) =>
      rpc(ctx, 'list_projects', {
        ...(i.include_closed !== undefined ? { p_include_closed: i.include_closed } : {}),
        ...(i.limit ? { p_limit: i.limit } : {}),
        ...(i.before ? { p_before: i.before } : {}),
      }),
  },
  list_glossary: {
    description: 'Lists glossary terms, newest change first. Page with before.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) =>
      rpc(ctx, 'list_glossary', {
        ...(i.limit ? { p_limit: i.limit } : {}),
        ...(i.before ? { p_before: i.before } : {}),
      }),
  },
  list_reminders: {
    description: 'Lists pending reminders; fired and dismissed ones only when asked. Page with before.',
    readOnly: true,
    idempotent: true,
    run: (i, ctx) =>
      rpc(ctx, 'list_reminders', {
        ...(i.include_fired !== undefined ? { p_include_fired: i.include_fired } : {}),
        ...(i.include_dismissed !== undefined ? { p_include_dismissed: i.include_dismissed } : {}),
        ...(i.limit ? { p_limit: i.limit } : {}),
        ...(i.before ? { p_before: i.before } : {}),
      }),
  },
  get_preferences: {
    description: 'Returns the user’s preferences, including their time zone.',
    readOnly: true,
    idempotent: true,
    run: (_i, ctx) => rpc(ctx, 'get_preferences', {}),
  },
}

export const TOOL_NAMES = Object.keys(TOOLS) as ToolName[]
