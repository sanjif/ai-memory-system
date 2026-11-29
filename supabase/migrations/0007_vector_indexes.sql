-- 0007 — HNSW cosine indexes (SPEC §2.2). Kept separate so re-embedding can drop and recreate them.

create index people_embedding_hnsw   on public.people   using hnsw (embedding extensions.halfvec_cosine_ops) with (m = 16, ef_construction = 64);
create index projects_embedding_hnsw on public.projects using hnsw (embedding extensions.halfvec_cosine_ops) with (m = 16, ef_construction = 64);
create index tasks_embedding_hnsw    on public.tasks    using hnsw (embedding extensions.halfvec_cosine_ops) with (m = 16, ef_construction = 64);
create index notes_embedding_hnsw    on public.notes    using hnsw (embedding extensions.halfvec_cosine_ops) with (m = 16, ef_construction = 64);
