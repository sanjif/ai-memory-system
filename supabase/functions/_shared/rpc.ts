// GENERATED from packages/db/src/rpc.ts by scripts/sync-functions.ts. Do not edit; run `pnpm sync:functions`.
// One typed wrapper per Postgres function granted to `authenticated` (SPEC §5).
// Every wrapper takes a SupabaseClient scoped to the caller and throws DbContractError on failure.
import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database } from './database.types.ts'
import { toDbError } from './errors.ts'
import { CaptureResult, DecodeResult, WhoamiResult } from './schemas.ts'

type Fns = Database['public']['Functions']
export type RpcName = keyof Fns
export type RpcArgs<F extends RpcName> = Fns[F]['Args']
export type RpcReturns<F extends RpcName> = Fns[F]['Returns']
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type DbClient = SupabaseClient<Database, any, any>

/** Calls a function and returns its data, or throws DbContractError. */
export async function call<F extends RpcName>(
  client: DbClient,
  fn: F,
  args: RpcArgs<F>,
): Promise<RpcReturns<F>> {
  // supabase-js's rpc generics are stricter than needed for a name chosen at runtime.
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const { data, error } = await (client.rpc as any)(fn, args)
  if (error) throw toDbError(error)
  return data as RpcReturns<F>
}

const w =
  <F extends RpcName>(fn: F) =>
  (client: DbClient, args: RpcArgs<F>) =>
    call(client, fn, args)

// Session
export const whoami = async (client: DbClient) => WhoamiResult.parse(await call(client, 'whoami', {}))
export const decode = async (client: DbClient, args: RpcArgs<'decode'>) =>
  DecodeResult.parse(await call(client, 'decode', args))
export const hotCache = w('hot_cache')
export const getPreferences = w('get_preferences')
export const setPreferences = w('set_preferences')
export const mapOauthClient = w('map_oauth_client')
export const revokeOauthClient = w('revoke_oauth_client')

// Capture
export const capture = async (client: DbClient, args: RpcArgs<'capture'>) =>
  CaptureResult.parse(await call(client, 'capture', args))

// Tasks
export const completeTask = w('complete_task')
export const cancelTask = w('cancel_task')
export const setTaskStatus = w('set_task_status')
export const updateTask = w('update_task')
export const myPlate = w('my_plate')
export const staleTasks = w('stale_tasks')
export const diffExternalTasks = w('diff_external_tasks')

// People, projects, glossary
export const upsertPerson = w('upsert_person')
export const mergePeople = w('merge_people')
export const upsertProject = w('upsert_project')
export const closeProject = w('close_project')
export const upsertGlossary = w('upsert_glossary')

// Notes, ideas, search
export const setIdeaStage = w('set_idea_stage')
export const updateNote = w('update_note')
export const archiveNote = w('archive_note')
export const restoreNote = w('restore_note')
export const linkNote = w('link_note')
export const unlinkNote = w('unlink_note')
export const staleSeeds = w('stale_seeds')
export const semanticSearch = w('semantic_search')
export const hybridSearch = w('hybrid_search')
export const related = w('related')

// Agenda
export const addAgendaItem = w('add_agenda_item')
export const agendaFor = w('agenda_for')
export const closeAgendaItems = w('close_agenda_items')
export const dropAgendaItem = w('drop_agenda_item')
export const staleAgendaItems = w('stale_agenda_items')

// Reminders
export const snoozeReminder = w('snooze_reminder')
export const dismissReminder = w('dismiss_reminder')
export const updateReminder = w('update_reminder')
export const dueReminders = w('due_reminders')

// Exports and dashboard reads
export const exportTasksMd = w('export_tasks_md')
export const exportHotMd = w('export_hot_md')
export const listTasks = w('list_tasks')
export const listNotes = w('list_notes')
export const getNote = w('get_note')
export const listPeople = w('list_people')
export const listProjects = w('list_projects')
export const listGlossary = w('list_glossary')
export const listReminders = w('list_reminders')
