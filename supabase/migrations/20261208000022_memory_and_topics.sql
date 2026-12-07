-- Migration 22: what OASSIS remembers about each Student, and suggested topics
-- Memories belong to one Student. Only that Student and the server read them.
-- A topic groups unanswered questions that one knowledge entry could answer. It
-- holds no answer: nothing reaches the Knowledge Base until an Admin writes it.

-- ---------- Student memory ----------
create table public.student_memories (
  memory_id  uuid         primary key default gen_random_uuid(),
  profile_id uuid         not null references public.profiles (profile_id) on delete cascade,
  -- The message it came from. Deleting that message deletes the memory.
  message_id uuid         references public.messages (message_id) on delete cascade,
  content    varchar(150) not null check (length(btrim(content)) > 0),
  saved_at   timestamptz  not null default now()
);

comment on table public.student_memories is
  'Short facts a Student told OASSIS about themself. Read only by that Student and the server.';

create unique index student_memories_once_idx
  on public.student_memories (profile_id, lower(content));
create index student_memories_message_idx on public.student_memories (message_id);

alter table public.student_details
  add column memory_on boolean not null default true;

revoke all on table public.student_memories from anon, authenticated;
grant select on table public.student_memories to authenticated;
grant all on table public.student_memories to service_role;
alter table public.student_memories enable row level security;

create policy student_memories_select_own on public.student_memories
  for select to authenticated
  using (profile_id = public.current_student_profile_id());

-- Turning it off keeps the list; OASSIS stops using it and adding to it.
create function public.set_my_memory(p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid uuid := public.current_student_profile_id();
begin
  if v_pid is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  insert into public.student_details (profile_id, memory_on)
  values (v_pid, p_on)
  on conflict (profile_id) do update
    set memory_on = excluded.memory_on, updated_at = now();
end;
$$;

-- Deletes the rows for good. Ids of other Students are ignored.
create function public.delete_my_memories(p_memory_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid   uuid := public.current_student_profile_id();
  v_count integer;
begin
  if v_pid is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  delete from public.student_memories
  where profile_id = v_pid and memory_id = any (p_memory_ids);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- Server-side. p_items: [{text, replaces}], where replaces is a memory_id of the
-- same Student or null. Keeps the 20 newest.
create function public.save_student_memories(p_message_id uuid, p_items jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid  uuid;
  v_item jsonb;
  v_text text;
begin
  -- The lock makes a "Delete message" at the same moment wait, then clean up.
  select c.student_profile_id into v_pid
  from public.messages m
  join public.conversations c on c.conversation_id = m.conversation_id
  where m.message_id = p_message_id
    and m.sender_type = 'student'
    and m.archived_at is null
  for share of m;
  if v_pid is null or exists (
    select 1 from public.student_details d
    where d.profile_id = v_pid and not d.memory_on
  ) then
    return;
  end if;

  for v_item in select * from jsonb_array_elements(p_items) loop
    v_text := left(btrim(v_item ->> 'text'), 150);
    continue when coalesce(v_text, '') = '';
    delete from public.student_memories
    where profile_id = v_pid and memory_id = (v_item ->> 'replaces')::uuid;
    insert into public.student_memories (profile_id, message_id, content, saved_at)
    values (v_pid, p_message_id, v_text, clock_timestamp())
    on conflict (profile_id, lower(content)) do nothing;
  end loop;

  delete from public.student_memories
  where profile_id = v_pid and memory_id not in (
    select s.memory_id from public.student_memories s
    where s.profile_id = v_pid
    order by s.saved_at desc, s.memory_id
    limit 20
  );
end;
$$;

-- "Delete message" also removes what OASSIS learned from it.
create function public.forget_deleted_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.student_memories where message_id = new.message_id;
  return null;
end;
$$;

create trigger messages_forget_deleted
  after update of archived_at on public.messages
  for each row when (old.archived_at is null and new.archived_at is not null)
  execute function public.forget_deleted_message();

-- ---------- Suggested topics ----------
create table public.topic_suggestions (
  suggestion_id     uuid         primary key default gen_random_uuid(),
  title             varchar(120) not null check (length(btrim(title)) > 0),
  created_at        timestamptz  not null default now(),
  resolved_at       timestamptz,
  resolved_entry_id uuid         references public.knowledge_entries (entry_id) on delete set null
);

comment on table public.topic_suggestions is
  'Topics that several unanswered questions ask about. Resolved with an entry when an Admin answers it, without one when dismissed.';

alter table public.unanswered_inquiries
  add column suggestion_id uuid references public.topic_suggestions (suggestion_id) on delete set null,
  -- When the AI last looked for a topic for it.
  add column topic_checked_at timestamptz;

create index unanswered_inquiries_suggestion_idx
  on public.unanswered_inquiries (suggestion_id);

revoke all on table public.topic_suggestions from anon, authenticated;
grant all on table public.topic_suggestions to service_role;
alter table public.topic_suggestions enable row level security;

-- Server-side. Null when there is no new question since the last look. Older
-- questions without a topic come along, because a new one may match them.
create function public.get_topic_candidates()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when exists (
    select 1 from public.unanswered_inquiries u
    where u.resolved_at is null and u.suggestion_id is null and u.topic_checked_at is null
  ) then jsonb_build_object(
    'topics', coalesce((
      select jsonb_agg(jsonb_build_object('suggestion_id', s.suggestion_id, 'title', s.title))
      from public.topic_suggestions s
      where s.resolved_at is null
    ), '[]'::jsonb),
    'questions', (
      select jsonb_agg(jsonb_build_object('inquiry_id', q.inquiry_id, 'question', q.inquiry_text))
      from (
        select u.inquiry_id, u.inquiry_text
        from public.unanswered_inquiries u
        where u.resolved_at is null and u.suggestion_id is null
        order by (u.topic_checked_at is null) desc, u.recorded_at desc
        limit 60
      ) q
    )
  ) end
$$;

-- Server-side. p_topics: [{suggestion_id, title, inquiry_ids}]. A new topic needs
-- two questions; an open topic can take one more.
create function public.save_topic_suggestions(p_checked_ids uuid[], p_topics jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item  jsonb;
  v_ids   uuid[];
  v_topic uuid;
  v_saved integer := 0;
begin
  -- Two runs at once would both group the same questions.
  perform pg_advisory_xact_lock(hashtext('topic_suggestions'));

  for v_item in select * from jsonb_array_elements(p_topics) loop
    select array_agg(u.inquiry_id) into v_ids
    from public.unanswered_inquiries u
    where u.inquiry_id = any (p_checked_ids)
      and u.resolved_at is null
      and u.suggestion_id is null
      and (v_item -> 'inquiry_ids') ? u.inquiry_id::text;
    continue when v_ids is null;

    select s.suggestion_id into v_topic
    from public.topic_suggestions s
    where s.suggestion_id = (v_item ->> 'suggestion_id')::uuid and s.resolved_at is null;
    if v_topic is null then
      continue when cardinality(v_ids) < 2;
      insert into public.topic_suggestions (title)
      values (v_item ->> 'title')
      returning suggestion_id into v_topic;
    end if;

    update public.unanswered_inquiries
    set suggestion_id = v_topic
    where inquiry_id = any (v_ids);
    v_saved := v_saved + 1;
  end loop;

  update public.unanswered_inquiries
  set topic_checked_at = now()
  where inquiry_id = any (p_checked_ids);
  return v_saved;
end;
$$;

-- Open topics, the most asked first. No names: only the questions.
create function public.admin_get_topic_suggestions()
returns table (
  suggestion_id uuid, title text, question_count bigint,
  last_asked_at timestamptz, questions jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return query
  select s.suggestion_id, s.title::text, count(*), max(u.recorded_at),
         jsonb_agg(jsonb_build_object(
           'inquiry_id', u.inquiry_id, 'question', u.inquiry_text)
           order by u.recorded_at desc)
  from public.topic_suggestions s
  join public.unanswered_inquiries u
    on u.suggestion_id = s.suggestion_id and u.resolved_at is null
  where s.resolved_at is null
  group by s.suggestion_id
  order by count(*) desc, max(u.recorded_at) desc;
end;
$$;

-- With an entry: answered. Without: dismissed. Its open questions close with it.
create function public.admin_resolve_topic(
  p_suggestion_id uuid,
  p_entry_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_entry_id is not null and not exists (
    select 1 from public.knowledge_entries where entry_id = p_entry_id
  ) then
    raise exception 'not_found: knowledge entry' using errcode = 'P0002';
  end if;

  update public.topic_suggestions
  set resolved_at = now(), resolved_entry_id = p_entry_id
  where suggestion_id = p_suggestion_id and resolved_at is null;
  if not found then
    raise exception 'not_found: open topic' using errcode = 'P0002';
  end if;

  update public.unanswered_inquiries
  set resolved_at = now(), resolved_entry_id = p_entry_id
  where suggestion_id = p_suggestion_id and resolved_at is null;
end;
$$;

-- ---------- function privileges ----------
revoke all on function
  public.set_my_memory(boolean),
  public.delete_my_memories(uuid[]),
  public.save_student_memories(uuid, jsonb),
  public.forget_deleted_message(),
  public.get_topic_candidates(),
  public.save_topic_suggestions(uuid[], jsonb),
  public.admin_get_topic_suggestions(),
  public.admin_resolve_topic(uuid, uuid)
from public, anon, authenticated;

grant execute on function
  public.set_my_memory(boolean),
  public.delete_my_memories(uuid[]),
  public.admin_get_topic_suggestions(),
  public.admin_resolve_topic(uuid, uuid)
to authenticated, service_role;

grant execute on function
  public.save_student_memories(uuid, jsonb),
  public.get_topic_candidates(),
  public.save_topic_suggestions(uuid[], jsonb)
to service_role;
