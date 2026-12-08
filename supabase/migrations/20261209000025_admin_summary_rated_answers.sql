
-- C3.3: Include only safely linked, logged rated answers.

drop function if exists public.admin_get_summary(date, date);

create function public.admin_get_summary(
  p_start_date date,
  p_end_date date
)
returns table (
  total_questions bigint,
  unanswered_questions bigint,
  popular_topics jsonb,
  positive_ratings bigint,
  negative_ratings bigint,
  rated_answers jsonb
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_start timestamptz;
  v_end timestamptz;
begin
  if not public.is_admin() then
    raise exception 'forbidden'
      using errcode = '42501';
  end if;

  if p_start_date is null or p_end_date is null
     or p_start_date > p_end_date then
    raise exception 'invalid_date_range'
      using errcode = '22023';
  end if;

  v_start := p_start_date::timestamp
    AT TIME ZONE 'Asia/Manila';

  v_end := (p_end_date + 1)::timestamp
    AT TIME ZONE 'Asia/Manila';

  return query
  with question_stats as (
    select
      count(*)::bigint as total_count,
      count(*) filter (
        where l.answered = false
      )::bigint as unanswered_count
    from public.interaction_logs l
    where l.recorded_at >= v_start
      and l.recorded_at < v_end
  ),
  topic_counts as (
    select
      lower(btrim(topic.value)) as topic,
      count(*)::bigint as topic_count
    from public.chat_sessions cs
    cross join lateral
      jsonb_array_elements_text(
        coalesce(cs.extracted_keywords, '[]'::jsonb)
      ) as topic(value)
    where cs.started_at >= v_start
      and cs.started_at < v_end
      and btrim(topic.value) <> ''
    group by lower(btrim(topic.value))
  ),
  topic_summary as (
    select coalesce(
      jsonb_agg(
        jsonb_build_object(
          'topic', ranked.topic,
          'count', ranked.topic_count
        )
        order by ranked.topic_count desc, ranked.topic
      ),
      '[]'::jsonb
    ) as topics
    from (
      select topic, topic_count
      from topic_counts
      order by topic_count desc, topic
      limit 10
    ) ranked
  ),
  rating_stats as (
    select
      count(*) filter (where rf.rating = 'up')::bigint
        as positive_count,
      count(*) filter (where rf.rating = 'down')::bigint
        as negative_count
    from public.response_feedback rf
    where rf.submitted_at >= v_start
      and rf.submitted_at < v_end
  ),
  rated_answer_summary as (
    select coalesce(
      jsonb_agg(
        jsonb_build_object(
          'question', l.question_text,
          'answer', l.answer_text,
          'rating', rf.rating,
          'rated_at', rf.submitted_at
        )
        order by rf.submitted_at desc
      ),
      '[]'::jsonb
    ) as answers
    from public.interaction_logs l
    join public.response_feedback rf
      on rf.response_message_id = l.response_message_id
    where l.recorded_at >= v_start
      and l.recorded_at < v_end
      and l.answer_text is not null
      and btrim(l.answer_text) <> ''
  )
  select
    qs.total_count,
    qs.unanswered_count,
    ts.topics,
    rs.positive_count,
    rs.negative_count,
    ras.answers
  from question_stats qs
  cross join topic_summary ts
  cross join rating_stats rs
  cross join rated_answer_summary ras;
end;
$$;

revoke all on function public.admin_get_summary(date, date)
from public, anon, authenticated;

grant execute on function public.admin_get_summary(date, date)
to authenticated, service_role;
