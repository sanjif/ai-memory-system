// GENERATED from packages/db/src/database.types.ts by scripts/sync-functions.ts. Do not edit; run `pnpm sync:functions`.
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  graphql_public: {
    Tables: {
      [_ in never]: never
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      graphql: {
        Args: { extensions?: Json; operationName?: string; query?: string; variables?: Json }
        Returns: Json
      }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
  public: {
    Tables: {
      agenda_items: {
        Row: {
          body: string
          created_at: string
          deferred_count: number
          discussed_at: string | null
          id: string
          outcome: string | null
          owner_id: string
          person_id: string
          sort_order: number | null
          source_note_id: string | null
          source_task_id: string | null
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          body: string
          created_at?: string
          deferred_count?: number
          discussed_at?: string | null
          id?: string
          outcome?: string | null
          owner_id?: string
          person_id: string
          sort_order?: number | null
          source_note_id?: string | null
          source_task_id?: string | null
          updated_at?: string
          updated_by?: string
        }
        Update: {
          body?: string
          created_at?: string
          deferred_count?: number
          discussed_at?: string | null
          id?: string
          outcome?: string | null
          owner_id?: string
          person_id?: string
          sort_order?: number | null
          source_note_id?: string | null
          source_task_id?: string | null
          updated_at?: string
          updated_by?: string
        }
        Relationships: [
          {
            foreignKeyName: 'agenda_items_person_id_fkey'
            columns: ['person_id']
            isOneToOne: false
            referencedRelation: 'people'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'agenda_items_source_note_id_fkey'
            columns: ['source_note_id']
            isOneToOne: false
            referencedRelation: 'notes'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'agenda_items_source_task_id_fkey'
            columns: ['source_task_id']
            isOneToOne: false
            referencedRelation: 'tasks'
            referencedColumns: ['id']
          },
        ]
      }
      app_settings: {
        Row: {
          key: string
          value: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          key: string
          value: NonNullable<Json>
        }
        Update: {
          key?: string
          value?: NonNullable<Json>
        }
        Relationships: []
      }
      glossary: {
        Row: {
          context: string | null
          created_at: string
          id: string
          is_hot: boolean
          kind: Database['public']['Enums']['glossary_kind']
          last_referenced_at: string | null
          meaning: string
          owner_id: string
          ref_person_id: string | null
          ref_project_id: string | null
          term: string
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          context?: string | null
          created_at?: string
          id?: string
          is_hot?: boolean
          kind: Database['public']['Enums']['glossary_kind']
          last_referenced_at?: string | null
          meaning: string
          owner_id?: string
          ref_person_id?: string | null
          ref_project_id?: string | null
          term: string
          updated_at?: string
          updated_by?: string
        }
        Update: {
          context?: string | null
          created_at?: string
          id?: string
          is_hot?: boolean
          kind?: Database['public']['Enums']['glossary_kind']
          last_referenced_at?: string | null
          meaning?: string
          owner_id?: string
          ref_person_id?: string | null
          ref_project_id?: string | null
          term?: string
          updated_at?: string
          updated_by?: string
        }
        Relationships: [
          {
            foreignKeyName: 'glossary_ref_person_id_fkey'
            columns: ['ref_person_id']
            isOneToOne: false
            referencedRelation: 'people'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'glossary_ref_project_id_fkey'
            columns: ['ref_project_id']
            isOneToOne: false
            referencedRelation: 'projects'
            referencedColumns: ['id']
          },
        ]
      }
      job_runs: {
        Row: {
          error: string | null
          finished_at: string | null
          id: number
          job: string
          rows_affected: number | null
          started_at: string
        }
        ComputedFields: never
        Insert: {
          error?: string | null
          finished_at?: string | null
          id?: never
          job: string
          rows_affected?: number | null
          started_at: string
        }
        Update: {
          error?: string | null
          finished_at?: string | null
          id?: never
          job?: string
          rows_affected?: number | null
          started_at?: string
        }
        Relationships: []
      }
      note_links: {
        Row: {
          created_at: string
          id: string
          note_id: string
          owner_id: string
          removed_at: string | null
          target_id: string
          target_type: Database['public']['Enums']['link_target']
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          note_id: string
          owner_id?: string
          removed_at?: string | null
          target_id: string
          target_type: Database['public']['Enums']['link_target']
          updated_at?: string
          updated_by?: string
        }
        Update: {
          created_at?: string
          id?: string
          note_id?: string
          owner_id?: string
          removed_at?: string | null
          target_id?: string
          target_type?: Database['public']['Enums']['link_target']
          updated_at?: string
          updated_by?: string
        }
        Relationships: [
          {
            foreignKeyName: 'note_links_note_id_fkey'
            columns: ['note_id']
            isOneToOne: false
            referencedRelation: 'notes'
            referencedColumns: ['id']
          },
        ]
      }
      notes: {
        Row: {
          archived_at: string | null
          body: string
          captured_at: string
          created_at: string
          drop_reason: string | null
          embedding: unknown
          fts: unknown
          id: string
          kind: Database['public']['Enums']['note_kind']
          owner_id: string
          project_id: string | null
          source: Database['public']['Enums']['capture_source'] | null
          stage: Database['public']['Enums']['idea_stage'] | null
          title: string | null
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          archived_at?: string | null
          body: string
          captured_at?: string
          created_at?: string
          drop_reason?: string | null
          embedding?: unknown
          fts?: never
          id?: string
          kind?: Database['public']['Enums']['note_kind']
          owner_id?: string
          project_id?: string | null
          source?: Database['public']['Enums']['capture_source'] | null
          stage?: Database['public']['Enums']['idea_stage'] | null
          title?: string | null
          updated_at?: string
          updated_by?: string
        }
        Update: {
          archived_at?: string | null
          body?: string
          captured_at?: string
          created_at?: string
          drop_reason?: string | null
          embedding?: unknown
          fts?: never
          id?: string
          kind?: Database['public']['Enums']['note_kind']
          owner_id?: string
          project_id?: string | null
          source?: Database['public']['Enums']['capture_source'] | null
          stage?: Database['public']['Enums']['idea_stage'] | null
          title?: string | null
          updated_at?: string
          updated_by?: string
        }
        Relationships: [
          {
            foreignKeyName: 'notes_project_id_fkey'
            columns: ['project_id']
            isOneToOne: false
            referencedRelation: 'projects'
            referencedColumns: ['id']
          },
        ]
      }
      oauth_clients: {
        Row: {
          actor: string
          client_id: string
          created_at: string
          id: string
          label: string | null
          owner_id: string
          revoked_at: string | null
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          actor: string
          client_id: string
          created_at?: string
          id?: string
          label?: string | null
          owner_id?: string
          revoked_at?: string | null
          updated_at?: string
          updated_by?: string
        }
        Update: {
          actor?: string
          client_id?: string
          created_at?: string
          id?: string
          label?: string | null
          owner_id?: string
          revoked_at?: string | null
          updated_at?: string
          updated_by?: string
        }
        Relationships: []
      }
      people: {
        Row: {
          archived_at: string | null
          body: string | null
          communication_prefs: string | null
          created_at: string
          embedding: unknown
          fts: unknown
          full_name: string
          id: string
          is_hot: boolean
          last_referenced_at: string | null
          nicknames: string[]
          owner_id: string
          reports_to: string | null
          role: string | null
          team: string | null
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          archived_at?: string | null
          body?: string | null
          communication_prefs?: string | null
          created_at?: string
          embedding?: unknown
          fts?: never
          full_name: string
          id?: string
          is_hot?: boolean
          last_referenced_at?: string | null
          nicknames: string[]
          owner_id?: string
          reports_to?: string | null
          role?: string | null
          team?: string | null
          updated_at?: string
          updated_by?: string
        }
        Update: {
          archived_at?: string | null
          body?: string | null
          communication_prefs?: string | null
          created_at?: string
          embedding?: unknown
          fts?: never
          full_name?: string
          id?: string
          is_hot?: boolean
          last_referenced_at?: string | null
          nicknames?: string[]
          owner_id?: string
          reports_to?: string | null
          role?: string | null
          team?: string | null
          updated_at?: string
          updated_by?: string
        }
        Relationships: [
          {
            foreignKeyName: 'people_reports_to_fkey'
            columns: ['reports_to']
            isOneToOne: false
            referencedRelation: 'people'
            referencedColumns: ['id']
          },
        ]
      }
      preferences: {
        Row: {
          created_at: string
          id: string
          items: NonNullable<Json>
          me: string | null
          offer_reminders: boolean
          owner_id: string
          reminder_offers_declined: number
          timezone: string
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          items?: NonNullable<Json>
          me?: string | null
          offer_reminders?: boolean
          owner_id?: string
          reminder_offers_declined?: number
          timezone?: string
          updated_at?: string
          updated_by?: string
        }
        Update: {
          created_at?: string
          id?: string
          items?: NonNullable<Json>
          me?: string | null
          offer_reminders?: boolean
          owner_id?: string
          reminder_offers_declined?: number
          timezone?: string
          updated_at?: string
          updated_by?: string
        }
        Relationships: []
      }
      projects: {
        Row: {
          aliases: string[]
          body: string | null
          close_reason: string | null
          closed_at: string | null
          created_at: string
          embedding: unknown
          fts: unknown
          id: string
          is_hot: boolean
          last_referenced_at: string | null
          name: string
          owner_id: string
          status: Database['public']['Enums']['project_status']
          summary: string | null
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          aliases?: string[]
          body?: string | null
          close_reason?: string | null
          closed_at?: string | null
          created_at?: string
          embedding?: unknown
          fts?: never
          id?: string
          is_hot?: boolean
          last_referenced_at?: string | null
          name: string
          owner_id?: string
          status?: Database['public']['Enums']['project_status']
          summary?: string | null
          updated_at?: string
          updated_by?: string
        }
        Update: {
          aliases?: string[]
          body?: string | null
          close_reason?: string | null
          closed_at?: string | null
          created_at?: string
          embedding?: unknown
          fts?: never
          id?: string
          is_hot?: boolean
          last_referenced_at?: string | null
          name?: string
          owner_id?: string
          status?: Database['public']['Enums']['project_status']
          summary?: string | null
          updated_at?: string
          updated_by?: string
        }
        Relationships: []
      }
      reminders: {
        Row: {
          agenda_item_id: string | null
          channel: Database['public']['Enums']['reminder_channel']
          created_at: string
          dismissed_at: string | null
          fired_at: string | null
          id: string
          message: string
          note_id: string | null
          owner_id: string
          recurrence: string | null
          remind_at: string
          snoozed_until: string | null
          task_id: string | null
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          agenda_item_id?: string | null
          channel?: Database['public']['Enums']['reminder_channel']
          created_at?: string
          dismissed_at?: string | null
          fired_at?: string | null
          id?: string
          message: string
          note_id?: string | null
          owner_id?: string
          recurrence?: string | null
          remind_at: string
          snoozed_until?: string | null
          task_id?: string | null
          updated_at?: string
          updated_by?: string
        }
        Update: {
          agenda_item_id?: string | null
          channel?: Database['public']['Enums']['reminder_channel']
          created_at?: string
          dismissed_at?: string | null
          fired_at?: string | null
          id?: string
          message?: string
          note_id?: string | null
          owner_id?: string
          recurrence?: string | null
          remind_at?: string
          snoozed_until?: string | null
          task_id?: string | null
          updated_at?: string
          updated_by?: string
        }
        Relationships: [
          {
            foreignKeyName: 'reminders_agenda_item_id_fkey'
            columns: ['agenda_item_id']
            isOneToOne: false
            referencedRelation: 'agenda_items'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'reminders_note_id_fkey'
            columns: ['note_id']
            isOneToOne: false
            referencedRelation: 'notes'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'reminders_task_id_fkey'
            columns: ['task_id']
            isOneToOne: false
            referencedRelation: 'tasks'
            referencedColumns: ['id']
          },
        ]
      }
      task_notes: {
        Row: {
          body: string
          created_at: string
          id: string
          owner_id: string
          sort_order: number | null
          task_id: string
          updated_at: string
          updated_by: string
        }
        ComputedFields: never
        Insert: {
          body: string
          created_at?: string
          id?: string
          owner_id?: string
          sort_order?: number | null
          task_id: string
          updated_at?: string
          updated_by?: string
        }
        Update: {
          body?: string
          created_at?: string
          id?: string
          owner_id?: string
          sort_order?: number | null
          task_id?: string
          updated_at?: string
          updated_by?: string
        }
        Relationships: [
          {
            foreignKeyName: 'task_notes_task_id_fkey'
            columns: ['task_id']
            isOneToOne: false
            referencedRelation: 'tasks'
            referencedColumns: ['id']
          },
        ]
      }
      tasks: {
        Row: {
          archived_at: string | null
          cancel_reason: string | null
          cancelled_at: string | null
          completed_at: string | null
          context: string | null
          created_at: string
          due_date: string | null
          embedding: unknown
          external_id: string | null
          external_source: string | null
          external_url: string | null
          for_person_id: string | null
          fts: unknown
          id: string
          owner_id: string
          project_id: string | null
          sort_order: number | null
          source: Database['public']['Enums']['capture_source']
          status: Database['public']['Enums']['task_status']
          title: string
          updated_at: string
          updated_by: string
          waiting_since: string | null
        }
        ComputedFields: never
        Insert: {
          archived_at?: string | null
          cancel_reason?: string | null
          cancelled_at?: string | null
          completed_at?: string | null
          context?: string | null
          created_at?: string
          due_date?: string | null
          embedding?: unknown
          external_id?: string | null
          external_source?: string | null
          external_url?: string | null
          for_person_id?: string | null
          fts?: never
          id?: string
          owner_id?: string
          project_id?: string | null
          sort_order?: number | null
          source?: Database['public']['Enums']['capture_source']
          status?: Database['public']['Enums']['task_status']
          title: string
          updated_at?: string
          updated_by?: string
          waiting_since?: string | null
        }
        Update: {
          archived_at?: string | null
          cancel_reason?: string | null
          cancelled_at?: string | null
          completed_at?: string | null
          context?: string | null
          created_at?: string
          due_date?: string | null
          embedding?: unknown
          external_id?: string | null
          external_source?: string | null
          external_url?: string | null
          for_person_id?: string | null
          fts?: never
          id?: string
          owner_id?: string
          project_id?: string | null
          sort_order?: number | null
          source?: Database['public']['Enums']['capture_source']
          status?: Database['public']['Enums']['task_status']
          title?: string
          updated_at?: string
          updated_by?: string
          waiting_since?: string | null
        }
        Relationships: [
          {
            foreignKeyName: 'tasks_for_person_id_fkey'
            columns: ['for_person_id']
            isOneToOne: false
            referencedRelation: 'people'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'tasks_project_id_fkey'
            columns: ['project_id']
            isOneToOne: false
            referencedRelation: 'projects'
            referencedColumns: ['id']
          },
        ]
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      add_agenda_item: {
        Args: {
          p_actor?: string
          p_body: string
          p_person_id: string
          p_source_note_id?: string
          p_source_task_id?: string
        }
        Returns: Json
      }
      agenda_for: { Args: { p_person_id: string }; Returns: Json }
      archive_note: { Args: { p_actor?: string; p_id: string }; Returns: Json }
      cancel_task: { Args: { p_actor?: string; p_id: string; p_reason: string }; Returns: Json }
      capture: { Args: { p_actor?: string; p_payload: Json }; Returns: Json }
      close_agenda_items: {
        Args: {
          p_actor?: string
          p_deferred?: string[]
          p_discussed: string[]
          p_outcomes: string[]
          p_person_id: string
        }
        Returns: Json
      }
      close_project: {
        Args: {
          p_actor?: string
          p_id: string
          p_open_task_policy: string
          p_reason: string
          p_status: Database['public']['Enums']['project_status']
        }
        Returns: Json
      }
      complete_task: { Args: { p_actor?: string; p_force?: boolean; p_id: string }; Returns: Json }
      decode: { Args: { p_actor?: string; p_tokens: string[] }; Returns: Json }
      diff_external_tasks: { Args: { p_incoming: Json; p_source: string }; Returns: Json }
      dismiss_reminder: { Args: { p_actor?: string; p_id: string }; Returns: Json }
      drop_agenda_item: { Args: { p_actor?: string; p_id: string; p_reason: string }; Returns: Json }
      due_reminders: { Args: { p_now?: string }; Returns: Json }
      export_hot_md: { Args: { p_now?: string }; Returns: string }
      export_tasks_md: { Args: { p_now?: string }; Returns: string }
      get_note: { Args: { p_id: string }; Returns: Json }
      get_preferences: { Args: Record<PropertyKey, never>; Returns: Json }
      hot_cache: { Args: { p_now?: string }; Returns: Json }
      hybrid_search: {
        Args: {
          p_full_text_weight?: number
          p_include_archived?: boolean
          p_limit?: number
          p_query: string
          p_query_embedding?: unknown
          p_rrf_k?: number
          p_semantic_weight?: number
        }
        Returns: {
          id: string
          score: number
          snippet: string
          title: string
          type: string
        }[]
      }
      link_note: {
        Args: {
          p_actor?: string
          p_note_id: string
          p_target_id: string
          p_target_type: Database['public']['Enums']['link_target']
        }
        Returns: Json
      }
      list_glossary: { Args: { p_before?: string; p_limit?: number }; Returns: Json }
      list_notes: {
        Args: {
          p_before?: string
          p_include_archived?: boolean
          p_kind?: Database['public']['Enums']['note_kind']
          p_limit?: number
          p_stage?: Database['public']['Enums']['idea_stage']
        }
        Returns: Json
      }
      list_people: { Args: { p_before?: string; p_limit?: number }; Returns: Json }
      list_projects: {
        Args: { p_before?: string; p_include_closed?: boolean; p_limit?: number }
        Returns: Json
      }
      list_reminders: {
        Args: {
          p_before?: string
          p_include_dismissed?: boolean
          p_include_fired?: boolean
          p_limit?: number
        }
        Returns: Json
      }
      list_tasks: {
        Args: {
          p_before?: string
          p_limit?: number
          p_project_id?: string
          p_statuses?: Database['public']['Enums']['task_status'][]
        }
        Returns: Json
      }
      map_oauth_client: { Args: { p_actor: string; p_client_id: string; p_label?: string }; Returns: Json }
      merge_people: { Args: { p_actor?: string; p_drop: string; p_keep: string }; Returns: Json }
      my_plate: { Args: { p_now?: string }; Returns: Json }
      related: {
        Args: { p_id: string; p_limit?: number; p_type: Database['public']['Enums']['link_target'] }
        Returns: Json
      }
      restore_note: { Args: { p_actor?: string; p_id: string }; Returns: Json }
      revoke_oauth_client: { Args: { p_client_id: string }; Returns: Json }
      semantic_search: {
        Args: { p_include_archived?: boolean; p_limit?: number; p_query_embedding: unknown }
        Returns: {
          id: string
          score: number
          snippet: string
          title: string
          type: string
        }[]
      }
      set_idea_stage: {
        Args: {
          p_actor?: string
          p_note_id: string
          p_reason?: string
          p_stage: Database['public']['Enums']['idea_stage']
        }
        Returns: Json
      }
      set_preferences: { Args: { p_actor?: string; p_patch: Json }; Returns: Json }
      set_task_status: {
        Args: { p_actor?: string; p_id: string; p_status: Database['public']['Enums']['task_status'] }
        Returns: Json
      }
      snooze_reminder: { Args: { p_actor?: string; p_id: string; p_until: string }; Returns: Json }
      stale_agenda_items: { Args: { p_now?: string }; Returns: Json }
      stale_seeds: { Args: { p_days?: number; p_now?: string }; Returns: Json }
      stale_tasks: {
        Args: { p_days?: number; p_now?: string }
        Returns: {
          archived_at: string | null
          cancel_reason: string | null
          cancelled_at: string | null
          completed_at: string | null
          context: string | null
          created_at: string
          due_date: string | null
          embedding: unknown
          external_id: string | null
          external_source: string | null
          external_url: string | null
          for_person_id: string | null
          fts: unknown
          id: string
          owner_id: string
          project_id: string | null
          sort_order: number | null
          source: Database['public']['Enums']['capture_source']
          status: Database['public']['Enums']['task_status']
          title: string
          updated_at: string
          updated_by: string
          waiting_since: string | null
        }[]
        SetofOptions: {
          from: '*'
          to: 'tasks'
          isOneToOne: false
          isSetofReturn: true
        }
      }
      unlink_note: {
        Args: {
          p_actor?: string
          p_note_id: string
          p_target_id: string
          p_target_type: Database['public']['Enums']['link_target']
        }
        Returns: Json
      }
      update_note: {
        Args: { p_actor?: string; p_force?: boolean; p_id: string; p_patch: Json }
        Returns: Json
      }
      update_reminder: {
        Args: { p_actor?: string; p_id: string; p_now?: string; p_patch: Json }
        Returns: Json
      }
      update_task: {
        Args: { p_actor?: string; p_force?: boolean; p_id: string; p_patch: Json }
        Returns: Json
      }
      upsert_glossary: { Args: { p: Json; p_actor?: string }; Returns: Json }
      upsert_person: { Args: { p: Json; p_actor?: string }; Returns: Json }
      upsert_project: { Args: { p: Json; p_actor?: string }; Returns: Json }
      whoami: { Args: Record<PropertyKey, never>; Returns: Json }
    }
    Enums: {
      capture_source: 'self' | 'transcript' | 'email' | 'message' | 'tracker'
      glossary_kind: 'acronym' | 'internal_term' | 'nickname' | 'codename'
      idea_stage: 'seed' | 'exploring' | 'parked' | 'promoted' | 'dropped'
      link_target: 'person' | 'project' | 'task' | 'note'
      note_kind: 'note' | 'idea' | 'meeting' | 'decision' | 'reference'
      project_status: 'active' | 'paused' | 'completed' | 'cancelled'
      reminder_channel: 'dashboard'
      task_status: 'active' | 'waiting' | 'someday' | 'done' | 'cancelled'
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, 'public'>]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    keyof (DefaultSchema['Tables'] & DefaultSchema['Views']) | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Views'])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Views'])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema['Tables'] & DefaultSchema['Views'])
    ? (DefaultSchema['Tables'] & DefaultSchema['Views'])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    keyof DefaultSchema['Tables'] | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables']
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema['Tables']
    ? DefaultSchema['Tables'][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    keyof DefaultSchema['Tables'] | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables']
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema['Tables']
    ? DefaultSchema['Tables'][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    keyof DefaultSchema['Enums'] | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions['schema']]['Enums']
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions['schema']]['Enums'][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema['Enums']
    ? DefaultSchema['Enums'][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    keyof DefaultSchema['CompositeTypes'] | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions['schema']]['CompositeTypes']
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions['schema']]['CompositeTypes'][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema['CompositeTypes']
    ? DefaultSchema['CompositeTypes'][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  graphql_public: {
    Enums: {},
  },
  public: {
    Enums: {
      capture_source: ['self', 'transcript', 'email', 'message', 'tracker'],
      glossary_kind: ['acronym', 'internal_term', 'nickname', 'codename'],
      idea_stage: ['seed', 'exploring', 'parked', 'promoted', 'dropped'],
      link_target: ['person', 'project', 'task', 'note'],
      note_kind: ['note', 'idea', 'meeting', 'decision', 'reference'],
      project_status: ['active', 'paused', 'completed', 'cancelled'],
      reminder_channel: ['dashboard'],
      task_status: ['active', 'waiting', 'someday', 'done', 'cancelled'],
    },
  },
} as const
