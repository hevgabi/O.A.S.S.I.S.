-- Migration 20: student IDs and importing a student list
-- The app reads the file and sends only student IDs and emails.

alter table public.profiles
  add column student_id varchar(20) unique
    check (student_id ~ '^[A-Z0-9][A-Z0-9-]{2,19}$'),
  add constraint profiles_student_id_only_for_students
    check (student_id is null or role = 'student');

-- Says what importing each row would do, and changes nothing.
--   p_rows: [{"student_id": "...", "email": "..."}]
--   status: new | no_code  gets a code
--           has_code       has a code that still works; importing replaces it
--           update         only the student ID is saved
--           active | duplicate  nothing to do
--           error          see note
-- Returns jsonb because the API cuts row results at 1000.
create function public.admin_check_students(p_rows jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array'
     or jsonb_array_length(p_rows) not between 1 and 10000 then
    raise exception 'invalid_input: send 1 to 10000 students' using errcode = '22023';
  end if;

  return (
    with input as (
      select t.n,
             lower(btrim(coalesce(t.e ->> 'email', ''))) as email,
             upper(regexp_replace(coalesce(t.e ->> 'student_id', ''), '\s', '', 'g')) as sid
      from jsonb_array_elements(p_rows) with ordinality t (e, n)
    ),
    compared as (
      select i.*,
             row_number() over (partition by i.email, i.sid order by i.n) as copy,
             min(nullif(i.sid, '')) over (partition by i.email)
               <> max(nullif(i.sid, '')) over (partition by i.email) as email_conflict,
             min(nullif(i.email, '')) over (partition by i.sid)
               <> max(nullif(i.email, '')) over (partition by i.sid) as id_conflict
      from input i
    ),
    checked as (
      select c.n, c.email, c.sid, p.student_id as old_id,
             case
               when c.email = '' then 'Email is missing'
               when c.email !~ '^[a-z0-9][a-z0-9._%+-]*@[a-z0-9-]+(\.[a-z0-9-]+)+$'
                 then 'Email is not valid'
               when c.sid = '' then 'Student ID is missing'
               when c.sid !~ '^[A-Z0-9][A-Z0-9-]{2,19}$' then 'Student ID is not valid'
               when c.email_conflict then 'This email is listed with different student IDs'
               when c.id_conflict then 'This student ID is listed with different emails'
               when p.role = 'admin' then 'This email belongs to an admin'
               when p.account_status = 'disabled' then 'This account is disabled'
               when o.email is not null then 'This student ID is already used by ' || o.email
             end as problem,
             case
               when c.copy > 1 then 'duplicate'
               when p.profile_id is null then 'new'
               when p.account_status = 'active' and p.student_id = c.sid then 'active'
               when p.account_status = 'active' then 'update'
               when a.profile_id is null then 'no_code'
               when p.student_id = c.sid then 'has_code'
               else 'update'
             end as status
      from compared c
      left join public.profiles p on p.email = c.email
      left join public.profiles o on o.student_id = c.sid and o.email <> c.email
      left join public.activation_codes a
        on a.profile_id = p.profile_id and a.expires_at > now()
    )
    select jsonb_agg(jsonb_build_object(
             'email', k.email,
             'student_id', k.sid,
             'status', case when k.problem is null then k.status else 'error' end,
             'note', coalesce(k.problem,
                              case when k.old_id <> k.sid
                                then 'Student ID changes from ' || k.old_id end)
           ) order by k.n)
    from checked k
  );
end;
$$;

-- Adds the accounts, saves the student IDs and issues the codes. Returns the rows
-- of admin_check_students plus code and expires_at. Codes are in plain text only
-- in this reply. 50 rows per call keeps the hashing within the API time limit.
create function public.admin_import_students(p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row    jsonb;
  v_status text;
  v_issued record;
  v_result jsonb := '[]';
begin
  if jsonb_typeof(p_rows) = 'array' and jsonb_array_length(p_rows) > 50 then
    raise exception 'invalid_input: send up to 50 students at a time' using errcode = '22023';
  end if;

  for v_row in select * from jsonb_array_elements(public.admin_check_students(p_rows)) loop
    v_status := v_row ->> 'status';
    if v_status = 'new' then
      insert into public.profiles (email, role, account_status, student_id)
      values (v_row ->> 'email', 'student', 'provisioned', v_row ->> 'student_id');
    elsif v_status in ('no_code', 'update') then
      update public.profiles p set student_id = v_row ->> 'student_id'
      where p.email = v_row ->> 'email';
    end if;

    if v_status in ('new', 'no_code', 'has_code') then
      select * into v_issued from public.admin_issue_activation_code(v_row ->> 'email');
      v_row := v_row || jsonb_build_object(
        'code', v_issued.code, 'expires_at', v_issued.expires_at);
    end if;
    v_result := v_result || jsonb_build_array(v_row);
  end loop;
  return v_result;
end;
$$;

-- The list is now searched, because it can hold the whole school.
drop function public.admin_list_students();
create function public.admin_list_students(
  p_search text default null,
  p_limit integer default 100
)
returns table (
  profile_id uuid, email text, account_status varchar, activated_at timestamptz,
  created_at timestamptz, code_expires_at timestamptz, student_id varchar
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_search text := lower(btrim(coalesce(p_search, '')));
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return query
  select p.profile_id, p.email, p.account_status, p.activated_at, p.created_at,
         a.expires_at, p.student_id
  from public.profiles p
  left join public.activation_codes a on a.profile_id = p.profile_id
  where p.role = 'student'
    and (strpos(p.email, v_search) > 0 or strpos(lower(p.student_id), v_search) > 0)
  order by p.account_status = 'provisioned' desc, p.email
  limit least(greatest(coalesce(p_limit, 100), 1), 200);
end;
$$;

revoke all on function
  public.admin_check_students(jsonb),
  public.admin_import_students(jsonb),
  public.admin_list_students(text, integer)
from public, anon, authenticated;

grant execute on function
  public.admin_check_students(jsonb),
  public.admin_import_students(jsonb),
  public.admin_list_students(text, integer)
to authenticated, service_role;
