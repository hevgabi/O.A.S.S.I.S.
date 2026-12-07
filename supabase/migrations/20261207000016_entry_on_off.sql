-- Migration 16: Admins can turn a knowledge entry off without unpublishing it.
-- An entry is retrievable only when it is published, unexpired AND enabled.
-- Turning a whole official file off sets is_enabled on every entry made from it.

alter table public.knowledge_entries
  add column is_enabled boolean not null default true;

comment on column public.knowledge_entries.is_enabled is
  'False hides the entry from OASSIS while keeping its review status.';

grant update (is_enabled) on public.knowledge_entries to authenticated;

-- ---------- retrieval: same functions, plus the is_enabled filter ----------
create or replace function public.get_published_knowledge(
  p_search text default null,
  p_limit integer default 20
)
returns table (
  entry_id uuid, title varchar, content text, category varchar,
  office varchar, updated_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select e.entry_id, e.title, e.content, e.category, e.office, e.updated_at
  from public.knowledge_entries e
  where e.publication_status = 'published'
    and e.is_enabled
    and (e.valid_until is null or e.valid_until >= current_date)
    and (
      nullif(btrim(p_search), '') is null
      or position(lower(btrim(p_search)) in lower(e.title)) > 0
      or position(lower(btrim(p_search)) in lower(e.content)) > 0
    )
  order by e.updated_at desc, e.entry_id
  limit least(greatest(coalesce(p_limit, 20), 1), 100)
$$;

create or replace function public.entries_needing_embedding(p_limit integer default 50)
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
    and e.is_enabled
    and (e.valid_until is null or e.valid_until >= current_date)
    and (k.entry_id is null or k.embedded_at < e.updated_at)
  order by e.updated_at
  limit least(greatest(coalesce(p_limit, 50), 1), 100)
$$;

-- ponytail: ranks every published entry in one query. Add an HNSW index on
-- knowledge_embeddings.embedding past a few thousand entries.
create or replace function public.match_knowledge(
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
      and e.is_enabled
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

-- Changes whenever a usable entry is added, edited, turned off, removed or expires.
create or replace function public.knowledge_version()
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
    and e.is_enabled
    and (e.valid_until is null or e.valid_until >= current_date)
$$;
