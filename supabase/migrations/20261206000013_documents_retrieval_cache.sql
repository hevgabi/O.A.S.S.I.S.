-- Migration 13: knowledge documents, hybrid retrieval, response cache, traces
-- * Admins upload an official file; the ingest-document Edge Function reads it
--   once with Gemini and saves draft knowledge entries linked to the file.
-- * Published entries get Gemini embeddings (pgvector). match_knowledge ranks
--   them by vector similarity and full-text match (Reciprocal Rank Fusion).
-- * response_cache reuses answers until the published knowledge changes.
-- * reply_traces records how each reply was produced, without question text.
-- All new objects are server-side except the Admin document list/delete and
-- the Admin trace read.

create extension if not exists vector with schema extensions;

-- ---------- Documents ----------
create table public.knowledge_documents (
  document_id            uuid         primary key default gen_random_uuid(),
  file_name              varchar(255) not null check (length(btrim(file_name)) > 0),
  mime_type              varchar(100) not null,
  storage_path           text         not null unique,
  status                 varchar(12)  not null default 'processing'
                         check (status in ('processing', 'ready', 'failed')),
  entry_count            integer      not null default 0,
  error_message          text,
  uploaded_by_profile_id uuid         not null
                         references public.profiles (profile_id) on delete restrict,
  uploaded_at            timestamptz  not null default now(),
  processed_at           timestamptz
);

comment on table public.knowledge_documents is
  'Official files an Admin uploaded. OASSIS reads each file once and stores the result as draft knowledge entries.';

-- Entries made from a file go away with the file.
alter table public.knowledge_entries
  add column source_document_id uuid
    references public.knowledge_documents (document_id) on delete cascade;

create index knowledge_entries_source_idx
  on public.knowledge_entries (source_document_id);

revoke all on table public.knowledge_documents from anon, authenticated;
grant select, delete on table public.knowledge_documents to authenticated;
grant all on table public.knowledge_documents to service_role;
alter table public.knowledge_documents enable row level security;

create policy documents_admin_select on public.knowledge_documents
  for select to authenticated using (public.is_admin());
create policy documents_admin_delete on public.knowledge_documents
  for delete to authenticated using (public.is_admin());

-- Original files. Private; only the Edge Function (service role) touches it.
insert into storage.buckets (id, name, public, file_size_limit)
values ('knowledge-files', 'knowledge-files', false, 10485760)
on conflict (id) do nothing;

-- ---------- Embeddings and hybrid retrieval ----------
create table public.knowledge_embeddings (
  entry_id    uuid        primary key
              references public.knowledge_entries (entry_id) on delete cascade,
  embedding   extensions.vector(768) not null,
  embedded_at timestamptz not null default now()
);

comment on table public.knowledge_embeddings is
  'Gemini embedding of a knowledge entry (title, office and content). Server-side only.';

revoke all on table public.knowledge_embeddings from anon, authenticated;
grant all on table public.knowledge_embeddings to service_role;
alter table public.knowledge_embeddings enable row level security;

-- Published, unexpired entries with no embedding or an outdated one.
create function public.entries_needing_embedding(p_limit integer default 50)
returns table (entry_id uuid, title varchar, content text, office varchar)
language sql
stable
security definer
set search_path = ''
as $$
  select e.entry_id, e.title, e.content, e.office
  from public.knowledge_entries e
  left join public.knowledge_embeddings k on k.entry_id = e.entry_id
  where e.publication_status = 'published'
    and (e.valid_until is null or e.valid_until >= current_date)
    and (k.entry_id is null or k.embedded_at < e.updated_at)
  order by e.updated_at
  limit least(greatest(coalesce(p_limit, 50), 1), 100)
$$;

-- ponytail: ranks every published entry in one query. Add an HNSW index on
-- knowledge_embeddings.embedding past a few thousand entries.
create function public.match_knowledge(
  p_query text,
  p_embedding extensions.vector(768) default null,
  p_limit integer default 12
)
returns table (
  entry_id uuid, title varchar, content text, category varchar, office varchar
)
language sql
stable
security definer
set search_path = ''
as $$
  with live as (
    select e.entry_id, e.title, e.content, e.category, e.office, e.updated_at,
           to_tsvector('simple', e.title || ' ' || coalesce(e.office, '') || ' ' || e.content) as doc
    from public.knowledge_entries e
    where e.publication_status = 'published'
      and (e.valid_until is null or e.valid_until >= current_date)
  ),
  -- Any word may match (OR), so a long Taglish question still finds entries.
  query as (
    select to_tsquery('simple', coalesce(nullif(array_to_string(array_remove(
             regexp_split_to_array(lower(regexp_replace(coalesce(p_query, ''),
               '[^[:alnum:][:space:]]', ' ', 'g')), '[[:space:]]+'), ''),
             ' | '), ''), 'zzzznomatch')) as q
  ),
  by_vector as (
    select l.entry_id,
           row_number() over (
             order by k.embedding operator(extensions.<=>) p_embedding
           ) as rank
    from live l
    join public.knowledge_embeddings k on k.entry_id = l.entry_id
    where p_embedding is not null
    order by k.embedding operator(extensions.<=>) p_embedding
    limit 30
  ),
  by_text as (
    select l.entry_id,
           row_number() over (order by ts_rank(l.doc, query.q) desc) as rank
    from live l, query
    where l.doc @@ query.q
    order by ts_rank(l.doc, query.q) desc
    limit 30
  ),
  fused as (
    select f.entry_id, sum(1.0 / (60 + f.rank)) as score
    from (select * from by_vector union all select * from by_text) f
    group by f.entry_id
  )
  select l.entry_id, l.title, l.content, l.category, l.office
  from fused f
  join live l on l.entry_id = f.entry_id
  order by f.score desc, l.updated_at desc
  limit least(greatest(coalesce(p_limit, 12), 1), 50)
$$;

-- Changes whenever a published entry is added, edited, removed or expires.
create function public.knowledge_version()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select md5(coalesce(string_agg(e.entry_id::text || e.updated_at::text, ','
                                 order by e.entry_id), '')
             || current_date::text)
  from public.knowledge_entries e
  where e.publication_status = 'published'
    and (e.valid_until is null or e.valid_until >= current_date)
$$;

-- ---------- Response cache ----------
create table public.response_cache (
  question_key      text        primary key,
  knowledge_version text        not null,
  answer            text        not null,
  answered          boolean     not null,
  source_ids        uuid[]      not null default '{}',
  created_at        timestamptz not null default now(),
  expires_at        timestamptz not null default now() + interval '7 days',
  hit_count         integer     not null default 0
);

comment on table public.response_cache is
  'Validated answers to first questions (no conversation context), reused while the published knowledge is unchanged. Server-side only.';

revoke all on table public.response_cache from anon, authenticated;
grant all on table public.response_cache to service_role;
alter table public.response_cache enable row level security;

-- ---------- Reply traces ----------
create table public.reply_traces (
  trace_id      uuid        primary key default gen_random_uuid(),
  created_at    timestamptz not null default now(),
  channel       varchar(10) not null check (channel in ('student', 'visitor')),
  method        varchar(14) not null
                check (method in ('llm', 'cache', 'rate_limited', 'error')),
  answered      boolean,
  retrieved_ids uuid[]      not null default '{}',
  source_ids    uuid[]      not null default '{}',
  model         varchar(60),
  latency_ms    integer,
  input_tokens  integer,
  output_tokens integer
);

comment on table public.reply_traces is
  'How each OASSIS reply was produced: method, retrieved and cited entries, model, latency and tokens. No question text or user identity.';

create index reply_traces_created_idx on public.reply_traces (created_at desc);

revoke all on table public.reply_traces from anon, authenticated;
grant select on table public.reply_traces to authenticated;
grant all on table public.reply_traces to service_role;
alter table public.reply_traces enable row level security;

create policy traces_admin_select on public.reply_traces
  for select to authenticated using (public.is_admin());

-- ---------- function privileges ----------
revoke all on function
  public.entries_needing_embedding(integer),
  public.match_knowledge(text, extensions.vector, integer),
  public.knowledge_version()
from public, anon, authenticated;

grant execute on function
  public.entries_needing_embedding(integer),
  public.match_knowledge(text, extensions.vector, integer),
  public.knowledge_version()
to service_role;
