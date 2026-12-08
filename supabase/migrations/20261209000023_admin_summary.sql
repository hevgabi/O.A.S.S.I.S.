
-- C3: Admin Summary
-- Returns campus question totals, unanswered questions,
-- popular topics, and current rating counts.
-- Date ranges use Philippine time (Asia/Manila).

create or replace function public.admin_get_summary(
  p_start_date date,
  p_end_date date
)
returns table (
  total_questions bigint,
  unanswered_questions bigint,
  popular_topics jsonb,
  positive_ratings bigint,
  negative_ratings bigint
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_start timestamptz;
  v_end timestamptz;
begin
  -- Admin-only access.
  if not public.is_admin() then
    raise exception 'forbidden'
      using errcode = '42501';
  end if;

  -- Validate date inputs.
  if p_start_date is null or p_end_date is null then
    raise exception 'start_date_and_end_date_required'
      using errcode = '22023';
  end if;

  if p_start_date > p_end_date then
    raise exception 'invalid_date_range'
      using errcode = '22023';
  end if;

  -- Inclusive Philippine-time date range.
  -- The upper boundary is exclusive.
  v_start :=
    p_start_date::timestamp AT TIME ZONE 'Asia/Manila';

  v_end :=
    (p_end_date + 1)::timestamp AT TIME ZONE 'Asia/Manila';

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
    select
      coalesce(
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
      count(*) filter (
        where rf.rating = 'up'
      )::bigint as positive_count,
      count(*) filter (
        where rf.rating = 'down'
      )::bigint as negative_count
    from public.response_feedback rf
    where rf.submitted_at >= v_start
      and rf.submitted_at < v_end
  )

  select
    qs.total_count,
    qs.unanswered_count,
    ts.topics,
    rs.positive_count,
    rs.negative_count
  from question_stats qs
  cross join topic_summary ts
  cross join rating_stats rs;
end;
$$;

-- Only authenticated users can invoke the function.
-- The function itself verifies that the caller is an Admin.
revoke all on function public.admin_get_summary(date, date)
from public, anon, authenticated;

grant execute on function public.admin_get_summary(date, date)
to authenticated, service_role;

comment on function public.admin_get_summary(date, date) is
  'Admin-only campus summary using inclusive Philippine-time date ranges.';
