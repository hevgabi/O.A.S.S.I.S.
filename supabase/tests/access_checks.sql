-- =====================================================================
-- OASSIS access and constraint checks
--
-- Run AFTER the migrations and seed.sql, as the postgres role
-- (Supabase SQL Editor, or: psql -f supabase/tests/access_checks.sql).
-- Every check runs inside its own sub-transaction that is rolled back, so the
-- database is left exactly as it was. The final result table lists PASS/FAIL
-- per check plus a SUMMARY row.
--
-- Each check runs as a role: 'anon' (Visitor), 'authenticated' with an email
-- (Student/Admin), 'service_role' (server), or 'postgres' (constraint tests).
--   expect 'ok'    -> the SQL must succeed
--   expect 'rows'  -> must succeed and touch/return exactly expect_rows rows
--   expect 'error' -> must fail (optionally with a message fragment)
-- =====================================================================

create temp table checks (
  seq         int generated always as identity,
  name        text not null,
  run_as      text not null,
  email       text,
  setup       text,
  sql         text not null,
  expect      text not null check (expect in ('ok', 'rows', 'error')),
  expect_rows bigint,
  expect_msg  text
);

create function pg_temp.chk(
  p_name text, p_run_as text, p_email text, p_sql text, p_expect text,
  p_rows bigint default null, p_msg text default null, p_setup text default null
) returns void language sql as $$
  insert into pg_temp.checks (name, run_as, email, setup, sql, expect, expect_rows, expect_msg)
  values (p_name, p_run_as, p_email, p_setup, p_sql, p_expect, p_rows, p_msg);
$$;

-- Handy ids from seed.sql
--   admin a1, active student b1, provisioned student b2, conversation c1
--   messages d1 (student) d2 (oassis, rated) d3 (student, unanswered) d4 (oassis)
--   entries f1 published, f2 pending_approval, f3 draft

-- ===================== 1. SCHEMA CONSTRAINTS (as postgres) =====================
select pg_temp.chk('profiles: email must be unique', 'postgres', null,
  $s$insert into public.profiles (email, role, account_status) values ('admin@mail.com','student','active')$s$,
  'error', null, 'duplicate key');
select pg_temp.chk('profiles: role limited to student/admin', 'postgres', null,
  $s$insert into public.profiles (email, role) values ('v@mail.com','visitor')$s$,
  'error', null, 'check constraint');
select pg_temp.chk('profiles: account_status limited to provisioned/active/disabled', 'postgres', null,
  $s$insert into public.profiles (email, role, account_status) values ('x@mail.com','student','banned')$s$,
  'error', null, 'check constraint');
select pg_temp.chk('profiles: no password column', 'postgres', null,
  $s$select 1 from information_schema.columns where table_schema='public' and table_name='profiles' and column_name ilike '%pass%'$s$,
  'rows', 0);
select pg_temp.chk('conversations: one conversation per Student', 'postgres', null,
  $s$insert into public.conversations (student_profile_id) values ('00000000-0000-4000-8000-0000000000b1')$s$,
  'error', null, 'duplicate key');
select pg_temp.chk('conversations: owner must be a Student, not an Admin', 'postgres', null,
  $s$insert into public.conversations (student_profile_id) values ('00000000-0000-4000-8000-0000000000a1')$s$,
  'error', null, 'must be a Student');
select pg_temp.chk('messages: sender_type limited to student/oassis', 'postgres', null,
  $s$insert into public.messages (conversation_id, sender_type, content) values ('00000000-0000-4000-8000-0000000000c1','visitor','hi')$s$,
  'error', null, 'check constraint');
select pg_temp.chk('messages: content must be non-empty', 'postgres', null,
  $s$insert into public.messages (conversation_id, sender_type, content) values ('00000000-0000-4000-8000-0000000000c1','student','   ')$s$,
  'error', null, 'check constraint');
select pg_temp.chk('messages: OASSIS responses cannot be edited', 'postgres', null,
  $s$update public.messages set edited_at = now() where message_id = '00000000-0000-4000-8000-0000000000d2'$s$,
  'error', null, 'check constraint');
select pg_temp.chk('feedback: at most one record per response', 'postgres', null,
  $s$insert into public.response_feedback (response_message_id, rating) values ('00000000-0000-4000-8000-0000000000d2','down')$s$,
  'error', null, 'duplicate key');
select pg_temp.chk('feedback: must target an OASSIS response, not a Student message', 'postgres', null,
  $s$insert into public.response_feedback (response_message_id, rating) values ('00000000-0000-4000-8000-0000000000d1','up')$s$,
  'error', null, 'OASSIS response');
select pg_temp.chk('feedback: rating limited to up/down', 'postgres', null,
  $s$insert into public.response_feedback (response_message_id, rating) values ('00000000-0000-4000-8000-0000000000d4','meh')$s$,
  'error', null, 'check constraint');
select pg_temp.chk('knowledge: creator must be an Admin profile', 'postgres', null,
  $s$insert into public.knowledge_entries (created_by_profile_id, title, content) values ('00000000-0000-4000-8000-0000000000b1','T','C')$s$,
  'error', null, 'must be an Admin');
select pg_temp.chk('knowledge: publication_status limited to draft/pending_approval/published', 'postgres', null,
  $s$insert into public.knowledge_entries (created_by_profile_id, title, content, publication_status) values ('00000000-0000-4000-8000-0000000000a1','T','C','archived')$s$,
  'error', null, 'check constraint');
select pg_temp.chk('unanswered_inquiries: NULL message_id allowed (Visitor)', 'postgres', null,
  $s$insert into public.unanswered_inquiries (message_id, inquiry_text) values (null, 'Visitor question')$s$,
  'ok');
select pg_temp.chk('interaction_logs: NULL message_id allowed (Visitor)', 'postgres', null,
  $s$insert into public.interaction_logs (message_id, question_text) values (null, 'Visitor question')$s$,
  'ok');
select pg_temp.chk('unanswered_inquiries: non-NULL message_id must exist', 'postgres', null,
  $s$insert into public.unanswered_inquiries (message_id, inquiry_text) values (gen_random_uuid(), 'x')$s$,
  'error', null, 'foreign key');
select pg_temp.chk('chat_sessions: extracted_keywords must be a JSON array', 'postgres', null,
  $s$insert into public.chat_sessions (conversation_id, extracted_keywords) values ('00000000-0000-4000-8000-0000000000c1','{"a":1}'::jsonb)$s$,
  'error', null, 'check constraint');
select pg_temp.chk('chat_sessions: only one open session per conversation', 'postgres', null,
  $s$insert into public.chat_sessions (conversation_id) values ('00000000-0000-4000-8000-0000000000c1')$s$,
  'error', null, 'duplicate key',
  $s$insert into public.chat_sessions (conversation_id) values ('00000000-0000-4000-8000-0000000000c1')$s$);

select pg_temp.chk('knowledge: category limited to the fixed list', 'postgres', null,
  $s$insert into public.knowledge_entries (created_by_profile_id, title, content, category) values ('00000000-0000-4000-8000-0000000000a1','T','C','sports')$s$,
  'error', null, 'check constraint');

-- ===================== 2. ACTIVE STUDENT (student@mail.com) =====================
select pg_temp.chk('student: sees only own conversation', 'authenticated', 'student@mail.com',
  $s$select * from public.conversations$s$, 'rows', 1);
select pg_temp.chk('student: sees own messages', 'authenticated', 'student@mail.com',
  $s$select * from public.messages$s$, 'rows', 4);
select pg_temp.chk('student: sees own feedback', 'authenticated', 'student@mail.com',
  $s$select * from public.response_feedback$s$, 'rows', 1);
select pg_temp.chk('student: sees only own profile', 'authenticated', 'student@mail.com',
  $s$select * from public.profiles$s$, 'rows', 1);
select pg_temp.chk('student: cannot read knowledge_entries table', 'authenticated', 'student@mail.com',
  $s$select * from public.knowledge_entries$s$, 'rows', 0);
select pg_temp.chk('student: cannot read interaction_logs', 'authenticated', 'student@mail.com',
  $s$select * from public.interaction_logs$s$, 'rows', 0);
select pg_temp.chk('student: cannot read unanswered_inquiries', 'authenticated', 'student@mail.com',
  $s$select * from public.unanswered_inquiries$s$, 'rows', 0);
select pg_temp.chk('student: cannot read chat_sessions', 'authenticated', 'student@mail.com',
  $s$select * from public.chat_sessions$s$, 'rows', 0);
select pg_temp.chk('student: cannot insert messages directly', 'authenticated', 'student@mail.com',
  $s$insert into public.messages (conversation_id, sender_type, content) values ('00000000-0000-4000-8000-0000000000c1','student','direct')$s$,
  'error', null, 'permission denied');
select pg_temp.chk('student: cannot update messages directly', 'authenticated', 'student@mail.com',
  $s$update public.messages set content = 'hacked' where message_id = '00000000-0000-4000-8000-0000000000d1'$s$,
  'error', null, 'permission denied');
select pg_temp.chk('student: cannot escalate own role', 'authenticated', 'student@mail.com',
  $s$update public.profiles set role = 'admin' where profile_id = '00000000-0000-4000-8000-0000000000b1'$s$,
  'error', null, 'permission denied');
select pg_temp.chk('student: cannot create knowledge entries', 'authenticated', 'student@mail.com',
  $s$insert into public.knowledge_entries (title, content) values ('T','C')$s$,
  'error', null, 'permission denied|row-level security|Admin');
select pg_temp.chk('student: cannot edit/delete audit logs', 'authenticated', 'student@mail.com',
  $s$delete from public.interaction_logs$s$, 'error', null, 'permission denied');
select pg_temp.chk('student: history page 1 respects limit', 'authenticated', 'student@mail.com',
  $s$select * from public.get_my_messages(2)$s$, 'rows', 2);
select pg_temp.chk('student: history page 2 via cursor (older than m3)', 'authenticated', 'student@mail.com',
  $s$select * from public.get_my_messages(10, '2026-10-05 09:03:00+00'::timestamptz, '00000000-0000-4000-8000-0000000000d3'::uuid)$s$,
  'rows', 2);
select pg_temp.chk('student: send_student_message works', 'authenticated', 'student@mail.com',
  $s$select * from public.send_student_message('Where is the clinic?')$s$, 'rows', 1);
select pg_temp.chk('student: blank message rejected', 'authenticated', 'student@mail.com',
  $s$select * from public.send_student_message('   ')$s$, 'error', null, 'invalid_input');
select pg_temp.chk('student: over-long message rejected', 'authenticated', 'student@mail.com',
  $s$select * from public.send_student_message(repeat('a', 4001))$s$, 'error', null, 'invalid_input');
select pg_temp.chk('student: can edit own message', 'authenticated', 'student@mail.com',
  $s$select * from public.edit_my_message('00000000-0000-4000-8000-0000000000d1','Updated question')$s$, 'rows', 1);
select pg_temp.chk('student: edit stamps edited_at', 'postgres', null,
  $s$select 1 from public.messages where message_id='00000000-0000-4000-8000-0000000000d1' and edited_at is not null and content='Updated question'$s$,
  'rows', 1, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.edit_my_message('00000000-0000-4000-8000-0000000000d1','Updated question')).message_id$s$);
select pg_temp.chk('student: cannot edit an OASSIS response', 'authenticated', 'student@mail.com',
  $s$select * from public.edit_my_message('00000000-0000-4000-8000-0000000000d2','x')$s$, 'error', null, 'not_found');
select pg_temp.chk('student: can archive own message', 'authenticated', 'student@mail.com',
  $s$select * from public.archive_my_message('00000000-0000-4000-8000-0000000000d1')$s$, 'rows', 1);
select pg_temp.chk('student: archived message is hidden from the student', 'authenticated', 'student@mail.com',
  $s$select 1 from public.messages where message_id='00000000-0000-4000-8000-0000000000d1'$s$, 'rows', 0, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.archive_my_message('00000000-0000-4000-8000-0000000000d1')).message_id$s$);
select pg_temp.chk('soft archive: archived row still exists in the table', 'postgres', null,
  $s$select 1 from public.messages where message_id='00000000-0000-4000-8000-0000000000d1' and archived_at is not null$s$, 'rows', 1, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.archive_my_message('00000000-0000-4000-8000-0000000000d1')).message_id$s$);
select pg_temp.chk('student: archived message excluded from history', 'authenticated', 'student@mail.com',
  $s$select * from public.get_my_messages(50)$s$, 'rows', 2, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.archive_my_message('00000000-0000-4000-8000-0000000000d1')).message_id$s$);
select pg_temp.chk('student: cannot archive an OASSIS response', 'authenticated', 'student@mail.com',
  $s$select * from public.archive_my_message('00000000-0000-4000-8000-0000000000d2')$s$, 'error', null, 'not_found');
select pg_temp.chk('student: can rate an OASSIS response', 'authenticated', 'student@mail.com',
  $s$select * from public.submit_response_feedback('00000000-0000-4000-8000-0000000000d4','down')$s$, 'rows', 1);
select pg_temp.chk('student: cannot rate a Student message', 'authenticated', 'student@mail.com',
  $s$select * from public.submit_response_feedback('00000000-0000-4000-8000-0000000000d1','up')$s$, 'error', null, 'invalid_input');
select pg_temp.chk('student: invalid rating rejected', 'authenticated', 'student@mail.com',
  $s$select * from public.submit_response_feedback('00000000-0000-4000-8000-0000000000d4','meh')$s$, 'error', null, 'invalid_input');
select pg_temp.chk('student: re-rating updates the single feedback record', 'postgres', null,
  $s$select 1 from public.response_feedback where response_message_id='00000000-0000-4000-8000-0000000000d2' and rating='down' having count(*) = 1$s$,
  'rows', 1, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.submit_response_feedback('00000000-0000-4000-8000-0000000000d2','down')).feedback_id$s$);
select pg_temp.chk('student: cannot call Admin functions', 'authenticated', 'student@mail.com',
  $s$select * from public.admin_get_interaction_logs()$s$, 'error', null, 'forbidden');
select pg_temp.chk('student: cannot call server-only functions', 'authenticated', 'student@mail.com',
  $s$select * from public.record_oassis_response('00000000-0000-4000-8000-0000000000c1','fake answer')$s$, 'error', null, 'permission denied');
select pg_temp.chk('student: cannot take conversations for context logs', 'authenticated', 'student@mail.com',
  $s$select public.claim_quiet_conversation()$s$, 'error', null, 'permission denied');
select pg_temp.chk('student: get_published_knowledge returns published only', 'authenticated', 'student@mail.com',
  $s$select * from public.get_published_knowledge()$s$, 'rows', 1);
select pg_temp.chk('student: pending entry not retrievable by search', 'authenticated', 'student@mail.com',
  $s$select * from public.get_published_knowledge('library')$s$, 'rows', 0);
select pg_temp.chk('student: activating an already-active account is refused', 'authenticated', 'student@mail.com',
  $s$select * from public.activate_my_account()$s$, 'error', null, 'permission denied');

select pg_temp.chk('student: get_my_profile returns own active profile', 'authenticated', 'student@mail.com',
  $s$select * from public.get_my_profile() where role = 'student' and email = 'student@mail.com'$s$, 'rows', 1);
select pg_temp.chk('admin: get_my_profile returns own profile (single row)', 'authenticated', 'admin@mail.com',
  $s$select * from public.get_my_profile() where role = 'admin'$s$, 'rows', 1);
select pg_temp.chk('provisioned student: get_my_profile refused until activated', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.get_my_profile()$s$, 'error', null, 'forbidden');
select pg_temp.chk('visitor: get_my_profile refused', 'anon', null,
  $s$select * from public.get_my_profile()$s$, 'error', null, 'permission denied');

-- ===================== 3. DISABLED / PROVISIONED ACCOUNTS =====================
select pg_temp.chk('disabled student: loses history access', 'authenticated', 'student@mail.com',
  $s$select * from public.get_my_messages()$s$, 'error', null, 'forbidden',
  $s$update public.profiles set account_status='disabled' where email='student@mail.com'$s$);
select pg_temp.chk('disabled student: sees no conversations', 'authenticated', 'student@mail.com',
  $s$select * from public.conversations$s$, 'rows', 0, null,
  $s$update public.profiles set account_status='disabled' where email='student@mail.com'$s$);
select pg_temp.chk('provisioned student: cannot send messages', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.send_student_message('Hi')$s$, 'error', null, 'forbidden');
select pg_temp.chk('provisioned student: sees no data', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.profiles$s$, 'rows', 0);
select pg_temp.chk('provisioned student: cannot self-activate without a code', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.activate_my_account()$s$, 'error', null, 'permission denied');
select pg_temp.chk('activated student: can then send a message', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.send_student_message('Hello after activation')$s$, 'rows', 1, null,
  $s$select set_config('request.jwt.claims','{"email":"newstudent@mail.com","role":"authenticated"}',true), (public.activate_my_account()).profile_id$s$);
select pg_temp.chk('activated student gets their own single conversation', 'postgres', null,
  $s$select 1 from public.conversations where student_profile_id='00000000-0000-4000-8000-0000000000b2' having count(*) = 1$s$,
  'rows', 1, null,
  $s$select set_config('request.jwt.claims','{"email":"newstudent@mail.com","role":"authenticated"}',true), (public.activate_my_account()).profile_id, (public.send_student_message('a')).message_id, (public.send_student_message('b')).message_id$s$);

-- ===================== 4. ADMIN (admin@mail.com) =====================
select pg_temp.chk('admin: reads all knowledge entries', 'authenticated', 'admin@mail.com',
  $s$select * from public.knowledge_entries$s$, 'rows', 3);
select pg_temp.chk('admin: can create an entry (creator defaults to self)', 'authenticated', 'admin@mail.com',
  $s$insert into public.knowledge_entries (title, content) values ('New entry','Body') returning created_by_profile_id$s$, 'rows', 1);
select pg_temp.chk('admin: cannot forge another creator', 'authenticated', 'admin@mail.com',
  $s$insert into public.knowledge_entries (created_by_profile_id, title, content) values ('00000000-0000-4000-8000-0000000000b1','T','C')$s$, 'error');
select pg_temp.chk('admin: can publish a pending entry', 'authenticated', 'admin@mail.com',
  $s$update public.knowledge_entries set publication_status='published' where entry_id='00000000-0000-4000-8000-0000000000f2'$s$, 'rows', 1);
select pg_temp.chk('admin: publishing makes entry retrievable', 'anon', null,
  $s$select * from public.get_published_knowledge('library')$s$, 'rows', 1, null,
  $s$update public.knowledge_entries set publication_status='published' where entry_id='00000000-0000-4000-8000-0000000000f2'$s$);
select pg_temp.chk('admin: cannot change an entry creator', 'authenticated', 'admin@mail.com',
  $s$update public.knowledge_entries set created_by_profile_id='00000000-0000-4000-8000-0000000000b1' where entry_id='00000000-0000-4000-8000-0000000000f1'$s$,
  'error', null, 'permission denied');
select pg_temp.chk('admin: can delete an entry', 'authenticated', 'admin@mail.com',
  $s$delete from public.knowledge_entries where entry_id='00000000-0000-4000-8000-0000000000f3'$s$, 'rows', 1);
select pg_temp.chk('admin: reads interaction logs', 'authenticated', 'admin@mail.com',
  $s$select * from public.interaction_logs$s$, 'rows', 3);
select pg_temp.chk('admin: reads unanswered inquiries', 'authenticated', 'admin@mail.com',
  $s$select * from public.unanswered_inquiries$s$, 'rows', 2);
select pg_temp.chk('admin: reads chat sessions', 'authenticated', 'admin@mail.com',
  $s$select * from public.chat_sessions$s$, 'rows', 1);
select pg_temp.chk('admin: reads all profiles', 'authenticated', 'admin@mail.com',
  $s$select * from public.profiles$s$, 'rows', 3);
select pg_temp.chk('admin: cannot edit audit logs', 'authenticated', 'admin@mail.com',
  $s$update public.interaction_logs set question_text='x'$s$, 'error', null, 'permission denied');
select pg_temp.chk('admin: cannot delete audit logs', 'authenticated', 'admin@mail.com',
  $s$delete from public.interaction_logs$s$, 'error', null, 'permission denied');
select pg_temp.chk('admin: cannot read Student conversations', 'authenticated', 'admin@mail.com',
  $s$select * from public.conversations$s$, 'rows', 0);
select pg_temp.chk('admin: cannot read Student messages', 'authenticated', 'admin@mail.com',
  $s$select * from public.messages$s$, 'rows', 0);
select pg_temp.chk('admin: cannot send Student messages', 'authenticated', 'admin@mail.com',
  $s$select * from public.send_student_message('hi')$s$, 'error', null, 'forbidden');
select pg_temp.chk('admin: log list returns all rows', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_get_interaction_logs()$s$, 'rows', 3);
select pg_temp.chk('admin: log list marks Visitor rows (NULL message_id)', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_get_interaction_logs() where source='visitor' and student_email is null$s$, 'rows', 1);
select pg_temp.chk('admin: log list shows Student email for Student rows', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_get_interaction_logs() where source='student' and student_email='student@mail.com'$s$, 'rows', 2);
select pg_temp.chk('admin: unanswered list returns all rows', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_get_unanswered_inquiries()$s$, 'rows', 2);
select pg_temp.chk('admin: log list paginates', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_get_interaction_logs(1)$s$, 'rows', 1);

select pg_temp.chk('admin: publishing records the approving Admin', 'authenticated', 'admin@mail.com',
  $s$with u as (update public.knowledge_entries set publication_status='published' where entry_id='00000000-0000-4000-8000-0000000000f2' returning approved_by_profile_id, approved_at)
     select 1 from u where approved_by_profile_id='00000000-0000-4000-8000-0000000000a1' and approved_at is not null$s$, 'rows', 1);
select pg_temp.chk('admin: unpublishing clears the approval', 'authenticated', 'admin@mail.com',
  $s$with u as (update public.knowledge_entries set publication_status='draft' where entry_id='00000000-0000-4000-8000-0000000000f2' returning approved_by_profile_id)
     select 1 from u where approved_by_profile_id is null$s$, 'rows', 1, null,
  $s$update public.knowledge_entries set publication_status='published' where entry_id='00000000-0000-4000-8000-0000000000f2'$s$);
select pg_temp.chk('admin: can set category, office and valid_until', 'authenticated', 'admin@mail.com',
  $s$update public.knowledge_entries set category='fees', office='Cashier', valid_until='2030-01-01' where entry_id='00000000-0000-4000-8000-0000000000f3'$s$, 'rows', 1);
select pg_temp.chk('admin: cannot set approved_by directly', 'authenticated', 'admin@mail.com',
  $s$update public.knowledge_entries set approved_by_profile_id='00000000-0000-4000-8000-0000000000a1' where entry_id='00000000-0000-4000-8000-0000000000f3'$s$, 'error', null, 'permission denied');
select pg_temp.chk('admin: can resolve an inquiry with an entry', 'authenticated', 'admin@mail.com',
  $s$select public.admin_resolve_inquiry('00000000-0000-4000-8000-000000000a11', '00000000-0000-4000-8000-0000000000f1')$s$, 'ok');
select pg_temp.chk('admin: resolved inquiries leave the unanswered list', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_get_unanswered_inquiries()$s$, 'rows', 1, null,
  $s$update public.unanswered_inquiries set resolved_at=now() where inquiry_id='00000000-0000-4000-8000-000000000a11'$s$);
select pg_temp.chk('admin: resolving twice is rejected', 'authenticated', 'admin@mail.com',
  $s$select public.admin_resolve_inquiry('00000000-0000-4000-8000-000000000a11')$s$, 'error', null, 'not_found',
  $s$update public.unanswered_inquiries set resolved_at=now() where inquiry_id='00000000-0000-4000-8000-000000000a11'$s$);
select pg_temp.chk('student: cannot resolve inquiries', 'authenticated', 'student@mail.com',
  $s$select public.admin_resolve_inquiry('00000000-0000-4000-8000-000000000a11')$s$, 'error', null, 'forbidden');

-- ===================== 5. VISITOR (anon, no profile) =====================
select pg_temp.chk('visitor: no access to profiles', 'anon', null,
  $s$select * from public.profiles$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: no access to conversations', 'anon', null,
  $s$select * from public.conversations$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: no access to messages', 'anon', null,
  $s$select * from public.messages$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: no access to knowledge_entries table', 'anon', null,
  $s$select * from public.knowledge_entries$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: no access to interaction_logs table', 'anon', null,
  $s$select * from public.interaction_logs$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: can read published knowledge only', 'anon', null,
  $s$select * from public.get_published_knowledge()$s$, 'rows', 1);
select pg_temp.chk('visitor: knowledge search works', 'anon', null,
  $s$select * from public.get_published_knowledge('enrollment')$s$, 'rows', 1);
select pg_temp.chk('visitor: expired entries are not retrievable', 'anon', null,
  $s$select * from public.get_published_knowledge()$s$, 'rows', 0, null,
  $s$update public.knowledge_entries set valid_until=current_date - 1 where entry_id='00000000-0000-4000-8000-0000000000f1'$s$);
select pg_temp.chk('visitor: cannot resolve inquiries', 'anon', null,
  $s$select public.admin_resolve_inquiry('00000000-0000-4000-8000-000000000a11')$s$, 'error', null, 'permission denied');
select pg_temp.chk('server: can log an answered Visitor question', 'service_role', null,
  $s$select public.log_visitor_question('Where is the registrar?', true)$s$, 'ok');
select pg_temp.chk('visitor: unanswered question stored with NULL message_id', 'postgres', null,
  $s$select 1 from public.unanswered_inquiries where inquiry_text='Visitor asks' and message_id is null$s$, 'rows', 1, null,
  $s$select public.log_visitor_question('Visitor asks', false)$s$);
select pg_temp.chk('visitor: log row stored with NULL message_id', 'postgres', null,
  $s$select 1 from public.interaction_logs where question_text='Visitor asks' and message_id is null$s$, 'rows', 1, null,
  $s$select public.log_visitor_question('Visitor asks', false)$s$);
select pg_temp.chk('server: empty Visitor question rejected', 'service_role', null,
  $s$select public.log_visitor_question('  ', true)$s$, 'error', null, 'invalid_input');
select pg_temp.chk('visitor: cannot send Student messages', 'anon', null,
  $s$select * from public.send_student_message('hi')$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: cannot call Admin functions', 'anon', null,
  $s$select * from public.admin_get_interaction_logs()$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: cannot call server-only functions', 'anon', null,
  $s$select * from public.record_oassis_response('00000000-0000-4000-8000-0000000000c1','x')$s$, 'error', null, 'permission denied');
select pg_temp.chk('anonymous-flagged session never matches a profile', 'postgres', null,
  $s$select public.current_profile_id() is null$s$, 'ok', null, null,
  $s$select set_config('request.jwt.claims','{"email":"admin@mail.com","role":"authenticated","is_anonymous":true}',true)$s$);

-- ===================== 6. SERVER (service_role) =====================
select pg_temp.chk('server: can record an OASSIS response', 'service_role', null,
  $s$select * from public.record_oassis_response('00000000-0000-4000-8000-0000000000c1','Here is the answer.')$s$, 'rows', 1);
select pg_temp.chk('server: unknown conversation rejected', 'service_role', null,
  $s$select * from public.record_oassis_response(gen_random_uuid(),'x')$s$, 'error', null, 'not_found');
select pg_temp.chk('server: records unanswered inquiry for a Student message', 'service_role', null,
  $s$select public.record_unanswered_for_message('00000000-0000-4000-8000-0000000000d1')$s$, 'rows', 1);
select pg_temp.chk('server: unanswered recording is idempotent', 'postgres', null,
  $s$select 1 from public.unanswered_inquiries where message_id='00000000-0000-4000-8000-0000000000d3' having count(*) = 1$s$, 'rows', 1, null,
  $s$select public.record_unanswered_for_message('00000000-0000-4000-8000-0000000000d3')$s$);
select pg_temp.chk('server: cannot record unanswered for an OASSIS message', 'service_role', null,
  $s$select public.record_unanswered_for_message('00000000-0000-4000-8000-0000000000d2')$s$, 'error', null, 'not_found');

-- ===================== 8. ACTIVATION CODES (migration 12) =====================
select pg_temp.chk('admin: issuing a code for a new email provisions a Student', 'authenticated', 'admin@mail.com',
  $s$select 1 from public.admin_issue_activation_code(' Fresh@Mail.com ') c
     where c.email = 'fresh@mail.com' and c.code ~ '^[A-Z2-9]{4}-[A-Z2-9]{4}$' and c.expires_at > now()$s$, 'rows', 1);
select pg_temp.chk('admin: can issue a code for a provisioned Student', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_issue_activation_code('newstudent@mail.com')$s$, 'rows', 1);
select pg_temp.chk('admin: cannot issue a code for an active Student', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_issue_activation_code('student@mail.com')$s$, 'error', null, 'already active');
select pg_temp.chk('admin: invalid email rejected', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_issue_activation_code('not-an-email')$s$, 'error', null, 'valid email');
select pg_temp.chk('admin: lists Students with their status', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_list_students() where email in ('student@mail.com','newstudent@mail.com')$s$, 'rows', 2);
select pg_temp.chk('admin: cannot read activation code hashes', 'authenticated', 'admin@mail.com',
  $s$select * from public.activation_codes$s$, 'error', null, 'permission denied');
select pg_temp.chk('student: cannot issue activation codes', 'authenticated', 'student@mail.com',
  $s$select * from public.admin_issue_activation_code('x@mail.com')$s$, 'error', null, 'forbidden');
select pg_temp.chk('visitor: cannot issue activation codes', 'anon', null,
  $s$select * from public.admin_issue_activation_code('x@mail.com')$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: cannot check activation codes directly', 'anon', null,
  $s$select public.activation_code_matches('newstudent@mail.com','ABCD-2345')$s$, 'error', null, 'permission denied');
select pg_temp.chk('server: correct code matches (dash and case ignored)', 'service_role', null,
  $s$select 1 where public.activation_code_matches('NewStudent@mail.com','abcd-2345')$s$, 'rows', 1, null,
  $s$insert into public.activation_codes (profile_id, code_hash, expires_at, issued_by_profile_id) values ('00000000-0000-4000-8000-0000000000b2', extensions.crypt('ABCD2345', extensions.gen_salt('bf', 4)), now() + interval '1 day', '00000000-0000-4000-8000-0000000000a1')$s$);
select pg_temp.chk('server: wrong code does not match', 'service_role', null,
  $s$select 1 where public.activation_code_matches('newstudent@mail.com','ABCD-2346')$s$, 'rows', 0, null,
  $s$insert into public.activation_codes (profile_id, code_hash, expires_at, issued_by_profile_id) values ('00000000-0000-4000-8000-0000000000b2', extensions.crypt('ABCD2345', extensions.gen_salt('bf', 4)), now() + interval '1 day', '00000000-0000-4000-8000-0000000000a1')$s$);
select pg_temp.chk('server: expired code does not match', 'service_role', null,
  $s$select 1 where public.activation_code_matches('newstudent@mail.com','ABCD-2345')$s$, 'rows', 0, null,
  $s$insert into public.activation_codes (profile_id, code_hash, expires_at, issued_by_profile_id) values ('00000000-0000-4000-8000-0000000000b2', extensions.crypt('ABCD2345', extensions.gen_salt('bf', 4)), now() - interval '1 minute', '00000000-0000-4000-8000-0000000000a1')$s$);
select pg_temp.chk('server: completing activation activates and clears the code', 'service_role', null,
  $s$select 1 from public.complete_activation('newstudent@mail.com') p
     where p.account_status='active' and p.activated_at is not null$s$, 'rows', 1, null,
  $s$insert into public.activation_codes (profile_id, code_hash, expires_at, issued_by_profile_id) values ('00000000-0000-4000-8000-0000000000b2', extensions.crypt('ABCD2345', extensions.gen_salt('bf', 4)), now() + interval '1 day', '00000000-0000-4000-8000-0000000000a1')$s$);
select pg_temp.chk('server: completing without an open code is rejected', 'service_role', null,
  $s$select * from public.complete_activation('newstudent@mail.com')$s$, 'error', null, 'not_found');

-- ===================== 9. DOCUMENTS, RETRIEVAL, CACHE (migration 13) =====================
select pg_temp.chk('admin: can list knowledge documents', 'authenticated', 'admin@mail.com',
  $s$select * from public.knowledge_documents$s$, 'rows', 0);
select pg_temp.chk('admin: cannot upload a document record directly', 'authenticated', 'admin@mail.com',
  $s$insert into public.knowledge_documents (file_name, mime_type, storage_path, uploaded_by_profile_id) values ('a.pdf','application/pdf','x/a.pdf','00000000-0000-4000-8000-0000000000a1')$s$, 'error', null, 'permission denied');
select pg_temp.chk('student: sees no knowledge documents', 'authenticated', 'student@mail.com',
  $s$select * from public.knowledge_documents$s$, 'rows', 0, null,
  $s$insert into public.knowledge_documents (file_name, mime_type, storage_path, uploaded_by_profile_id) values ('a.pdf','application/pdf','x/a.pdf','00000000-0000-4000-8000-0000000000a1')$s$);
select pg_temp.chk('visitor: cannot read knowledge documents', 'anon', null,
  $s$select * from public.knowledge_documents$s$, 'error', null, 'permission denied');
select pg_temp.chk('admin: deleting a document removes its entries', 'postgres', null,
  $s$select 1 where not exists (select 1 from public.knowledge_entries where entry_id = '00000000-0000-4000-8000-0000000000f8')$s$, 'rows', 1, null,
  $s$insert into public.knowledge_documents (document_id, file_name, mime_type, storage_path, uploaded_by_profile_id) values ('00000000-0000-4000-8000-0000000000d1','a.pdf','application/pdf','x/a.pdf','00000000-0000-4000-8000-0000000000a1'); insert into public.knowledge_entries (entry_id, created_by_profile_id, title, content, source_document_id) values ('00000000-0000-4000-8000-0000000000f8','00000000-0000-4000-8000-0000000000a1','From file','Text','00000000-0000-4000-8000-0000000000d1'); delete from public.knowledge_documents where document_id = '00000000-0000-4000-8000-0000000000d1'$s$);
select pg_temp.chk('admin: cannot read the response cache', 'authenticated', 'admin@mail.com',
  $s$select * from public.response_cache$s$, 'error', null, 'permission denied');
select pg_temp.chk('admin: cannot read embeddings', 'authenticated', 'admin@mail.com',
  $s$select * from public.knowledge_embeddings$s$, 'error', null, 'permission denied');
select pg_temp.chk('admin: can read reply traces', 'authenticated', 'admin@mail.com',
  $s$select * from public.reply_traces$s$, 'rows', 1, null,
  $s$insert into public.reply_traces (channel, method) values ('visitor','llm')$s$);
select pg_temp.chk('student: sees no reply traces', 'authenticated', 'student@mail.com',
  $s$select * from public.reply_traces$s$, 'rows', 0, null,
  $s$insert into public.reply_traces (channel, method) values ('visitor','llm')$s$);
select pg_temp.chk('visitor: cannot call match_knowledge', 'anon', null,
  $s$select * from public.match_knowledge('registrar')$s$, 'error', null, 'permission denied');
select pg_temp.chk('server: match_knowledge finds a published entry by keyword', 'service_role', null,
  $s$select 1 from public.match_knowledge('zebrafish lab') where entry_id = '00000000-0000-4000-8000-0000000000f9'$s$, 'rows', 1, null,
  $s$insert into public.knowledge_entries (entry_id, created_by_profile_id, title, content, publication_status) values ('00000000-0000-4000-8000-0000000000f9', '00000000-0000-4000-8000-0000000000a1', 'Zebrafish lab', 'The zebrafish lab is on the third floor.', 'published')$s$);
select pg_temp.chk('server: new published entry needs an embedding', 'service_role', null,
  $s$select 1 from public.entries_needing_embedding() where entry_id = '00000000-0000-4000-8000-0000000000f9'$s$, 'rows', 1, null,
  $s$insert into public.knowledge_entries (entry_id, created_by_profile_id, title, content, publication_status) values ('00000000-0000-4000-8000-0000000000f9', '00000000-0000-4000-8000-0000000000a1', 'Zebrafish lab', 'The zebrafish lab is on the third floor.', 'published')$s$);

-- ===================== 10. ENTRY ON/OFF (migration 16) =====================
select pg_temp.chk('admin: can turn an entry off', 'authenticated', 'admin@mail.com',
  $s$update public.knowledge_entries set is_enabled=false where entry_id='00000000-0000-4000-8000-0000000000f1'$s$, 'rows', 1);
select pg_temp.chk('student: cannot turn an entry off', 'authenticated', 'student@mail.com',
  $s$update public.knowledge_entries set is_enabled=false where entry_id='00000000-0000-4000-8000-0000000000f1'$s$, 'rows', 0);
select pg_temp.chk('visitor: turned-off entry is not retrievable', 'anon', null,
  $s$select * from public.get_published_knowledge('enrollment')$s$, 'rows', 0, null,
  $s$update public.knowledge_entries set is_enabled=false where entry_id='00000000-0000-4000-8000-0000000000f1'$s$);
select pg_temp.chk('server: match_knowledge skips a turned-off entry', 'service_role', null,
  $s$select 1 from public.match_knowledge('zebrafish lab') where entry_id = '00000000-0000-4000-8000-0000000000f9'$s$, 'rows', 0, null,
  $s$insert into public.knowledge_entries (entry_id, created_by_profile_id, title, content, publication_status, is_enabled) values ('00000000-0000-4000-8000-0000000000f9', '00000000-0000-4000-8000-0000000000a1', 'Zebrafish lab', 'The zebrafish lab is on the third floor.', 'published', false)$s$);

-- ===================== 11. ENTRY IMAGES (migration 17) =====================
select pg_temp.chk('admin: can attach an image to an entry', 'authenticated', 'admin@mail.com',
  $s$update public.knowledge_entries set image_id='00000000-0000-4000-8000-000000000171' where entry_id='00000000-0000-4000-8000-0000000000f1'$s$, 'rows', 1, null,
  $s$insert into public.knowledge_images (image_id, size_bytes, uploaded_by_profile_id, created_at) values ('00000000-0000-4000-8000-000000000171', 1000, '00000000-0000-4000-8000-0000000000a1', now() - interval '2 hours')$s$);
select pg_temp.chk('admin: cannot read the image table', 'authenticated', 'admin@mail.com',
  $s$select * from public.knowledge_images$s$, 'error', null, 'permission denied');
select pg_temp.chk('admin: cannot reserve image storage directly', 'authenticated', 'admin@mail.com',
  $s$select public.reserve_image('00000000-0000-4000-8000-000000000172', '00000000-0000-4000-8000-0000000000a1', 100000)$s$, 'error', null, 'permission denied');
select pg_temp.chk('visitor: cannot reserve image storage', 'anon', null,
  $s$select public.reserve_image('00000000-0000-4000-8000-000000000172', '00000000-0000-4000-8000-0000000000a1', 100000)$s$, 'error', null, 'permission denied');
select pg_temp.chk('server: reserves image storage', 'service_role', null,
  $s$select 1 where public.reserve_image('00000000-0000-4000-8000-000000000172', '00000000-0000-4000-8000-0000000000a1', 100000)$s$, 'rows', 1);
select pg_temp.chk('server: refuses an image past the 9 GB limit', 'service_role', null,
  $s$select 1 where public.reserve_image('00000000-0000-4000-8000-000000000172', '00000000-0000-4000-8000-0000000000a1', 100000)$s$, 'rows', 0, null,
  $s$insert into public.knowledge_images (image_id, size_bytes, uploaded_by_profile_id) select gen_random_uuid(), 1048576, '00000000-0000-4000-8000-0000000000a1' from generate_series(1, 8583)$s$);
select pg_temp.chk('server: lists an old image no entry uses', 'service_role', null,
  $s$select 1 from public.unused_images() where image_id='00000000-0000-4000-8000-000000000171'$s$, 'rows', 1, null,
  $s$insert into public.knowledge_images (image_id, size_bytes, uploaded_by_profile_id, created_at) values ('00000000-0000-4000-8000-000000000171', 1000, '00000000-0000-4000-8000-0000000000a1', now() - interval '2 hours')$s$);
select pg_temp.chk('server: an image in use is not listed as unused', 'service_role', null,
  $s$select 1 from public.unused_images() where image_id='00000000-0000-4000-8000-000000000171'$s$, 'rows', 0, null,
  $s$insert into public.knowledge_images (image_id, size_bytes, uploaded_by_profile_id, created_at) values ('00000000-0000-4000-8000-000000000171', 1000, '00000000-0000-4000-8000-0000000000a1', now() - interval '2 hours'); update public.knowledge_entries set image_id='00000000-0000-4000-8000-000000000171' where entry_id='00000000-0000-4000-8000-0000000000f1'$s$);

-- ===================== 12. PRIVATE MESSAGES (migration 18) =====================
select pg_temp.chk('student: sending does not log the message', 'postgres', null,
  $s$select 1 from public.interaction_logs where question_text = 'I feel so tired lately'$s$, 'rows', 0, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.send_student_message('I feel so tired lately')).message_id$s$);
select pg_temp.chk('server: logs an ordinary question once', 'postgres', null,
  $s$select 1 from public.interaction_logs where question_text = 'Where is the clinic?' and message_id = '00000000-0000-4000-8000-000000000181'$s$, 'rows', 1, null,
  $s$do $d$ begin
       insert into public.messages (message_id, conversation_id, sender_type, content)
       values ('00000000-0000-4000-8000-000000000181', '00000000-0000-4000-8000-0000000000c1', 'student', 'Where is the clinic?');
       perform public.log_student_question('00000000-0000-4000-8000-000000000181', true);
       perform public.log_student_question('00000000-0000-4000-8000-000000000181', true);
     end $d$$s$);
select pg_temp.chk('server: an answered question is not an unanswered inquiry', 'postgres', null,
  $s$select 1 from public.unanswered_inquiries where message_id = '00000000-0000-4000-8000-000000000181'$s$, 'rows', 0, null,
  $s$do $d$ begin
       insert into public.messages (message_id, conversation_id, sender_type, content)
       values ('00000000-0000-4000-8000-000000000181', '00000000-0000-4000-8000-0000000000c1', 'student', 'Where is the clinic?');
       perform public.log_student_question('00000000-0000-4000-8000-000000000181', true);
     end $d$$s$);
select pg_temp.chk('server: an unanswered question is also recorded for review', 'postgres', null,
  $s$select 1 from public.unanswered_inquiries where message_id = '00000000-0000-4000-8000-000000000181'$s$, 'rows', 1, null,
  $s$do $d$ begin
       insert into public.messages (message_id, conversation_id, sender_type, content)
       values ('00000000-0000-4000-8000-000000000181', '00000000-0000-4000-8000-0000000000c1', 'student', 'Where is the clinic?');
       perform public.log_student_question('00000000-0000-4000-8000-000000000181', false);
     end $d$$s$);
select pg_temp.chk('server: cannot log an unknown message', 'service_role', null,
  $s$select public.log_student_question(gen_random_uuid(), true)$s$, 'error', null, 'not_found');
select pg_temp.chk('student: cannot call log_student_question', 'authenticated', 'student@mail.com',
  $s$select public.log_student_question('00000000-0000-4000-8000-0000000000d1', true)$s$, 'error', null, 'permission denied');

-- ===================== 13. STUDENT DETAILS AND PASSWORD RESET (migration 19) =====================
select pg_temp.chk('student: saves own details, trimmed', 'authenticated', 'student@mail.com',
  $s$select 1 from public.save_my_details('  Jo   Cruz ', '  ') d where d.nickname = 'Jo Cruz' and d.about_me is null$s$, 'rows', 1);
select pg_temp.chk('student: reads own details', 'authenticated', 'student@mail.com',
  $s$select * from public.student_details$s$, 'rows', 1, null,
  $s$insert into public.student_details (profile_id, nickname) values ('00000000-0000-4000-8000-0000000000b1', 'Jo')$s$);
select pg_temp.chk('student: cannot read the details of another Student', 'authenticated', 'student@mail.com',
  $s$select * from public.student_details where nickname = 'Other'$s$, 'rows', 0, null,
  $s$insert into public.student_details (profile_id, nickname) values ('00000000-0000-4000-8000-0000000000b2', 'Other')$s$);
select pg_temp.chk('admin: cannot read Student details', 'authenticated', 'admin@mail.com',
  $s$select * from public.student_details$s$, 'rows', 0, null,
  $s$insert into public.student_details (profile_id, nickname) values ('00000000-0000-4000-8000-0000000000b1', 'Jo')$s$);
select pg_temp.chk('visitor: cannot read Student details', 'anon', null,
  $s$select * from public.student_details$s$, 'error', null, 'permission denied');
select pg_temp.chk('student: cannot write the details table directly', 'authenticated', 'student@mail.com',
  $s$insert into public.student_details (profile_id, nickname) values ('00000000-0000-4000-8000-0000000000b1', 'Jo')$s$, 'error', null, 'permission denied');
select pg_temp.chk('student: long about me rejected', 'authenticated', 'student@mail.com',
  $s$select public.save_my_details('Jo', repeat('a', 301))$s$, 'error', null, 'invalid_input');
select pg_temp.chk('admin: cannot save Student details', 'authenticated', 'admin@mail.com',
  $s$select public.save_my_details('Jo', null)$s$, 'error', null, 'forbidden');
select pg_temp.chk('student: saving details keeps the photo', 'postgres', null,
  $s$select 1 from public.student_details where nickname = 'New' and photo_id = '00000000-0000-4000-8000-000000000191'$s$, 'rows', 1, null,
  $s$do $d$ begin
       perform public.reserve_image('00000000-0000-4000-8000-000000000191', '00000000-0000-4000-8000-0000000000b1', 1000, true);
       insert into public.student_details (profile_id, photo_id) values ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-000000000191');
       perform set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true);
       perform public.save_my_details('New', null);
     end $d$$s$);
select pg_temp.chk('server: a profile photo is not listed as unused', 'service_role', null,
  $s$select 1 from public.unused_images() where image_id = '00000000-0000-4000-8000-000000000191'$s$, 'rows', 0, null,
  $s$do $d$ begin
       insert into public.knowledge_images (image_id, size_bytes, uploaded_by_profile_id, created_at, is_private)
       values ('00000000-0000-4000-8000-000000000191', 1000, '00000000-0000-4000-8000-0000000000b1', now() - interval '2 hours', true);
       insert into public.student_details (profile_id, photo_id) values ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-000000000191');
     end $d$$s$);
select pg_temp.chk('admin: issues a one-day reset code for an active Student', 'authenticated', 'admin@mail.com',
  $s$select 1 from public.admin_issue_activation_code('student@mail.com', true) c where c.expires_at <= now() + interval '1 day'$s$, 'rows', 1);
select pg_temp.chk('admin: no reset code for a Student who has not activated', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_issue_activation_code('newstudent@mail.com', true)$s$, 'error', null, 'only an active Student');
select pg_temp.chk('admin: no reset code for an Admin', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_issue_activation_code('admin@mail.com', true)$s$, 'error', null, 'only an active Student');
select pg_temp.chk('student: cannot issue a reset code', 'authenticated', 'student@mail.com',
  $s$select * from public.admin_issue_activation_code('student@mail.com', true)$s$, 'error', null, 'forbidden');
select pg_temp.chk('server: a reset code works once and keeps the activation date', 'service_role', null,
  $s$select 1 from public.profiles where email = 'student@mail.com' and activated_at = '2026-01-02 00:00+00' and account_status = 'active' and not exists (select 1 from public.activation_codes a where a.profile_id = profiles.profile_id)$s$, 'rows', 1, null,
  $s$do $d$ begin
       update public.profiles set activated_at = '2026-01-02 00:00+00' where email = 'student@mail.com';
       insert into public.activation_codes (profile_id, code_hash, expires_at, issued_by_profile_id)
       values ('00000000-0000-4000-8000-0000000000b1', extensions.crypt('ABCD2345', extensions.gen_salt('bf', 4)), now() + interval '1 day', '00000000-0000-4000-8000-0000000000a1');
       if not public.activation_code_matches('student@mail.com', 'ABCD-2345') then raise exception 'code does not match'; end if;
       perform public.complete_activation('student@mail.com');
     end $d$$s$);

-- ===================== 14. STUDENT IDS AND IMPORT (migration 20) =====================
select pg_temp.chk('profiles: student_id must be unique', 'postgres', null,
  $s$update public.profiles set student_id = '02000111111' where email in ('student@mail.com','newstudent@mail.com')$s$, 'error', null, 'duplicate key');
select pg_temp.chk('profiles: an Admin has no student_id', 'postgres', null,
  $s$update public.profiles set student_id = '02000111111' where email = 'admin@mail.com'$s$, 'error', null, 'check constraint');
select pg_temp.chk('admin: check finds each problem in a list', 'authenticated', 'admin@mail.com',
  $s$select 1 from jsonb_array_elements(public.admin_check_students('[
       {"email":"","student_id":"0200"}, {"email":"bad","student_id":"0201"},
       {"email":"=x@sti.test","student_id":"0202"}, {"email":"a@sti.test","student_id":""},
       {"email":"b@sti.test","student_id":"2.00E+10"},
       {"email":"c@sti.test","student_id":"0203"}, {"email":"c@sti.test","student_id":"0204"},
       {"email":"d@sti.test","student_id":"0205"}, {"email":"e@sti.test","student_id":"0205"},
       {"email":"admin@mail.com","student_id":"0206"},
       {"email":"f@sti.test","student_id":"0299"}]')) r
     where r ->> 'status' = 'error' and r ->> 'note' is not null$s$, 'rows', 11, null,
  $s$update public.profiles set student_id = '0299' where email = 'student@mail.com'$s$);
select pg_temp.chk('admin: check sorts good rows by what an import does', 'authenticated', 'admin@mail.com',
  $s$select 1 where (select string_agg(r ->> 'status', ',' order by n) from jsonb_array_elements(public.admin_check_students('[
       {"email":" New@STI.test ","student_id":" 0200 111 "}, {"email":"new@sti.test","student_id":"0200111"},
       {"email":"student@mail.com","student_id":"0299"}, {"email":"newstudent@mail.com","student_id":"0298"}]'))
       with ordinality t (r, n)) = 'new,duplicate,active,no_code'$s$, 'rows', 1, null,
  $s$do $d$ begin
       update public.profiles set student_id = '0299' where email = 'student@mail.com';
       update public.profiles set account_status = 'provisioned', activated_at = null where email = 'newstudent@mail.com';
       delete from public.activation_codes;
     end $d$$s$);
select pg_temp.chk('admin: import adds a Student with ID and a working code', 'postgres', null,
  $s$select 1 from public.profiles where email = 'new@sti.test' and student_id = '0200111' and account_status = 'provisioned'$s$, 'rows', 1, null,
  $s$do $d$ declare r jsonb; begin
       perform set_config('request.jwt.claims','{"email":"admin@mail.com","role":"authenticated"}',true);
       r := public.admin_import_students('[{"email":"new@sti.test","student_id":"0200111"}]') -> 0;
       if not public.activation_code_matches('new@sti.test', r ->> 'code') then raise exception 'code does not match'; end if;
       if public.admin_check_students('[{"email":"new@sti.test","student_id":"0200111"}]') -> 0 ->> 'status' <> 'has_code' then raise exception 'not has_code'; end if;
     end $d$$s$);
select pg_temp.chk('admin: import saves the ID of an active Student without a code', 'postgres', null,
  $s$select 1 from public.profiles p where p.email = 'student@mail.com' and p.student_id = '0299' and p.account_status = 'active'
     and not exists (select 1 from public.activation_codes a where a.profile_id = p.profile_id)$s$, 'rows', 1, null,
  $s$do $d$ begin
       delete from public.activation_codes;
       perform set_config('request.jwt.claims','{"email":"admin@mail.com","role":"authenticated"}',true);
       if public.admin_import_students('[{"email":"student@mail.com","student_id":"0299"}]') -> 0 ? 'code' then raise exception 'got a code'; end if;
     end $d$$s$);
select pg_temp.chk('admin: import skips a row with a problem', 'authenticated', 'admin@mail.com',
  $s$select 1 from jsonb_array_elements(public.admin_import_students('[{"email":"bad","student_id":"0200"}]')) r where r ->> 'status' = 'error' and not r ? 'code'$s$, 'rows', 1);
select pg_temp.chk('admin: import takes up to 50 rows', 'authenticated', 'admin@mail.com',
  $s$select public.admin_import_students((select jsonb_agg(jsonb_build_object('email', 's' || g || '@sti.test', 'student_id', '0200' || g)) from generate_series(1, 51) g))$s$, 'error', null, 'up to 50');
select pg_temp.chk('admin: student list is searched by student ID', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_list_students('abc-29') where email = 'student@mail.com'$s$, 'rows', 1, null,
  $s$update public.profiles set student_id = 'ABC-299' where email = 'student@mail.com'$s$);
select pg_temp.chk('student: cannot check a list', 'authenticated', 'student@mail.com',
  $s$select public.admin_check_students('[{"email":"x@sti.test","student_id":"0200"}]')$s$, 'error', null, 'forbidden');
select pg_temp.chk('student: cannot import', 'authenticated', 'student@mail.com',
  $s$select public.admin_import_students('[{"email":"x@sti.test","student_id":"0200"}]')$s$, 'error', null, 'forbidden');
select pg_temp.chk('visitor: cannot import', 'anon', null,
  $s$select public.admin_import_students('[{"email":"x@sti.test","student_id":"0200"}]')$s$, 'error', null, 'permission denied');

-- ===================== 15. DELETE AND CONTEXT LOGS (migration 21) =====================
-- d1 question, d2 its reply, d3 question, d4 its reply; logs b11 (d1), b12 (d3), b13 (visitor)
select pg_temp.chk('delete: the OASSIS reply is hidden with the message', 'authenticated', 'student@mail.com',
  $s$select * from public.get_my_messages() where message_id in ('00000000-0000-4000-8000-0000000000d1','00000000-0000-4000-8000-0000000000d2')$s$, 'rows', 0, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.archive_my_message('00000000-0000-4000-8000-0000000000d1')).message_id$s$);
select pg_temp.chk('delete: other messages stay', 'authenticated', 'student@mail.com',
  $s$select * from public.get_my_messages() where message_id in ('00000000-0000-4000-8000-0000000000d3','00000000-0000-4000-8000-0000000000d4')$s$, 'rows', 2, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.archive_my_message('00000000-0000-4000-8000-0000000000d1')).message_id$s$);
select pg_temp.chk('delete: the Admin log keeps its copy', 'postgres', null,
  $s$select 1 from public.interaction_logs where message_id = '00000000-0000-4000-8000-0000000000d1'$s$, 'rows', 1, null,
  $s$select set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true), (public.archive_my_message('00000000-0000-4000-8000-0000000000d1')).message_id$s$);
select pg_temp.chk('server: the logged answer is kept', 'postgres', null,
  $s$select 1 from public.interaction_logs where message_id = '00000000-0000-4000-8000-000000000181' and answer_text = 'Second floor.' and answered$s$, 'rows', 1, null,
  $s$do $d$ begin
       insert into public.messages (message_id, conversation_id, sender_type, content)
       values ('00000000-0000-4000-8000-000000000181', '00000000-0000-4000-8000-0000000000c1', 'student', 'Where is the clinic?');
       perform public.log_student_question('00000000-0000-4000-8000-000000000181', true, 'Second floor.');
     end $d$$s$);
select pg_temp.chk('claim: a conversation quiet for 9 minutes is left alone', 'service_role', null,
  $s$select 1 where public.claim_quiet_conversation() is not null$s$, 'rows', 0, null,
  $s$do $d$ begin
       update public.interaction_logs set session_id = null;
       update public.conversations set last_activity_at = now() - interval '9 minutes';
     end $d$$s$);
select pg_temp.chk('claim: a quiet conversation returns its questions in order', 'service_role', null,
  $s$select 1 from (select public.claim_quiet_conversation() as j offset 0) t
     where jsonb_array_length(j -> 'logs') = 2 and j -> 'logs' -> 0 ->> 'log_id' = '00000000-0000-4000-8000-000000000b11'$s$, 'rows', 1, null,
  $s$do $d$ begin
       update public.interaction_logs set session_id = null;
       update public.conversations set last_activity_at = now() - interval '11 minutes';
     end $d$$s$);
select pg_temp.chk('claim: two runs do not take the same conversation', 'service_role', null,
  $s$select 1 where public.claim_quiet_conversation() is not null$s$, 'rows', 0, null,
  $s$do $d$ begin
       update public.interaction_logs set session_id = null;
       update public.conversations set last_activity_at = now() - interval '11 minutes';
       perform public.claim_quiet_conversation();
     end $d$$s$);
select pg_temp.chk('claim: personal messages that are not logged are never returned', 'service_role', null,
  $s$select 1 from (select public.claim_quiet_conversation()::text as j offset 0) t where j is not null and j not ilike '%lonely%'$s$, 'rows', 1, null,
  $s$do $d$ begin
       insert into public.messages (conversation_id, sender_type, content, sent_at)
       values ('00000000-0000-4000-8000-0000000000c1', 'student', 'I feel lonely', '2026-10-05 09:02+00');
       update public.interaction_logs set session_id = null;
       update public.conversations set last_activity_at = now() - interval '11 minutes';
     end $d$$s$);
select pg_temp.chk('save: two topics become two context logs', 'postgres', null,
  $s$select 1 from public.chat_sessions s join public.interaction_logs l using (session_id) where s.title in ('Enrollment','Gym hours') and s.ended_at = l.recorded_at$s$, 'rows', 2, null,
  $s$do $d$ begin
       update public.interaction_logs set session_id = null;
       perform public.save_context_logs('00000000-0000-4000-8000-0000000000c1', null,
         '[{"title":"Enrollment","summary":"S","keywords":["enrollment"],"log_ids":["00000000-0000-4000-8000-000000000b11"]},
           {"title":"Gym hours","summary":"S","keywords":["gym"],"log_ids":["00000000-0000-4000-8000-000000000b12"]}]');
     end $d$$s$);
select pg_temp.chk('save: a continued topic updates the same context log', 'postgres', null,
  $s$select 1 from public.chat_sessions where session_id = '00000000-0000-4000-8000-000000000c11' and title = 'Updated' and ended_at = now() - interval '1 minute'
     and (select count(*) from public.interaction_logs where session_id = '00000000-0000-4000-8000-000000000c11') = 3$s$, 'rows', 1, null,
  $s$do $d$ declare v_log uuid; begin
       insert into public.messages (message_id, conversation_id, sender_type, content)
       values ('00000000-0000-4000-8000-000000000181', '00000000-0000-4000-8000-0000000000c1', 'student', 'How much?');
       insert into public.interaction_logs (message_id, question_text, recorded_at)
       values ('00000000-0000-4000-8000-000000000181', 'How much?', now() - interval '1 minute') returning log_id into v_log;
       perform public.save_context_logs('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-000000000c11',
         jsonb_build_array(jsonb_build_object('title','Updated','summary','S','keywords','[]'::jsonb,'log_ids',jsonb_build_array(v_log),'continues',true)));
     end $d$$s$);
select pg_temp.chk('save: a Visitor question is never put in a Student log', 'postgres', null,
  $s$select 1 from public.interaction_logs where log_id = '00000000-0000-4000-8000-000000000b13' and session_id is not null$s$, 'rows', 0, null,
  $s$select public.save_context_logs('00000000-0000-4000-8000-0000000000c1', null,
       '[{"title":"X","summary":"S","keywords":[],"log_ids":["00000000-0000-4000-8000-000000000b13"]}]')$s$);
select pg_temp.chk('admin: one row per context log, plus the Visitor question', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_search_logs()$s$, 'rows', 2);
select pg_temp.chk('admin: a context log shows its counts and Student', 'authenticated', 'admin@mail.com',
  $s$select 1 from public.admin_search_logs() where title = 'Enrollment and gym schedule' and question_count = 2 and unanswered_count = 1 and student_email = 'student@mail.com'$s$, 'rows', 1);
select pg_temp.chk('admin: search finds a word inside a question', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_search_logs('PARKING')$s$, 'rows', 1);
select pg_temp.chk('admin: search finds a Student ID', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_search_logs('0200-77')$s$, 'rows', 1, null,
  $s$update public.profiles set student_id = '0200-7788' where email = 'student@mail.com'$s$);
select pg_temp.chk('admin: search finds an email', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_search_logs('student@mail')$s$, 'rows', 1);
select pg_temp.chk('admin: search with no match', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_search_logs('zzz')$s$, 'rows', 0);
select pg_temp.chk('admin: Visitor filter stays anonymous', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_search_logs(p_source => 'visitor') where student_email is null and student_id is null$s$, 'rows', 1);
select pg_temp.chk('admin: unanswered filter with Students', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_search_logs(p_unanswered => true, p_source => 'student')$s$, 'rows', 1);
select pg_temp.chk('admin: date filter', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_search_logs(p_from => '2026-10-05 10:00+00', p_to => '2026-10-06 00:00+00')$s$, 'rows', 1);
select pg_temp.chk('admin: next page starts after the last row', 'authenticated', 'admin@mail.com',
  $s$select n.* from (select * from public.admin_search_logs(p_limit => 1)) f, public.admin_search_logs(p_before => f.ended_at, p_before_id => f.id) n where n.id <> f.id$s$, 'rows', 1);
select pg_temp.chk('admin: opens the questions of a context log', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_get_log_items('00000000-0000-4000-8000-000000000c11')$s$, 'rows', 2);
select pg_temp.chk('admin: opens a Visitor question', 'authenticated', 'admin@mail.com',
  $s$select * from public.admin_get_log_items('00000000-0000-4000-8000-000000000b13')$s$, 'rows', 1);
select pg_temp.chk('student: cannot search the logs', 'authenticated', 'student@mail.com',
  $s$select * from public.admin_search_logs()$s$, 'error', null, 'forbidden');
select pg_temp.chk('student: cannot open a log', 'authenticated', 'student@mail.com',
  $s$select * from public.admin_get_log_items('00000000-0000-4000-8000-000000000c11')$s$, 'error', null, 'forbidden');
select pg_temp.chk('visitor: cannot search the logs', 'anon', null,
  $s$select * from public.admin_search_logs()$s$, 'error', null, 'permission denied');
select pg_temp.chk('admin: cannot write context logs', 'authenticated', 'admin@mail.com',
  $s$select public.save_context_logs('00000000-0000-4000-8000-0000000000c1', null, '[]')$s$, 'error', null, 'permission denied');

-- ===================== 16. STUDENT MEMORY AND SUGGESTED TOPICS (migration 22) =====================
-- d1 and d3 are messages of student@mail.com (b1); newstudent@mail.com is b2
select pg_temp.chk('memory: the Student reads their own', 'authenticated', 'student@mail.com',
  $s$select * from public.student_memories where content = '2nd year BSIT student'$s$, 'rows', 1, null,
  $s$select public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[{"text":"2nd year BSIT student"}]')$s$);
select pg_temp.chk('memory: another Student sees nothing', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.student_memories$s$, 'rows', 0, null,
  $s$do $d$ begin
       update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com';
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[{"text":"2nd year BSIT student"}]');
     end $d$$s$);
select pg_temp.chk('memory: an Admin sees nothing', 'authenticated', 'admin@mail.com',
  $s$select * from public.student_memories$s$, 'rows', 0, null,
  $s$select public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[{"text":"2nd year BSIT student"}]')$s$);
select pg_temp.chk('memory: a Visitor cannot read it', 'anon', null,
  $s$select * from public.student_memories$s$, 'error', null, 'permission denied');
select pg_temp.chk('memory: a Student cannot write the table', 'authenticated', 'student@mail.com',
  $s$insert into public.student_memories (profile_id, content) values ('00000000-0000-4000-8000-0000000000b1', 'x')$s$, 'error', null, 'permission denied');
select pg_temp.chk('memory: a Student cannot call the server save', 'authenticated', 'student@mail.com',
  $s$select public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[]')$s$, 'error', null, 'permission denied');
select pg_temp.chk('memory: an update replaces the old one, and a repeat is kept once', 'postgres', null,
  $s$select 1 from public.student_memories$s$, 'rows', 1, null,
  $s$do $d$ declare v_id uuid; begin
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[{"text":"1st year"}]');
       select memory_id into v_id from public.student_memories;
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d3', jsonb_build_array(jsonb_build_object('text','2nd year','replaces',v_id)));
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d3', '[{"text":"2ND YEAR"}]');
     end $d$$s$);
select pg_temp.chk('memory: cannot replace the memory of another Student', 'postgres', null,
  $s$select 1 from public.student_memories where memory_id = '00000000-0000-4000-8000-000000000221'$s$, 'rows', 1, null,
  $s$do $d$ begin
       insert into public.student_memories (memory_id, profile_id, content) values ('00000000-0000-4000-8000-000000000221', '00000000-0000-4000-8000-0000000000b2', 'Plays chess');
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[{"text":"x","replaces":"00000000-0000-4000-8000-000000000221"}]');
     end $d$$s$);
select pg_temp.chk('memory: only the 20 newest are kept', 'postgres', null,
  $s$select 1 from public.student_memories where content <> 'fact 1'$s$, 'rows', 20, null,
  $s$select public.save_student_memories('00000000-0000-4000-8000-0000000000d1', (select jsonb_agg(jsonb_build_object('text', 'fact ' || g) order by g) from generate_series(1, 21) g))$s$);
select pg_temp.chk('memory: nothing is saved when it is off', 'postgres', null,
  $s$select 1 from public.student_memories$s$, 'rows', 0, null,
  $s$do $d$ begin
       perform set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true);
       perform public.set_my_memory(false);
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[{"text":"x"}]');
     end $d$$s$);
select pg_temp.chk('memory: turning it off keeps the nickname', 'postgres', null,
  $s$select 1 from public.student_details where nickname = 'Jo' and not memory_on$s$, 'rows', 1, null,
  $s$do $d$ begin
       perform set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true);
       perform public.save_my_details('Jo', null);
       perform public.set_my_memory(false);
     end $d$$s$);
select pg_temp.chk('memory: deleting a message deletes what came from it', 'postgres', null,
  $s$select 1 from public.student_memories where content = 'keep'$s$, 'rows', 1, null,
  $s$do $d$ begin
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[{"text":"gone"}]');
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d3', '[{"text":"keep"}]');
       perform set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true);
       perform public.archive_my_message('00000000-0000-4000-8000-0000000000d1');
       perform public.save_student_memories('00000000-0000-4000-8000-0000000000d1', '[{"text":"late"}]');
       if (select count(*) from public.student_memories) <> 1 then raise exception 'not forgotten'; end if;
     end $d$$s$);
select pg_temp.chk('memory: a Student deletes only their own', 'postgres', null,
  $s$select 1 from public.student_memories where memory_id = '00000000-0000-4000-8000-000000000221' and (select count(*) from public.student_memories) = 1$s$, 'rows', 1, null,
  $s$do $d$ begin
       insert into public.student_memories (memory_id, profile_id, content) values
         ('00000000-0000-4000-8000-000000000221', '00000000-0000-4000-8000-0000000000b2', 'Plays chess'),
         ('00000000-0000-4000-8000-000000000222', '00000000-0000-4000-8000-0000000000b1', 'Plays guitar');
       perform set_config('request.jwt.claims','{"email":"student@mail.com","role":"authenticated"}',true);
       if public.delete_my_memories('{00000000-0000-4000-8000-000000000221,00000000-0000-4000-8000-000000000222}') <> 1 then raise exception 'wrong count'; end if;
     end $d$$s$);
select pg_temp.chk('memory: an Admin has none to delete', 'authenticated', 'admin@mail.com',
  $s$select public.delete_my_memories('{}')$s$, 'error', null, 'forbidden');

select pg_temp.chk('topics: new questions are returned', 'service_role', null,
  $s$select 1 where jsonb_array_length(public.get_topic_candidates() -> 'questions') = 2$s$, 'rows', 1);
select pg_temp.chk('topics: nothing to do until a new question comes', 'service_role', null,
  $s$select 1 where public.get_topic_candidates() is null$s$, 'rows', 1, null,
  $s$select public.save_topic_suggestions((select array_agg(inquiry_id) from public.unanswered_inquiries), '[]')$s$);
select pg_temp.chk('topics: one question does not make a topic', 'postgres', null,
  $s$select 1 from public.topic_suggestions$s$, 'rows', 0, null,
  $s$select public.save_topic_suggestions('{00000000-0000-4000-8000-000000000a11}', '[{"title":"Gym","inquiry_ids":["00000000-0000-4000-8000-000000000a11"]}]')$s$);
select pg_temp.chk('topics: the Admin sees a topic with its questions', 'authenticated', 'admin@mail.com',
  $s$select 1 from public.admin_get_topic_suggestions() where title = 'Campus access' and question_count = 2 and jsonb_array_length(questions) = 2$s$, 'rows', 1, null,
  $s$select public.save_topic_suggestions('{00000000-0000-4000-8000-000000000a11,00000000-0000-4000-8000-000000000a12}', '[{"title":"Campus access","inquiry_ids":["00000000-0000-4000-8000-000000000a11","00000000-0000-4000-8000-000000000a12"]}]')$s$);
select pg_temp.chk('topics: suggesting never adds a knowledge entry', 'postgres', null,
  $s$select 1 from public.knowledge_entries where title = 'Campus access'$s$, 'rows', 0, null,
  $s$select public.save_topic_suggestions('{00000000-0000-4000-8000-000000000a11,00000000-0000-4000-8000-000000000a12}', '[{"title":"Campus access","inquiry_ids":["00000000-0000-4000-8000-000000000a11","00000000-0000-4000-8000-000000000a12"]}]')$s$);
select pg_temp.chk('topics: an open topic takes one more question', 'postgres', null,
  $s$select 1 from public.unanswered_inquiries where suggestion_id = '00000000-0000-4000-8000-000000000231'$s$, 'rows', 1, null,
  $s$do $d$ begin
       insert into public.topic_suggestions (suggestion_id, title) values ('00000000-0000-4000-8000-000000000231', 'Gym');
       perform public.save_topic_suggestions('{00000000-0000-4000-8000-000000000a11}', '[{"suggestion_id":"00000000-0000-4000-8000-000000000231","title":"Gym","inquiry_ids":["00000000-0000-4000-8000-000000000a11"]}]');
     end $d$$s$);
select pg_temp.chk('topics: answering one closes its questions with the entry', 'postgres', null,
  $s$select 1 from public.unanswered_inquiries where resolved_entry_id = '00000000-0000-4000-8000-0000000000f1'$s$, 'rows', 2, null,
  $s$do $d$ begin
       insert into public.topic_suggestions (suggestion_id, title) values ('00000000-0000-4000-8000-000000000231', 'Gym');
       update public.unanswered_inquiries set suggestion_id = '00000000-0000-4000-8000-000000000231';
       perform set_config('request.jwt.claims','{"email":"admin@mail.com","role":"authenticated"}',true);
       perform public.admin_resolve_topic('00000000-0000-4000-8000-000000000231', '00000000-0000-4000-8000-0000000000f1');
     end $d$$s$);
select pg_temp.chk('topics: a closed topic cannot be closed again', 'authenticated', 'admin@mail.com',
  $s$select public.admin_resolve_topic('00000000-0000-4000-8000-000000000231')$s$, 'error', null, 'open topic',
  $s$insert into public.topic_suggestions (suggestion_id, title, resolved_at) values ('00000000-0000-4000-8000-000000000231', 'Gym', now())$s$);
select pg_temp.chk('topics: a Student cannot read them', 'authenticated', 'student@mail.com',
  $s$select * from public.admin_get_topic_suggestions()$s$, 'error', null, 'forbidden');
select pg_temp.chk('topics: a Student cannot close one', 'authenticated', 'student@mail.com',
  $s$select public.admin_resolve_topic('00000000-0000-4000-8000-000000000231')$s$, 'error', null, 'forbidden');
select pg_temp.chk('topics: an Admin cannot call the server save', 'authenticated', 'admin@mail.com',
  $s$select public.save_topic_suggestions('{}', '[]')$s$, 'error', null, 'permission denied');

-- ===================== 17. EXAM SECTION (migration 23) =====================
select pg_temp.chk('section: a Student saves and cleans it', 'authenticated', 'student@mail.com', 
  $s$select 1 from public.save_my_details(null, null, '  BSIT   2A ') d where d.exam_section = 'BSIT 2A'$s$, 'rows', 1);
select pg_temp.chk('section: blank text clears it', 'authenticated', 'student@mail.com', 
  $s$select 1 from public.save_my_details(null, null, ' ') d where d.exam_section is null$s$, 'rows', 1, null, 
  $s$insert into public.student_details (profile_id, exam_section) values ('00000000-0000-4000-8000-0000000000b1', 'BSIT 2A')$s$);
select pg_temp.chk('section: up to 80 characters', 'authenticated', 'student@mail.com', 
  $s$select public.save_my_details(null, null, repeat('a', 81))$s$, 'error', null, 'invalid_input');
select pg_temp.chk('section: an Admin cannot read it', 'authenticated', 'admin@mail.com', 
  $s$select exam_section from public.student_details$s$, 'rows', 0, null, 
  $s$insert into public.student_details (profile_id, exam_section) values ('00000000-0000-4000-8000-0000000000b1', 'BSIT 2A')$s$);

-- ===================== 18. ANNOUNCEMENTS (migration 24) =====================
select pg_temp.chk('announcements: a Visitor sees only the active one', 'anon', null, 
  $s$select * from public.get_active_announcements() where title = 'T41'$s$, 'rows', 1, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: a Visitor never sees a scheduled or ended one', 'anon', null, 
  $s$select * from public.get_active_announcements() where title <> 'T41'$s$, 'rows', 0, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: a Student sees only the active one', 'authenticated', 'student@mail.com', 
  $s$select * from public.get_active_announcements() where title = 'T41'$s$, 'rows', 1, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: a Student never sees a scheduled or ended one', 'authenticated', 'student@mail.com', 
  $s$select * from public.get_active_announcements() where title <> 'T41'$s$, 'rows', 0, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: the start is included and the end is not', 'anon', null, 
  $s$select 1 from (select array_agg(title::text) t from public.get_active_announcements()) x where x.t = array['T44']$s$, 'rows', 1, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000244', '00000000-0000-4000-8000-0000000000a1', 'T44', 'M', now() , now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000245', '00000000-0000-4000-8000-0000000000a1', 'T45', 'M', now() - interval '1 hour', now() )$s$);
select pg_temp.chk('announcements: a Visitor cannot read the table', 'anon', null, 
  $s$select * from public.announcements$s$, 'error', null, 'permission denied');
select pg_temp.chk('announcements: a Student reads no rows from the table', 'authenticated', 'student@mail.com', 
  $s$select * from public.announcements$s$, 'rows', 0, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: a Student cannot post', 'authenticated', 'student@mail.com', 
  $s$insert into public.announcements (title, message, starts_at, ends_at) values ('T', 'M', now(), now() + interval '1 day')$s$, 'error', null, 'row-level security|null value');
select pg_temp.chk('announcements: a Student cannot edit', 'authenticated', 'student@mail.com', 
  $s$update public.announcements set title = 'x'$s$, 'rows', 0, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: a Student cannot delete', 'authenticated', 'student@mail.com', 
  $s$delete from public.announcements$s$, 'rows', 0, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: a Student cannot end one', 'authenticated', 'student@mail.com', 
  $s$select public.admin_end_announcement('00000000-0000-4000-8000-000000000241')$s$, 'error', null, 'forbidden', 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: a Visitor cannot end one', 'anon', null, 
  $s$select public.admin_end_announcement('00000000-0000-4000-8000-000000000241')$s$, 'error', null, 'permission denied', 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: an Admin sees all of them', 'authenticated', 'admin@mail.com', 
  $s$select * from public.announcements$s$, 'rows', 3, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: an Admin posts, and is the creator', 'authenticated', 'admin@mail.com', 
  $s$insert into public.announcements (title, message, starts_at, ends_at) values ('T', 'M', now(), now() + interval '1 day') returning 1$s$, 'rows', 1);
select pg_temp.chk('announcements: the creator cannot be chosen', 'authenticated', 'admin@mail.com', 
  $s$insert into public.announcements (created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-0000000000a1', 'T', 'M', now(), now() + interval '1 day')$s$, 'error', null, 'permission denied');
select pg_temp.chk('announcements: an Admin edits one', 'authenticated', 'admin@mail.com', 
  $s$update public.announcements set title = 'New' where announcement_id = '00000000-0000-4000-8000-000000000241'$s$, 'rows', 1, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: an Admin deletes one', 'authenticated', 'admin@mail.com', 
  $s$delete from public.announcements where announcement_id = '00000000-0000-4000-8000-000000000242'$s$, 'rows', 1, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: title is required', 'authenticated', 'admin@mail.com', 
  $s$insert into public.announcements (title, message, starts_at, ends_at) values ('  ', 'M', now(), now() + interval '1 day')$s$, 'error', null, 'check constraint');
select pg_temp.chk('announcements: message is required', 'authenticated', 'admin@mail.com', 
  $s$insert into public.announcements (title, message, starts_at, ends_at) values ('T', '  ', now(), now() + interval '1 day')$s$, 'error', null, 'check constraint');
select pg_temp.chk('announcements: title up to 120 characters', 'authenticated', 'admin@mail.com', 
  $s$insert into public.announcements (title, message, starts_at, ends_at) values (repeat('a', 121), 'M', now(), now() + interval '1 day')$s$, 'error', null, 'too long');
select pg_temp.chk('announcements: message up to 1000 characters', 'authenticated', 'admin@mail.com', 
  $s$insert into public.announcements (title, message, starts_at, ends_at) values ('T', repeat('a', 1001), now(), now() + interval '1 day')$s$, 'error', null, 'too long');
select pg_temp.chk('announcements: the end must be later than the start', 'authenticated', 'admin@mail.com', 
  $s$insert into public.announcements (title, message, starts_at, ends_at) values ('T', 'M', now(), now() )$s$, 'error', null, 'announcements_period_check');
select pg_temp.chk('announcements: End now hides it at once', 'anon', null, 
  $s$select * from public.get_active_announcements()$s$, 'rows', 0, null, 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour');
     insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours');
     insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour');
     select set_config('request.jwt.claims', '{"email":"admin@mail.com","role":"authenticated"}', true);
     select public.admin_end_announcement('00000000-0000-4000-8000-000000000241')$s$);
select pg_temp.chk('announcements: End now refuses a scheduled one', 'authenticated', 'admin@mail.com', 
  $s$select public.admin_end_announcement('00000000-0000-4000-8000-000000000242')$s$, 'error', null, 'not_found', 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);
select pg_temp.chk('announcements: End now refuses an ended one', 'authenticated', 'admin@mail.com', 
  $s$select public.admin_end_announcement('00000000-0000-4000-8000-000000000243')$s$, 'error', null, 'not_found', 
  $s$insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000241', '00000000-0000-4000-8000-0000000000a1', 'T41', 'M', now() - interval '1 hour', now() + interval '1 hour'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000242', '00000000-0000-4000-8000-0000000000a1', 'T42', 'M', now() + interval '1 hour', now() + interval '2 hours'); insert into public.announcements (announcement_id, created_by_profile_id, title, message, starts_at, ends_at) values ('00000000-0000-4000-8000-000000000243', '00000000-0000-4000-8000-0000000000a1', 'T43', 'M', now() - interval '2 hours', now() - interval '1 hour')$s$);

-- ===================== 19. ADMIN SUMMARY (migration 25) =====================
select pg_temp.chk('summary: a Visitor cannot read it', 'anon', null,
  $s$select public.admin_get_summary()$s$, 'error', null, 'permission denied');
select pg_temp.chk('summary: a Student cannot read it', 'authenticated', 'student@mail.com',
  $s$select public.admin_get_summary()$s$, 'error', null, 'forbidden');
select pg_temp.chk('summary: days must be 1 or more', 'authenticated', 'admin@mail.com',
  $s$select public.admin_get_summary(0)$s$, 'error', null, 'invalid_input');
select pg_temp.chk('summary: days can be up to 366', 'authenticated', 'admin@mail.com',
  $s$select public.admin_get_summary(367)$s$, 'error', null, 'invalid_input');
select pg_temp.chk('summary: all time counts Student and Visitor questions', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary() -> 'total_questions' = '3'::jsonb$s$, 'rows', 1, null);
select pg_temp.chk('summary: all time counts the unanswered ones', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary() -> 'unanswered_questions' = '2'::jsonb$s$, 'rows', 1, null);
select pg_temp.chk('summary: 7 days start at midnight in the Philippines', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary(7) -> 'total_questions' = '1'::jsonb$s$, 'rows', 1, null,
  $s$delete from public.interaction_logs; insert into public.interaction_logs (question_text, answered, recorded_at) values ('in', false, (date_trunc('day', now() at time zone 'Asia/Manila') - interval '6 days') at time zone 'Asia/Manila'), ('out', false, (date_trunc('day', now() at time zone 'Asia/Manila') - interval '6 days') at time zone 'Asia/Manila' - interval '1 second')$s$);
select pg_temp.chk('summary: an empty period gives zeros and empty lists', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary(1) = '{"total_questions":0,"unanswered_questions":0,"helpful_count":0,"not_helpful_count":0,"top_topics":[],"not_helpful_answers":[]}'::jsonb$s$, 'rows', 1, null);
select pg_temp.chk('summary: counts a Helpful rating', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary() -> 'helpful_count' = '1'::jsonb$s$, 'rows', 1, null);
select pg_temp.chk('summary: lists a Not helpful answer with the Admin copy', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary() -> 'not_helpful_answers' = '[{"question_text":"What documents do I need for enrollment?","answer_text":"Kept copy"}]'::jsonb$s$, 'rows', 1, null,
  $s$update public.response_feedback set rating = 'down'; update public.interaction_logs set answer_text = 'Kept copy' where message_id = '00000000-0000-4000-8000-0000000000d1'$s$);
select pg_temp.chk('summary: never shows an answer the logs did not keep', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary() -> 'not_helpful_answers' = '[{"question_text":"What documents do I need for enrollment?","answer_text":null}]'::jsonb$s$, 'rows', 1, null,
  $s$update public.response_feedback set rating = 'down'$s$);
select pg_temp.chk('summary: a rating on a personal reply is left out', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary() -> 'not_helpful_count' = '0' and public.admin_get_summary() -> 'not_helpful_answers' = '[]'$s$, 'rows', 1, null,
  $s$update public.response_feedback set rating = 'down'; delete from public.interaction_logs where message_id = '00000000-0000-4000-8000-0000000000d1'$s$);
select pg_temp.chk('summary: a rating on a deleted reply is left out', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary() -> 'helpful_count' = '0'::jsonb$s$, 'rows', 1, null,
  $s$update public.messages set archived_at = now() where message_id in ('00000000-0000-4000-8000-0000000000d1', '00000000-0000-4000-8000-0000000000d2')$s$);
select pg_temp.chk('summary: topics use the first cited entry, most asked first', 'authenticated', 'admin@mail.com',
  $s$select 1 where public.admin_get_summary() -> 'top_topics' = '[{"category":"enrollment","count":2},{"category":"general","count":1}]'::jsonb$s$, 'rows', 1, null,
  $s$delete from public.reply_traces; insert into public.reply_traces (channel, method, answered, source_ids) values ('visitor', 'llm', true, array['00000000-0000-4000-8000-0000000000f1']::uuid[]), ('student', 'cache', true, array['00000000-0000-4000-8000-0000000000f1']::uuid[]), ('student', 'llm', true, array['00000000-0000-4000-8000-0000000000f2', '00000000-0000-4000-8000-0000000000f1']::uuid[]), ('visitor', 'llm', false, '{}'); update public.knowledge_entries set category = 'enrollment' where entry_id = '00000000-0000-4000-8000-0000000000f1'$s$);

-- ===================== 20. CHAT PRIVACY AND LIMITS (migration 26) =====================
-- newstudent@mail.com is made active here, so these are two real Students.
select pg_temp.chk('privacy: another active Student cannot read the conversation', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.conversations$s$, 'rows', 0, null,
  $s$update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);
select pg_temp.chk('privacy: another active Student cannot read the messages', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.messages$s$, 'rows', 0, null,
  $s$update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);
select pg_temp.chk('privacy: another active Student cannot read the history', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.get_my_messages()$s$, 'rows', 0, null,
  $s$update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);
select pg_temp.chk('privacy: another active Student cannot read the ratings', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.response_feedback$s$, 'rows', 0, null,
  $s$update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);
select pg_temp.chk('privacy: another active Student cannot read the profile', 'authenticated', 'newstudent@mail.com',
  $s$select * from public.profiles where email <> 'newstudent@mail.com'$s$, 'rows', 0, null,
  $s$update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);
select pg_temp.chk('privacy: another active Student cannot edit a message', 'authenticated', 'newstudent@mail.com',
  $s$select public.edit_my_message('00000000-0000-4000-8000-0000000000d1', 'x')$s$, 'error', null, 'not_found',
  $s$update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);
select pg_temp.chk('privacy: another active Student cannot delete a message', 'authenticated', 'newstudent@mail.com',
  $s$select public.archive_my_message('00000000-0000-4000-8000-0000000000d1')$s$, 'error', null, 'not_found',
  $s$update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);
select pg_temp.chk('privacy: another active Student cannot rate a reply', 'authenticated', 'newstudent@mail.com',
  $s$select public.submit_response_feedback('00000000-0000-4000-8000-0000000000d2', 'down')$s$, 'error', null, 'not_found',
  $s$update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);
select pg_temp.chk('privacy: an Admin cannot read ratings directly', 'authenticated', 'admin@mail.com',
  $s$select * from public.response_feedback$s$, 'rows', 0, null);
select pg_temp.chk('limits: a Visitor cannot write Visitor logs directly', 'anon', null,
  $s$select public.log_visitor_question('x', false)$s$, 'error', null, 'permission denied');
select pg_temp.chk('limits: a Student cannot write Visitor logs directly', 'authenticated', 'student@mail.com',
  $s$select public.log_visitor_question('x', false)$s$, 'error', null, 'permission denied');
select pg_temp.chk('limits: a Student can send the 20th message of a minute', 'authenticated', 'student@mail.com',
  $s$select public.send_student_message('hi')$s$, 'ok', null, null,
  $s$insert into public.messages (conversation_id, sender_type, content) select '00000000-0000-4000-8000-0000000000c1', 'student', 'm' from generate_series(1, 19)$s$);
select pg_temp.chk('limits: the 21st message of a minute is refused', 'authenticated', 'student@mail.com',
  $s$select public.send_student_message('hi')$s$, 'error', null, 'rate_limited',
  $s$insert into public.messages (conversation_id, sender_type, content) select '00000000-0000-4000-8000-0000000000c1', 'student', 'm' from generate_series(1, 20)$s$);
select pg_temp.chk('limits: one Student does not use up the limit of another', 'authenticated', 'newstudent@mail.com',
  $s$select public.send_student_message('hi')$s$, 'ok', null, null,
  $s$insert into public.messages (conversation_id, sender_type, content) select '00000000-0000-4000-8000-0000000000c1', 'student', 'm' from generate_series(1, 20); update public.profiles set account_status = 'active', activated_at = now() where email = 'newstudent@mail.com'$s$);

-- ===================== runner =====================
create function pg_temp.run_checks()
returns table (seq int, name text, result text, detail text)
language plpgsql as $$
declare
  c record;
  n bigint;
  v_err text;
  v_setup_err text;
  v_ran boolean;
  v_pass boolean;
  v_detail text;
  v_claims text;
begin
  for c in select * from pg_temp.checks order by checks.seq loop
    v_err := null; v_setup_err := null; v_ran := false; n := null;
    begin
      if c.setup is not null then
        execute c.setup;
      end if;

      v_claims := case
        when c.email is not null
          then json_build_object('role', c.run_as, 'email', c.email)::text
        else json_build_object('role', c.run_as)::text end;
      perform set_config('request.jwt.claims', v_claims, true);
      execute format('set local role %I', c.run_as);

      begin
        v_ran := true;
        execute c.sql;
        get diagnostics n = row_count;
      exception when others then
        v_err := sqlerrm;
      end;

      reset role;
      raise exception 'rollback_check';   -- undo everything this check did
    exception when others then
      if sqlerrm <> 'rollback_check' then
        v_setup_err := sqlerrm;
      end if;
    end;

    if not v_ran then
      v_pass := false;
      v_detail := 'setup failed: ' || coalesce(v_setup_err, '?');
    elsif c.expect = 'ok' then
      v_pass := v_err is null;
      v_detail := coalesce(v_err, 'succeeded');
    elsif c.expect = 'rows' then
      v_pass := v_err is null and n = c.expect_rows;
      v_detail := coalesce('error: ' || v_err, 'got ' || n || ' rows, expected ' || c.expect_rows);
    else
      v_pass := v_err is not null
                and (c.expect_msg is null or v_err ~* c.expect_msg);
      v_detail := coalesce(v_err, 'expected an error but the statement succeeded');
    end if;

    seq := c.seq; name := c.name;
    result := case when v_pass then 'PASS' else 'FAIL' end;
    detail := v_detail;
    return next;
  end loop;
end;
$$;

with r as (select * from pg_temp.run_checks())
select seq, name, result, detail from r
union all
select 9999, 'SUMMARY',
       case when count(*) filter (where result = 'FAIL') = 0 then 'ALL PASS' else 'FAILURES' end,
       count(*) filter (where result = 'PASS') || ' passed, '
         || count(*) filter (where result = 'FAIL') || ' failed, ' || count(*) || ' total'
from r
order by seq;
