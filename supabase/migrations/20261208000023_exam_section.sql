-- Migration 23: an optional, private section for matching exam schedules.
-- Only the Student and server can read student_details (migration 19 RLS).

alter table public.student_details
  add column exam_section varchar(80)
  check (length(btrim(exam_section)) > 0);

comment on column public.student_details.exam_section is
  'Optional Student section. Used only by the server to select an official exam schedule.';

-- The third argument has a default so installed older clients that still pass
-- nickname and about-me continue to work while they are being updated.
drop function public.save_my_details(text, text);
create function public.save_my_details(
  p_nickname text,
  p_about_me text,
  p_exam_section text default null
)
returns public.student_details
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid      uuid := public.current_student_profile_id();
  v_nickname text := nullif(btrim(regexp_replace(p_nickname, '\s+', ' ', 'g')), '');
  v_about    text := nullif(btrim(p_about_me), '');
  v_section  text := nullif(btrim(regexp_replace(p_exam_section, '\s+', ' ', 'g')), '');
  v_details  public.student_details;
begin
  if v_pid is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if length(v_nickname) > 40 or length(v_about) > 300
     or length(v_section) > 80 then
    raise exception 'invalid_input: nickname is up to 40 characters, about me up to 300 characters, section up to 80 characters'
      using errcode = '22023';
  end if;

  insert into public.student_details as d
    (profile_id, nickname, about_me, exam_section)
  values (v_pid, v_nickname, v_about, v_section)
  on conflict (profile_id) do update
    set nickname = excluded.nickname,
        about_me = excluded.about_me,
        exam_section = excluded.exam_section,
        updated_at = now()
  returning d.* into v_details;
  return v_details;
end;
$$;

revoke all on function public.save_my_details(text, text, text)
  from public, anon, authenticated;
grant execute on function public.save_my_details(text, text, text)
  to authenticated, service_role;
