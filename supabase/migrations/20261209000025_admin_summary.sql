-- Migration 25: the Admin summary
-- Counts come from the logs, so personal messages are never included.
-- p_days includes today and starts at 00:00 Philippine time; null means all time.

create function public.admin_get_summary(p_days integer default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_from timestamptz := '-infinity';
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_days not between 1 and 366 then
    raise exception 'invalid_input: days must be 1 to 366' using errcode = '22023';
  end if;
  if p_days is not null then
    v_from := (date_trunc('day', now() at time zone 'Asia/Manila')
               - make_interval(days => p_days - 1)) at time zone 'Asia/Manila';
  end if;

  return (
    with rated as (
      -- The question is the message right before the reply, the same rule
      -- archive_my_message uses. Only logged questions, never a deleted reply.
      select f.rating, f.submitted_at, f.feedback_id, l.question_text, l.answer_text
      from public.response_feedback f
      join public.messages r on r.message_id = f.response_message_id
      join lateral (
        select q.message_id
        from public.messages q
        where q.conversation_id = r.conversation_id
          and (q.sent_at, q.message_id) < (r.sent_at, r.message_id)
        order by q.sent_at desc, q.message_id desc
        limit 1
      ) q on true
      join public.interaction_logs l on l.message_id = q.message_id
      where f.submitted_at >= v_from and r.archived_at is null
    ),
    -- The category of the first entry each reply cites, for Students and Visitors.
    topics as (
      select e.category, count(*) as replies
      from public.reply_traces t
      join public.knowledge_entries e on e.entry_id = t.source_ids[1]
      where t.created_at >= v_from
      group by e.category
      order by count(*) desc, e.category
      limit 5
    ),
    review as (
      select * from rated
      where rating = 'down'
      order by submitted_at desc, feedback_id
      limit 20
    )
    select jsonb_build_object(
      'total_questions', (
        select count(*) from public.interaction_logs l where l.recorded_at >= v_from),
      'unanswered_questions', (
        select count(*) from public.interaction_logs l
        where l.recorded_at >= v_from and l.answered is false),
      'helpful_count', (select count(*) from rated where rating = 'up'),
      'not_helpful_count', (select count(*) from rated where rating = 'down'),
      'top_topics', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'category', category, 'count', replies) order by replies desc, category), '[]')
        from topics),
      'not_helpful_answers', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'question_text', question_text, 'answer_text', answer_text)
          order by submitted_at desc, feedback_id), '[]')
        from review)
    )
  );
end;
$$;

revoke all on function public.admin_get_summary(integer) from public, anon, authenticated;
grant execute on function public.admin_get_summary(integer) to authenticated, service_role;
