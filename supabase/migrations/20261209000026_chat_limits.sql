-- Migration 26: keep the chat fast and hard to flood

-- chat-reply looks these up by message for every Student question.
create index interaction_logs_message_idx on public.interaction_logs (message_id)
  where message_id is not null;
create index unanswered_inquiries_message_idx on public.unanswered_inquiries (message_id)
  where message_id is not null;

-- Only chat-reply logs Visitor questions, and it has a limit per minute. Calling
-- this directly with the public key could fill the database.
revoke execute on function public.log_visitor_question(text, boolean)
  from public, anon, authenticated;

-- The same as in migration 21, plus a limit of 20 messages a minute. chat-reply
-- already slows down after 6; this stops a script from filling the table.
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

  -- The lock makes parallel calls of one Student wait, so each one is counted.
  perform 1 from public.conversations c
  where c.conversation_id = v_conv.conversation_id for update;
  if (select count(*) from public.messages m
      where m.conversation_id = v_conv.conversation_id
        and m.sender_type = 'student'
        and m.sent_at > now() - interval '1 minute') >= 20 then
    -- PostgREST answers with HTTP 429.
    raise exception 'rate_limited' using errcode = 'PT429';
  end if;

  insert into public.messages (conversation_id, sender_type, content)
  values (v_conv.conversation_id, 'student', v_text)
  returning * into v_msg;

  update public.conversations
  set last_activity_at = v_msg.sent_at
  where conversation_id = v_conv.conversation_id;

  return v_msg;
end;
$$;
