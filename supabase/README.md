# OASSIS Backend (Supabase / PostgreSQL)

Owner: Naval (Database and Backend) · Branch: `naval-supabase-backend`
Source of truth: the approved ERD and `OASSIS Data Dictionary`. Every table and
column below matches the dictionary; anything added on top (defaults, triggers,
indexes, extra checks) is additive and listed under "Decisions".

## Layout

```
supabase/
  migrations/      26 ordered SQL files (apply in filename order)
  rollback/        rollback_all.sql (reverse order, dev only)
  seed.sql         development data for every role
  tests/           access_checks.sql (298 PASS/FAIL checks, self-cleaning)
  all_in_one_dev_setup.sql   generated: rollback + migrations + seed
docs/backend_service_contracts.md   what other members call
env.example.json                    variable names only (no secrets)
```

## Migration order

| # | File | Creates |
|---|------|---------|
| 1 | `..._profiles.sql` | `profiles` |
| 2 | `..._conversations.sql` | `conversations` (one per Student) |
| 3 | `..._messages.sql` | `messages` (soft delete via `archived_at`) |
| 4 | `..._response_feedback.sql` | `response_feedback` |
| 5 | `..._knowledge_entries.sql` | `knowledge_entries` |
| 6 | `..._unanswered_inquiries.sql` | `unanswered_inquiries` |
| 7 | `..._interaction_logs.sql` | `interaction_logs` |
| 8 | `..._chat_sessions.sql` | `chat_sessions` |
| 9 | `..._access_rules.sql` | identity helpers, Row Level Security, grants |
| 10 | `..._service_functions.sql` | the callable backend functions |
| 11 | `..._entry_details_and_resolution.sql` | entry `category`, `office`, `valid_until`, approval stamp; inquiry `resolved_at` / `resolved_entry_id`; `admin_resolve_inquiry` |
| 12 | `..._activation_codes.sql` | `activation_codes` (hash only); `admin_issue_activation_code`, `admin_list_students`; server-only `activation_code_matches`, `complete_activation`; revokes `activate_my_account` from `authenticated` |
| 13 | `..._documents_retrieval_cache.sql` | pgvector; `knowledge_documents` (+ `knowledge_entries.source_document_id`, `knowledge-files` bucket); `knowledge_embeddings`; `response_cache`; `reply_traces`; server-only `entries_needing_embedding`, `match_knowledge`, `knowledge_version` |
| 14 | `..._large_documents.sql` | files up to 20 MB uploaded straight to `knowledge-files` (Admin insert policy); `knowledge_documents.total_parts`, `parts_done`, `gemini_file` for reading in parts |
| 15 | `..._document_file_cleanup.sql` | Admin select/delete on `knowledge-files`, so deleting a file record also removes the stored original |
| 16 | `..._entry_on_off.sql` | `knowledge_entries.is_enabled`: Admins turn an entry, or every entry from one file, off without unpublishing it. Retrieval, embeddings and the cache version skip entries that are off |
| 17 | `..._entry_images.sql` | `knowledge_images` (every object in the R2 bucket and its size); `image_id` on `knowledge_entries` and `messages`; server-only `reserve_image` (refuses uploads past 9 GB in total) and `unused_images` |
| 18 | `..._private_messages.sql` | `send_student_message` no longer logs the message; server-only `log_student_question` logs it after `chat-reply` knows it is an ordinary question, so venting and crisis messages never reach the Admin. Session keywords come only from logged messages |
| 19 | `..._student_details.sql` | `student_details` (optional nickname, about me and photo; read only by that Student and the server) and `save_my_details`; `knowledge_images.is_private`; `admin_issue_activation_code` can issue a one-day password reset code for an active Student |
| 20 | `..._student_import.sql` | `profiles.student_id` (unique, Students only); `admin_check_students` previews a list and `admin_import_students` adds it and issues codes, 50 at a time; `admin_list_students` takes a search and a limit |
| 21 | `..._context_logs.sql` | Deleting a message also hides the OASSIS reply. `chat_sessions` holds context logs (title, summary, keywords) and `interaction_logs` gets `session_id`, `answer_text` and `answered`. `build-logs` writes them through `claim_quiet_conversation` and `save_context_logs`; Admins use `admin_search_logs` and `admin_get_log_items`. Removes the one-hour procedure |
| 22 | `..._memory_and_topics.sql` | `student_memories` (what OASSIS remembers; read only by that Student and the server, up to 20, deleted with the message it came from) and `student_details.memory_on`. `topic_suggestions` groups unanswered questions that one entry could answer. It holds no answer: an Admin writes the entry, then `admin_resolve_topic` closes the topic |
| 23 | `..._exam_section.sql` | `student_details.exam_section` (optional, read only by that Student and the server); `save_my_details` takes it as an optional third argument |
| 24 | `..._announcements.sql` | `announcements` (Admins only); `get_active_announcements` for everyone; `admin_end_announcement` |
| 25 | `..._admin_summary.sql` | `admin_get_summary`: question totals, ratings, topics and answers marked Not helpful, for 1 to 366 days or all time |
| 26 | `..._chat_limits.sql` | indexes on `message_id` in `interaction_logs` and `unanswered_inquiries`; `log_visitor_question` is server-only; `send_student_message` refuses more than 20 messages a minute (`PT429 rate_limited`) |

## Environment variable names (values never go in Git)

| Name | Used by | Notes |
|------|---------|-------|
| `SUPABASE_URL` | Flutter app | project URL |
| `SUPABASE_ANON_KEY` | Flutter app | publishable key; safe in the app |
| `SUPABASE_SERVICE_ROLE_KEY` | server-side only (Edge Function / cron) | **never** in the app or Git |
| `SUPABASE_DB_URL` | optional, for `psql` | contains the DB password |

The app reads the first two with `--dart-define-from-file=env.json`.
`env.json` is git-ignored; copy `env.example.json` and fill it in.

## Set up a clean development database

### Option A: Supabase SQL Editor (no tools needed)

1. Supabase Dashboard → SQL Editor → new query.
2. Paste the contents of `supabase/all_in_one_dev_setup.sql` and click **Run**.
   The editor warns the query is destructive; that is expected (it resets the
   OASSIS tables). It is **safe to re-run** but wipes data each time.
3. Open a new query, paste `supabase/tests/access_checks.sql`, click **Run**.
   The last row must read `ALL PASS`.

Prefer step-by-step? Run `migrations/*.sql` one by one in order, then `seed.sql`.

### Option B: psql / Supabase CLI

```bash
psql "$SUPABASE_DB_URL" -f supabase/rollback/rollback_all.sql   # optional reset
for f in supabase/migrations/*.sql; do psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f "$f"; done
psql "$SUPABASE_DB_URL" -f supabase/seed.sql                    # seed command
psql "$SUPABASE_DB_URL" -f supabase/tests/access_checks.sql     # access checks
```

## Required Supabase Auth settings

The access rules map an auth account to a profile **by email**, so:

1. **Authentication → Sign In / Providers → Email:** turn **off**
   "Allow new users to sign up". Accounts are provisioned, not self-registered.
   (With open sign-up, someone could register a Student's email.)
2. Keep **Confirm email** on for any user you create outside the dashboard.
3. Leave **Anonymous sign-ins off.** Visitors use the anon key with no sign-in
   and have no profile.
4. To sign in as a seeded user, create an Auth user with the same email
   (Dashboard → Authentication → Users → Add user, tick *Auto Confirm User*):
   `admin@mail.com`, `student@mail.com`, `newstudent@mail.com`.

## Rollback approach

`rollback/rollback_all.sql` drops functions, tables, and helpers in reverse
migration order (and removes the earlier prototype schema and its `auth.users`
trigger). It is for **development databases only**; it deletes all OASSIS data.
Auth users are never touched. After production data exists, replace it with
forward-only corrective migrations.

## Seed data (`seed.sql`)

Re-runnable. Provides: one **provisioned** Student, one **active** Student, one
Admin; **published**, **pending_approval**, and **draft** knowledge entries;
Student messages, OASSIS responses, one feedback record; a Student-originated
and a Visitor-originated unanswered inquiry; Student and Visitor logs; a context
log with two questions.

## Test results (item 15)

`tests/access_checks.sql` covers: unique conversation, feedback uniqueness and
target validation, role limits, nullable Visitor `message_id`, soft archive,
published-only retrieval, context logs after 10 quiet minutes, and access-denied cases for
Student, Admin, Visitor, disabled and provisioned accounts.

* **Migration 11 (2026-12-06):** its 11 new checks were run on Oassis-1 inside a
  rolled-back transaction and pass (two differ only because live data is not
  the seed). The full 123-check suite has not been rerun on a clean database.
* **Migration 12 (2026-12-06):** its 14 new checks plus the 2 updated
  `activate_my_account` checks were run on Oassis-1 inside a rolled-back
  transaction and pass. The other row-count checks that fail there do so only
  because live data is not the seed. The full 137-check suite has not been
  rerun on a clean database.
* **Migration 13 (2026-12-06):** its 12 new checks were run on Oassis-1 inside
  a rolled-back transaction and pass. The live chatbot passes 10/10 cases in
  `evals/cases.json` (`node supabase/evals/run_evals.mjs`; the questions are
  logged as Visitor questions).
* **Migration 18 (2026-12-07):** its 7 new checks and the 4 send and idle-session
  checks it affects were run on Oassis-1 inside a rolled-back transaction and
  pass. The live chatbot passes 19/19 cases in `evals/cases.json` with prompt
  2.1. The full 167-check suite has not been rerun on a clean database.
* **Migration 19 (2026-12-07):** sections 8, 11 and 13 (37 checks) were run on
  Oassis-1 inside a rolled-back transaction and pass. The live chatbot passes
  19/19 cases with prompt 2.2, as a Visitor. Saving a profile and photo as a
  signed-in Student has not been tested on Oassis-1. The full 182-check suite
  has not been rerun on a clean database.
* **Migration 20 (2026-12-07):** sections 8, 13 and 14 (41 checks) were run on Oassis-1
  inside a rolled-back transaction and pass. Checking 10,000 rows took 0.3 s
  and importing 50 took 1 s. The full 194-check suite has not been rerun on a
  clean database.
* **Applied to Oassis-1 (2026-12-09):** migrations 23 to 26 in one transaction, after a rolled-back
  rehearsal, then `chat-reply` version 19. Message and student detail counts did not change.
  Visitor chat answers. The suite was not run there, and Student exam lookup still needs a live try.
* **Migration 26 (2026-12-09):** the full suite, 298/298, passes on a clean local in-memory
  Postgres, with the same clock problem on some runs. It includes checks that one active
  Student cannot read or change the chat of another.
* **Migration 25 (2026-12-09):** the full suite, 284/284, passes on a clean local in-memory
  Postgres, except for the clock problem described under migrations 23 and 24. The Summary
  screen was tried in a browser against the local mock.
* **Migrations 23 and 24 (2026-12-09):** the full suite, 270/270, passes on a clean local
  in-memory Postgres (setup run twice, rollback included). Posting, the banner in Visitor
  and Student chat, and End now were tried in a browser against a local mock that runs this
  SQL.
  On some runs `memory: only the 20 newest are kept` (migration 22) fails with 19 rows:
  the in-memory clock has only millisecond steps, so saved times tie. Run it again.
* **Migration 22 (2026-12-08):** the full suite, 241/241, passes on a clean local
  in-memory Postgres (setup run twice, rollback included). It was also applied on
  top of migration 21 with older data. Applied to the live project (Oassis-1) the same
  day with `chat-reply` and `build-logs`; row counts did not change and Visitors are
  denied. Memory and topic grouping still need a live try as Student and Admin.
* **Migration 21 (2026-12-08):** the full suite, 216/216, passes on a clean local
  PostgreSQL (PGlite) with the Supabase roles, `auth` and `storage` emulated.
  The setup was run twice (rollback included), and migration 21 was also applied
  over a database with the older data. Applied to Oassis-1 the same day; the suite was not run there.
* **Verified here (migrations 1-10):** 112/112 pass on PostgreSQL 16 with Supabase's
  `anon` / `authenticated` / `service_role` roles and `auth.jwt()` emulated.
  The suite was mutation-checked (deliberately broken rules make it fail), and
  the upgrade path (prototype schema → rollback → migrations → seed → checks)
  and a repeat run both pass.
* **Still to do before merge:** run Option A or B on the team's real Supabase
  development project and give the Project Lead the SUMMARY row. I could not
  run it against a real Supabase project from where I worked.

## Decisions and known limitations

* **Auth link.** `profiles` has no auth-user column (dictionary has none), so the
  mapping is by lower-cased email. Requires the Auth settings above.
* **Writes go through functions.** Students never write tables directly; they
  call the functions in `docs/backend_service_contracts.md`. Admins write
  `knowledge_entries` directly (column-limited, RLS-checked).
* **OASSIS replies are server-side.** `record_oassis_response` and
  `record_unanswered_for_message` are `service_role` only. An Edge Function that
  calls them is **not** part of this branch.
* **Visitor questions** are logged only by `chat-reply`, which answers at most 20 a
  minute for all Visitors together. One person who floods it can block the others.
* **Profile provisioning and disabling** are done with the service role or the
  dashboard; the dictionary defines no Admin account-management operation.
* **Context logs** have no scheduler. `build-logs` runs when an Admin opens Logs
  and after each Student reply, and takes conversations quiet for 10 minutes.
  Until then, and if Gemini fails, each question is listed on its own.
* **Delete is a soft delete.** The message and its reply are hidden from the
  Student and the AI; the rows stay, and so does the Admin copy of a logged question.
* **Answers in the logs** are kept only for campus replies, and only when every
  earlier message the AI saw was logged too. The nickname is replaced.
* **Status mapping for the UI.** Old `needsVerification` ↔ `pending_approval`;
  new Admin entries may also be `draft`. The Admin lists return
  `source` ('student'/'visitor') and `student_email`; the old `questioner` and
  free-text `role` fields do not exist in the dictionary.
* **Additive decisions:** lower-case email check, message length limits (4000
  chars, 2000 for Visitor questions), history/log indexes, `updated_at` /
  `started_at` / `last_activity_at` defaults, creator defaults to the signed-in
  Admin, audit logs have no UPDATE/DELETE grant for any user role.

## Checklist status

| # | Item | Status |
|---|------|--------|
| 1 | Secrets out of Git, names documented | Done (`env.json` ignored, `env.example.json`, table above) |
| 2 | Ordered migration plan | Done (10 files; order matches the assignment) |
| 3 | `profiles` | Done |
| 4 | `conversations`, one per Student, Student-only | Done (UNIQUE + trigger) |
| 5 | `messages` | Done |
| 6 | `response_feedback` | Done (UNIQUE + OASSIS-target trigger) |
| 7 | `knowledge_entries`, published-only retrieval | Done |
| 8 | Inquiries and logs, nullable `message_id` | Done |
| 9 | `chat_sessions`, context logs after 10 quiet minutes | Done (not a user use case) |
| 10 | Seed data for each role | Done |
| 11 | Least-privilege rules | Done (RLS + column grants) |
| 12 | Service contracts | Done (`docs/backend_service_contracts.md`) |
| 13 | Test queries | Done (298 checks) |
| 14 | Backend README | Done (this file) |
| 15 | Clean-DB run with results | Verified on emulated Postgres; **run on the real dev project and report** |
