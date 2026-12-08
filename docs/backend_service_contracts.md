# OASSIS Backend Service Contracts

How other members call the backend. All calls use the Supabase client, which
sends the signed-in user's token (or the anon key for Visitors). **No direct
database edits are needed.**

```dart
final supabase = Supabase.instance.client;
final msg = await supabase.rpc('send_student_message', params: {'p_content': 'Hello'});
```

## Conventions

* **Errors.** Failures throw a `PostgrestException`; match on `code`/`message`:

  | `code` | `message` starts with | Meaning |
  |--------|----------------------|---------|
  | `42501` | `forbidden`, or `permission denied` | not signed in, wrong role, inactive account, or function not allowed for this role |
  | `P0002` | `not_found` | row does not exist **or is not yours** (never reveals which) |
  | `22023` | `invalid_input: ...` | bad parameter (blank/over-long text, bad rating) |

* **Identity.** Roles come from `profiles` (email match). Only `active`
  accounts have access. Visitors have no profile.
* **Timestamps** are UTC ISO-8601. Row fields use the data-dictionary names.
* **Pagination** is keyset (stable under new messages); see `get_my_messages`.

## Account

| Operation | Call | Who | Returns |
|-----------|------|-----|---------|
| Activate account | `functions.invoke('activate-student', body: {email, code, password})` | anyone (anon key) holding an Admin-issued code | `{ok: true}`: the Auth account now has `password` and the profile is `active`; then sign in. A wrong, used or expired code, or an email with no pending activation, gives HTTP 400 `invalid_activation`; a password outside 8-72 characters gives 400 `weak_password` |
| Who am I | `rpc('get_my_profile')` | active Student/Admin | own `profiles` row: `profile_id, email, student_id, role, account_status, activated_at, created_at`. `forbidden` if inactive/disabled |

**Login flow:** `auth.signInWithPassword` → `get_my_profile` → route by
`role` (`student` / `admin`). Sign out with `auth.signOut()`.

**Activation flow (migration 12):** an Admin enters the Student email in
`admin_issue_activation_code` and gives the code to the Student. The Student
enters email, code and a new password on Activate account; the app calls
`activate-student`, then signs in. Signing in never activates an account:
`activate_my_account` is no longer callable from the app.

**Forgot password (migration 19):** an Admin issues a reset code
(`p_reset: true`) and the Student uses it in the same activation form. The old
password works until then. The app then signs out the Student's other devices.

**Change password:** the app signs in again with the current password, calls
`auth.updateUser` with the new one, then signs out other devices.

## Student profile (role `student`, active)

Everything is optional. Admins cannot read it.

| Operation | Call | Returns / rules |
|-----------|------|-----------------|
| Read my profile | `from('student_details').select().maybeSingle()` | `nickname, about_me, photo_id`, or null if never saved |
| Save my profile | `rpc('save_my_details', {p_nickname, p_about_me})` | `student_details` row. Up to 40 and 300 characters; blank clears the field. `chat-reply` sends both to Gemini with each message |
| Read my memories | `from('student_memories').select('memory_id, content')` | what OASSIS remembers about the caller. `student_details.memory_on` says if it is on; no row means on |
| Delete memories | `rpc('delete_my_memories', {p_memory_ids})` | number deleted, for good. Ids of other Students are ignored |
| Turn memory on or off | `rpc('set_my_memory', {p_on})` | off keeps the list, but `chat-reply` stops using it and adding to it |
| Set my photo | `functions.invoke('entry-image', queryParameters: {'photo': 'me'}, body: bytes)` | WebP or JPEG, up to 300 KB (the app shrinks it first). Replaces the old one. Never sent to Gemini |
| Read or remove my photo | the same call with method `GET` or `DELETE` | `GET` returns the bytes, 404 if there is none. A profile photo cannot be opened by its id |

## Student chat (role `student`, active)

| Operation | Call and params | Returns | Notes |
|-----------|-----------------|---------|-------|
| Get/create conversation | `rpc('get_or_create_my_conversation')` | `conversations` row | creates the one allowed conversation on first use |
| Send message | `rpc('send_student_message', {p_content})` | the new `messages` row | content 1–4000 chars. `PT429 rate_limited` after 20 messages in a minute. Does **not** log the question; `chat-reply` does that after it knows the message is not personal. |
| Load history | `rpc('get_my_messages', {p_limit?, p_before_sent_at?, p_before_message_id?})` | list of `messages`, **newest first** | see pagination below |
| Edit own message | `rpc('edit_my_message', {p_message_id, p_content})` | updated `messages` row (`edited_at` set) | Student messages only, not archived. OASSIS messages → `not_found` |
| Delete (archive) own message | `rpc('archive_my_message', {p_message_id})` | `messages` row with `archived_at` set | soft delete; the message and the OASSIS reply right after it are hidden from history, not removed. The Admin log keeps its copy. Memories that came from the message are deleted |
| Rate an OASSIS response | `rpc('submit_response_feedback', {p_response_message_id, p_rating})` | `response_feedback` row | `p_rating` = `'up'` or `'down'`. Calling again changes the rating (one record per response). Rating a Student message → `invalid_input` |

**Pagination (history).** `p_limit` default 30, clamped to 1–100.
First page: no cursor. Next (older) page: pass the `sent_at` and `message_id`
of the **last item** of the previous page:

```dart
final page = await supabase.rpc('get_my_messages', params: {
  'p_limit': 30,
  'p_before_sent_at': last['sent_at'],
  'p_before_message_id': last['message_id'],
});
// An empty list means there is no older history. Reverse for display.
```

Message fields: `message_id, conversation_id, sender_type ('student'|'oassis'),
content, sent_at, edited_at, archived_at`.

## Knowledge retrieval (Visitor, Student, Admin)

| Operation | Call | Returns |
|-----------|------|---------|
| Published knowledge | `rpc('get_published_knowledge', {p_search?, p_limit?})` | `entry_id, title, content, category, office, updated_at`; **published, unexpired entries only** (`valid_until` null or today or later); `p_search` is a case-insensitive substring match on title/content; `p_limit` default 20, max 100 |

## Announcements (Visitor, Student, Admin)

| Operation | Call | Returns / rules |
|-----------|------|-----------------|
| Active announcements | `rpc('get_active_announcements')` | `announcement_id, title, message, starts_at, ends_at`, newest start first, up to 20. The start is included, the end is not. Never returns who posted it |

## Admin (role `admin`, active)

| Operation | Call | Returns / rules |
|-----------|------|-----------------|
| List all entries | `from('knowledge_entries').select()` | all statuses |
| Create entry | `from('knowledge_entries').insert({'title','content','publication_status','category','office','valid_until'})` | `publication_status`: `draft` (default), `pending_approval`, `published`. `category`: `enrollment`, `registrar`, `fees`, `schedules`, `offices`, `student_services`, `events`, `general` (default). `office` and `valid_until` (date) are optional. Creator is set to the signed-in Admin automatically; publishing sets `approved_by_profile_id` and `approved_at` |
| Update entry | `from('knowledge_entries').update({...}).eq('entry_id', id)` | only `title`, `content`, `publication_status`, `category`, `office`, `valid_until`, `is_enabled`, `image_id` are writable; the approval stamp is set by the database |
| Delete entry | `from('knowledge_entries').delete().eq('entry_id', id)` | |
| Turn entry on/off | `from('knowledge_entries').update({'is_enabled': false}).eq('entry_id', id)` | an entry that is off keeps its status but OASSIS does not use it |
| Turn a file's entries on/off | `from('knowledge_entries').update({'is_enabled': false}).eq('source_document_id', documentId)` | every entry made from that official file |
| Upload an entry image | `functions.invoke('entry-image', body: bytes)` | WebP or JPEG, up to 1 MB (the app shrinks it first). Returns `{image_id}`; save it on the entry as `image_id`. `507 storage_full` when all images together would pass 9 GB. Images no entry uses are deleted at the next upload. Deploy this function with `--no-verify-jwt`; secrets `R2_ACCOUNT_ID`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` |
| Show an entry image | `GET /functions/v1/entry-image?id=<image_id>` | no sign-in; redirects to a signed R2 link valid for one hour. Student replies carry `image_id` on the message row, Visitor replies in the `chat-reply` response |
| Search the logs | `rpc('admin_search_logs', {p_search?, p_source?, p_unanswered?, p_from?, p_to?, p_limit?, p_before?, p_before_id?})` | one row per topic: `id, title, summary, keywords, started_at, ended_at, source ('student'\|'visitor'), student_id, student_email, question_count, unanswered_count`; newest first; limit default 30, max 100. Search covers questions, title, summary, keywords, student ID and email. Next page: the last row's `ended_at` and `id`. Visitor questions are single and anonymous |
| Open a log | `rpc('admin_get_log_items', {p_id})` | `question_text, answer_text, answered, recorded_at`, oldest first. `answer_text` is null when the reply was not kept |
| Build new logs | `functions.invoke('build-logs')` | `{built}`: how many logs are new or updated. Groups the logged questions of conversations quiet for 10 minutes by topic, up to 5 conversations a call. The app calls it when Logs opens; `chat-reply` calls it with the service key |
| Interaction logs (old) | `rpc('admin_get_interaction_logs', {p_limit?, p_before_recorded_at?})` | single questions, newest first. Kept for older app versions |
| Unanswered inquiries | `rpc('admin_get_unanswered_inquiries', {p_limit?, p_before_recorded_at?})` | `inquiry_id, inquiry_text, recorded_at, source, student_email, message_id`; **open (unresolved) inquiries only** |
| Resolve inquiry | `rpc('admin_resolve_inquiry', {p_inquiry_id, p_entry_id?})` | marks an open inquiry resolved, optionally linked to the entry that answers it; `not_found` if already resolved or the entry does not exist |
| Suggested topics | `rpc('admin_get_topic_suggestions')` | open topics: `suggestion_id, title, question_count, last_asked_at, questions [{inquiry_id, question}]`, most asked first |
| Find new topics | `functions.invoke('build-logs', body: {topics: true})` | `{topics}`: how many are new or have more questions. Calls Gemini only when there is a new unanswered question. Writes no answers |
| Close a topic | `rpc('admin_resolve_topic', {p_suggestion_id, p_entry_id?})` | with an entry: answered; without: dismissed. Its open questions close too |
| Issue activation code | `rpc('admin_issue_activation_code', {p_email, p_reset?})` | one row `email, code, expires_at`. Creates a `provisioned` Student profile if the email is new. `code` is `XXXX-XXXX`, valid 7 days, shown only here (the database keeps a bcrypt hash). Issuing again replaces the old code. `invalid_input` for a bad email or an account that is already active or not a Student. With `p_reset: true` it is a password reset code: active Students only, valid 1 day |
| Upload an official file | `storage.from('knowledge-files').uploadBinary(path, bytes)`, then `functions.invoke('ingest-document', body: {file_name, storage_path})` | PDF, DOCX, CSV, TXT or MD, up to 20 MB. Tables in DOCX and CSV files keep their rows and columns; save an Excel sheet as CSV first. Returns `{document}` with `status = 'processing'` at once. OASSIS reads the file once, in parts (15 PDF pages, about 40,000 characters of text or about 12,000 characters of CSV each), and saves **draft** entries with `source_document_id`; then `status` becomes `ready` or `failed` (with `error_message`). 403 for non-Admins; 409 if the path was already used |
| List files | `from('knowledge_documents').select()` | `document_id, file_name, mime_type, status, entry_count, parts_done, total_parts, error_message, uploaded_at, processed_at` |
| Delete a file | `from('knowledge_documents').delete().eq('document_id', id)` | also deletes every entry made from it (published ones too). Then remove the original with `storage.from('knowledge-files').remove([storage_path])` |
| Reply traces | `from('reply_traces').select()` | `method` (`llm`, `cache`, `rate_limited`, `error`), `answered`, `retrieved_ids`, `source_ids`, `model`, `latency_ms`, tokens. No question text or identity |
| List students | `rpc('admin_list_students', {p_search?, p_limit?})` | `profile_id, email, account_status, activated_at, created_at, code_expires_at, student_id`; not-yet-activated first. `p_search` matches part of the email or student ID; `p_limit` default 100, max 200 |
| Check a student list | `rpc('admin_check_students', {p_rows})` | changes nothing. `p_rows` is `[{student_id, email}]`, up to 10,000. Returns a JSON list in the same order: `student_id, email, status, note`. `status`: `new` or `no_code` (gets a code), `has_code` (importing replaces a code that works), `update` (only the student ID is saved), `active` or `duplicate` (nothing to do), `error` (see `note`) |
| Import students | `rpc('admin_import_students', {p_rows})` | up to 50 rows per call. Returns the same list plus `code` and `expires_at` (7 days) for rows that get a code. Codes are shown only here. Rows with a problem are skipped. The app reads the CSV on the device and sends only the two fields |
| Summary | `rpc('admin_get_summary', {p_days?})` | one JSON object: `total_questions`, `unanswered_questions`, `helpful_count`, `not_helpful_count`, `top_topics [{category, count}]` (up to 5), `not_helpful_answers [{question_text, answer_text}]` (20 newest). `p_days` is 1 to 366, includes today and starts at 00:00 Philippine time; leave it out for all time. Totals come from the logs: Students and Visitors, never personal messages. `unanswered_questions` includes ones an Admin resolved later. Ratings count only for logged questions and replies that are not deleted. `answer_text` is the copy in the logs, or null if it was not kept. `top_topics` counts replies by the category of the first entry they cite, so unanswered questions are not in it |
| List announcements | `from('announcements').select('announcement_id, title, message, starts_at, ends_at')` | scheduled, active and ended |
| Post or edit an announcement | `from('announcements').insert({'title','message','starts_at','ends_at'})`, or `.update({...}).eq('announcement_id', id)` | only these four fields are writable; the creator is the signed-in Admin. Title 1-120 characters, message 1-1000. Send times in UTC. Blank text or an end that is not after the start gives `23514`; text that is too long gives `22001` |
| End an announcement now | `rpc('admin_end_announcement', {p_announcement_id})` | the row, with `ends_at` set to the server time. `not_found` unless it is active |
| Delete an announcement | `from('announcements').delete().eq('announcement_id', id)` | |

Logs are **read-only audit data**: no Admin or Student can edit or delete them.
Admins cannot read Student conversations or messages. Personal messages
(venting, crisis) are never logged, for Students or Visitors.

## Visitor (no sign-in, anon key)

| Operation | Call | Returns / rules |
|-----------|------|-----------------|
| Read knowledge | `get_published_knowledge` (above) | |

## Server-side only (`service_role`; e.g. an Edge Function)

Never call these from the Flutter app; the service-role key must stay on the server.

| Operation | Call | Returns |
|-----------|------|---------|
| Save an OASSIS answer | `record_oassis_response(p_conversation_id, p_content)` | `messages` row (`sender_type = 'oassis'`); updates conversation/session activity |
| Log a Visitor question | `log_visitor_question(p_question, p_answered)` | nothing. 1-2000 characters. Writes an `interaction_logs` row with `message_id = NULL` and, if `p_answered` is `false`, an `unanswered_inquiries` row. Only `chat-reply` calls it; the public key cannot (migration 26) |
| Log a Student question | `log_student_question(p_message_id, p_answered, p_answer = null)` | nothing (idempotent). Writes the `interaction_logs` row with the answer Admins may see and, if `p_answered` is `false`, the unanswered inquiry. Never call it for a personal message (venting or a crisis): Admins must not see those |
| Record the fallback | `record_unanswered_for_message(p_message_id)` | `inquiry_id` (idempotent); `not_found` unless it is a Student message |
| Check an activation code | `activation_code_matches(p_email, p_code)` | boolean; ignores case and the dash; needs a `provisioned` or `active` Student and an unexpired code |
| Complete activation | `complete_activation(p_email)` | `profiles` row (now `active`); deletes the code. `not_found` if there is no open code |
| Entries to embed | `entries_needing_embedding(p_limit = 50)` | published, unexpired entries with no or an outdated embedding (`chat-reply` embeds them with `gemini-embedding-001`, 768 dims, into `knowledge_embeddings`) |
| Hybrid retrieval | `match_knowledge(p_query, p_embedding = null, p_limit = 12)` | published, unexpired entries ranked by vector similarity and keyword match (any word), fused with Reciprocal Rank Fusion |
| Knowledge version | `knowledge_version()` | hash of the published set and today's date; `chat-reply` keys `response_cache` on it plus the prompt version |
| Take a quiet conversation | `claim_quiet_conversation(p_idle = '10 minutes')` | `{conversation_id, previous, logs: [{log_id, question, answer}]}` or null. Reserved for 10 minutes |
| Save its logs | `save_context_logs(p_conversation_id, p_previous_id, p_contexts)` | number saved. `p_contexts`: `[{title, summary, keywords, log_ids, continues}]`; `continues` updates `p_previous_id` |
| Save memories | `save_student_memories(p_message_id, p_items)` | nothing. `p_items`: `[{text, replaces}]`. The Student is the owner of the message; skipped when memory is off or the message is deleted |
| Questions to group | `get_topic_candidates()` | `{topics, questions}`, or null when no question is new |
| Save topics | `save_topic_suggestions(p_checked_ids, p_topics)` | number saved. `p_topics`: `[{suggestion_id, title, inquiry_ids}]`; a new topic needs two questions |

**Typical chat turn:** the app calls `send_student_message` → a server
function finds an answer in `get_published_knowledge` → saves it with
`record_oassis_response` (or, if none is found, saves a fallback reply), and calls
`log_student_question` unless the message is personal → the app reloads with `get_my_messages`.
