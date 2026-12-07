-- Migration 18: private messages
-- A Student can now talk to OASSIS about how they feel. Such a message must not
-- reach the Admin, so a message is no longer logged when it is sent. chat-reply
-- logs it with log_student_question only after it knows the message is an
-- ordinary question. If the reply fails, nothing is logged.

-- Same as migration 10, without the interaction_logs insert.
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
  perform public.close_idle_chat_sessions(interval '1 hour', v_conv.conversation_id);

  insert into public.messages (conversation_id, sender_type, content)
  values (v_conv.conversation_id, 'student', v_text)
  returning * into v_msg;

  update public.conversations
  set last_activity_at = v_msg.sent_at
  where conversation_id = v_conv.conversation_id;

  insert into public.chat_sessions (conversation_id, started_at, last_activity_at)
  values (v_conv.conversation_id, v_msg.sent_at, v_msg.sent_at)
  on conflict (conversation_id) where ended_at is null
  do update set last_activity_at = excluded.last_activity_at;

  return v_msg;
end;
$$;

-- Logs an ordinary Student question, and the unanswered inquiry if OASSIS could
-- not answer it. Safe to call twice.
create function public.log_student_question(p_message_id uuid, p_answered boolean)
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

  insert into public.interaction_logs (message_id, question_text)
  select p_message_id, v_text
  where not exists (
    select 1 from public.interaction_logs l where l.message_id = p_message_id
  );

  if not p_answered then
    perform public.record_unanswered_for_message(p_message_id);
  end if;
end;
$$;

revoke all on function public.log_student_question(uuid, boolean)
  from public, anon, authenticated;
grant execute on function public.log_student_question(uuid, boolean) to service_role;

-- Admins read the session keywords, so they come only from logged messages.
create or replace function public.extract_session_keywords(p_conversation_id uuid, p_since timestamptz)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(k.word order by k.cnt desc, k.word), '[]'::jsonb)
  from (
    select t.word, count(*) as cnt
    from (
      select regexp_split_to_table(lower(m.content), '[^a-z0-9]+') as word
      from public.messages m
      where m.conversation_id = p_conversation_id
        and m.sender_type = 'student'
        and m.sent_at >= p_since
        and exists (
          select 1 from public.interaction_logs l where l.message_id = m.message_id
        )
    ) t
    where length(t.word) >= 4
      and t.word <> all (array[
        'what','when','where','which','with','that','this','have','from','your',
        'about','does','will','there','their','they','them','than','then','into',
        'would','could','should','please','know','need','want','tell','here',
        'much','many','some','been','were','also','just','only','more','like'])
    group by t.word
    order by count(*) desc, t.word
    limit 10
  ) k
$$;
