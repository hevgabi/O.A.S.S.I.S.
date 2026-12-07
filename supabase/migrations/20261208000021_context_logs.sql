-- Migration 21: delete a message with its reply, and context logs
-- A context log is one topic a Student talked about: a title, a summary,
-- keywords, and the questions and answers inside. The build-logs Edge Function
-- writes it once the conversation has been quiet for 10 minutes. It replaces the
-- one-hour keyword procedure and keeps using chat_sessions.
-- Only logged questions are used, so personal messages never reach it.

-- ---------- Delete: the OASSIS reply is hidden with the message ----------
alter table public.messages drop constraint messages_only_student_edited;
alter table public.messages add constraint messages_only_student_edited
  check (sender_type = 'student' or edited_at is null);

create or replace function public.archive_my_message(p_message_id uuid)
returns public.messages
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid uuid := public.current_student_profile_id();
  v_msg public.messages;
begin
  if v_pid is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  update public.messages m
  set archived_at = now()
  from public.conversations c
  where m.message_id = p_message_id
    and c.conversation_id = m.conversation_id
    and c.student_profile_id = v_pid
    and m.sender_type = 'student'
    and m.archived_at is null
  returning m.* into v_msg;

  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;

  -- The reply is the next message, the same rule chat-reply uses.
  update public.messages r
  set archived_at = now()
  where r.sender_type = 'oassis'
    and r.archived_at is null
    and r.message_id = (
      select n.message_id
      from public.messages n
      where n.conversation_id = v_msg.conversation_id
        and (n.sent_at, n.message_id) > (v_msg.sent_at, v_msg.message_id)
      order by n.sent_at, n.message_id
      limit 1
    );
  return v_msg;
end;
$$;

-- ---------- columns ----------
alter table public.chat_sessions
  add column title   varchar(120),
  add column summary varchar(500);

alter table public.interaction_logs
  add column session_id  uuid references public.chat_sessions (session_id) on delete set null,
  add column answer_text text,
  add column answered    boolean;

create index interaction_logs_session_idx on public.interaction_logs (session_id);

-- When build-logs last took this conversation, so two runs do not share it.
alter table public.conversations add column logs_claimed_at timestamptz;

-- Both Visitor rows were written in one transaction, so recorded_at is the same.
update public.interaction_logs l
set answered = not exists (
  select 1 from public.unanswered_inquiries u
  where (l.message_id is not null and u.message_id = l.message_id)
     or (l.message_id is null and u.message_id is null
         and u.recorded_at = l.recorded_at and u.inquiry_text = l.question_text)
);

-- ---------- the one-hour procedure is replaced ----------
update public.chat_sessions set ended_at = last_activity_at where ended_at is null;

create or replace function public.send_student_message(p_content text)
returns public.messages
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid  uuid := public.current_student_profile_id();
  v_text text := btrim(coalesce(p_content, ''));
  v_conv public.conversations;
  v_msg  public.messages;
begin
  if v_pid is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_text = '' or length(v_text) > 4000 then
    raise exception 'invalid_input: content must be 1 to 4000 characters'
      using errcode = '22023';
  end if;

  v_conv := public.get_or_create_my_conversation();

  insert into public.messages (conversation_id, sender_type, content)
  values (v_conv.conversation_id, 'student', v_text)
  returning * into v_msg;

  update public.conversations
  set last_activity_at = v_msg.sent_at
  where conversation_id = v_conv.conversation_id;

  return v_msg;
end;
$$;

drop function public.close_idle_chat_sessions(interval, uuid);
drop function public.extract_session_keywords(uuid, timestamptz);

-- ---------- server-side: log a question ----------
-- p_answer is the copy Admins see. Leave it null when the answer may contain
-- something personal. Safe to call twice.
drop function public.log_student_question(uuid, boolean);
create function public.log_student_question(
  p_message_id uuid,
  p_answered boolean,
  p_answer text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_text text;
begin
  select m.content into v_text
  from public.messages m
  where m.message_id = p_message_id and m.sender_type = 'student';
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;

  insert into public.interaction_logs (message_id, question_text, answer_text, answered)
  select p_message_id, v_text, nullif(btrim(p_answer), ''), p_answered
  where not exists (
    select 1 from public.interaction_logs l where l.message_id = p_message_id
  );

  if not p_answered then
    perform public.record_unanswered_for_message(p_message_id);
  end if;
end;
$$;

create or replace function public.log_visitor_question(
  p_question text,
  p_answered boolean default true
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_text text := btrim(coalesce(p_question, ''));
begin
  if v_text = '' or length(v_text) > 2000 then
    raise exception 'invalid_input: question must be 1 to 2000 characters'
      using errcode = '22023';
  end if;

  insert into public.interaction_logs (message_id, question_text, answered)
  values (null, v_text, coalesce(p_answered, true));

  if not coalesce(p_answered, true) then
    insert into public.unanswered_inquiries (message_id, inquiry_text)
    values (null, v_text);
  end if;
end;
$$;

-- ---------- server-side: build context logs ----------
-- Takes one quiet conversation that has questions without a context log.
-- Returns null when there is none. A failed run is retried after 10 minutes.
create function public.claim_quiet_conversation(
  p_idle interval default interval '10 minutes'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_conv  uuid;
  v_first timestamptz;
begin
  update public.conversations c
  set logs_claimed_at = now()
  where c.conversation_id = (
    select q.conversation_id
    from public.conversations q
    where q.last_activity_at <= now() - p_idle
      and (q.logs_claimed_at is null
           or q.logs_claimed_at <= now() - interval '10 minutes')
      and exists (
        select 1
        from public.interaction_logs l
        join public.messages m on m.message_id = l.message_id
        where m.conversation_id = q.conversation_id and l.session_id is null
      )
    order by q.logs_claimed_at nulls first, q.last_activity_at
    limit 1
    for update skip locked
  )
  returning c.conversation_id into v_conv;
  if v_conv is null then
    return null;
  end if;

  select min(l.recorded_at) into v_first
  from public.interaction_logs l
  join public.messages m on m.message_id = l.message_id
  where m.conversation_id = v_conv and l.session_id is null;

  return jsonb_build_object(
    'conversation_id', v_conv,
    -- The newest context log of the past day, in case the Student went on.
    'previous', (
      select jsonb_build_object(
        'session_id', s.session_id, 'title', s.title,
        'summary', s.summary, 'keywords', s.extracted_keywords)
      from public.chat_sessions s
      where s.conversation_id = v_conv
        and s.title is not null
        and s.last_activity_at > v_first - interval '1 day'
      order by s.last_activity_at desc
      limit 1
    ),
    'logs', (
      select jsonb_agg(jsonb_build_object(
        'log_id', t.log_id, 'question', t.question_text,
        'answer', t.answer_text) order by t.recorded_at, t.log_id)
      from (
        select l.log_id, l.question_text, l.answer_text, l.recorded_at
        from public.interaction_logs l
        join public.messages m on m.message_id = l.message_id
        where m.conversation_id = v_conv
          and l.session_id is null
          and l.recorded_at < v_first + interval '1 day'
        order by l.recorded_at, l.log_id
        limit 40
      ) t
    )
  );
end;
$$;

-- p_contexts: [{title, summary, keywords, log_ids, continues}]. "continues"
-- updates p_previous_id instead of adding a context log.
create function public.save_context_logs(
  p_conversation_id uuid,
  p_previous_id uuid,
  p_contexts jsonb
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item    jsonb;
  v_ids     uuid[];
  v_start   timestamptz;
  v_end     timestamptz;
  v_session uuid;
  v_saved   integer := 0;
begin
  for v_item in select * from jsonb_array_elements(p_contexts) loop
    select array_agg(l.log_id), min(l.recorded_at), max(l.recorded_at)
    into v_ids, v_start, v_end
    from public.interaction_logs l
    join public.messages m on m.message_id = l.message_id
    where m.conversation_id = p_conversation_id
      and l.session_id is null
      and (v_item -> 'log_ids') ? l.log_id::text;
    continue when v_ids is null;

    v_session := null;
    if coalesce((v_item ->> 'continues')::boolean, false) then
      update public.chat_sessions s
      set title = v_item ->> 'title',
          summary = v_item ->> 'summary',
          extracted_keywords = v_item -> 'keywords',
          started_at = least(s.started_at, v_start),
          last_activity_at = greatest(s.last_activity_at, v_end),
          ended_at = greatest(s.last_activity_at, v_end)
      where s.session_id = p_previous_id
        and s.conversation_id = p_conversation_id
      returning s.session_id into v_session;
    end if;
    if v_session is null then
      insert into public.chat_sessions
        (conversation_id, started_at, last_activity_at, ended_at,
         title, summary, extracted_keywords)
      values
        (p_conversation_id, v_start, v_end, v_end,
         v_item ->> 'title', v_item ->> 'summary', v_item -> 'keywords')
      returning session_id into v_session;
    end if;

    update public.interaction_logs
    set session_id = v_session
    where log_id = any (v_ids);
    v_saved := v_saved + 1;
  end loop;

  update public.conversations
  set logs_claimed_at = null
  where conversation_id = p_conversation_id;
  return v_saved;
end;
$$;

-- ---------- Admin: search the logs ----------
-- One row per context log. Visitor questions, and Student questions that have
-- no context log yet, are rows of their own. Newest first; for the next page
-- pass ended_at and id of the last row.
-- ponytail: groups every log on each call. Fine for one campus; filter by date
-- first if it gets slow.
create function public.admin_search_logs(
  p_search text default null,
  p_source text default null,
  p_unanswered boolean default false,
  p_from timestamptz default null,
  p_to timestamptz default null,
  p_limit integer default 30,
  p_before timestamptz default null,
  p_before_id uuid default null
)
returns table (
  id uuid, title text, summary text, keywords jsonb,
  started_at timestamptz, ended_at timestamptz, source text,
  student_id text, student_email text,
  question_count bigint, unanswered_count bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_term text := lower(btrim(coalesce(p_search, '')));
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return query
  with g as (
    select coalesce(l.session_id, l.log_id) as gid,
           l.session_id as sid,
           (array_agg(l.question_text order by l.recorded_at, l.log_id))[1] as first_question,
           min(l.recorded_at) as first_at,
           max(l.recorded_at) as last_at,
           case when bool_and(l.message_id is null) then 'visitor' else 'student' end as src,
           max(p.student_id)::text as school_id,
           max(p.email)::text as mail,
           count(*) as questions,
           count(*) filter (where l.answered is false) as unanswered,
           bool_or(position(v_term in lower(l.question_text)) > 0) as text_hit
    from public.interaction_logs l
    left join public.messages m on m.message_id = l.message_id
    left join public.conversations c on c.conversation_id = m.conversation_id
    left join public.profiles p on p.profile_id = c.student_profile_id
    group by coalesce(l.session_id, l.log_id), l.session_id
  )
  select g.gid, coalesce(s.title, g.first_question)::text, s.summary::text,
         coalesce(s.extracted_keywords, '[]'::jsonb),
         g.first_at, g.last_at, g.src, g.school_id, g.mail,
         g.questions, g.unanswered
  from g
  left join public.chat_sessions s on s.session_id = g.sid
  where (v_term = ''
         or g.text_hit
         or position(v_term in lower(coalesce(s.title, ''))) > 0
         or position(v_term in lower(coalesce(s.summary, ''))) > 0
         or position(v_term in lower(coalesce(s.extracted_keywords::text, ''))) > 0
         or position(v_term in lower(coalesce(g.school_id, ''))) > 0
         or position(v_term in lower(coalesce(g.mail, ''))) > 0)
    and (p_source is null or g.src = p_source)
    and (not coalesce(p_unanswered, false) or g.unanswered > 0)
    and (p_from is null or g.last_at >= p_from)
    and (p_to is null or g.first_at < p_to)
    and (p_before is null or (g.last_at, g.gid) < (p_before, p_before_id))
  order by g.last_at desc, g.gid desc
  limit least(greatest(coalesce(p_limit, 30), 1), 100);
end;
$$;

-- The questions and answers of one row from admin_search_logs, oldest first.
create function public.admin_get_log_items(p_id uuid)
returns table (
  question_text text, answer_text text, answered boolean, recorded_at timestamptz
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
  select l.question_text, l.answer_text, l.answered, l.recorded_at
  from public.interaction_logs l
  where l.session_id = p_id or (l.session_id is null and l.log_id = p_id)
  order by l.recorded_at, l.log_id
  limit 500;
end;
$$;

-- ---------- function privileges ----------
revoke all on function
  public.log_student_question(uuid, boolean, text),
  public.claim_quiet_conversation(interval),
  public.save_context_logs(uuid, uuid, jsonb),
  public.admin_search_logs(text, text, boolean, timestamptz, timestamptz, integer, timestamptz, uuid),
  public.admin_get_log_items(uuid)
from public, anon, authenticated;

grant execute on function
  public.log_student_question(uuid, boolean, text),
  public.claim_quiet_conversation(interval),
  public.save_context_logs(uuid, uuid, jsonb)
to service_role;

grant execute on function
  public.admin_search_logs(text, text, boolean, timestamptz, timestamptz, integer, timestamptz, uuid),
  public.admin_get_log_items(uuid)
to authenticated, service_role;
