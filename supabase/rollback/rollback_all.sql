-- Rollback for ALL OASSIS migrations (development databases only).
-- Reverse order of the migrations. Deletes all data in these tables.
-- Also removes objects from the earlier prototype schema so a dev database can
-- be reset to a clean state before re-applying the migrations.

-- Earlier prototype trigger on auth.users (safe if it does not exist)
drop trigger if exists on_auth_user_created on auth.users;

-- Migration 26 (chat limits; its indexes go with their tables)

-- Migration 25 (Admin summary)
drop function if exists public.admin_get_summary(integer);

-- Migration 24 (announcements)
drop function if exists public.admin_end_announcement(uuid);
drop function if exists public.get_active_announcements();
drop table if exists public.announcements cascade;

-- Migration 23 (exam section; the column goes with its table)
drop function if exists public.save_my_details(text, text, text);

-- Migration 22 (student memory and suggested topics; columns go with their tables)
drop function if exists public.admin_resolve_topic(uuid, uuid);
drop function if exists public.admin_get_topic_suggestions();
drop function if exists public.save_topic_suggestions(uuid[], jsonb);
drop function if exists public.get_topic_candidates();
drop function if exists public.forget_deleted_message() cascade;
drop function if exists public.save_student_memories(uuid, jsonb);
drop function if exists public.delete_my_memories(uuid[]);
drop function if exists public.set_my_memory(boolean);
drop table if exists public.student_memories cascade;
drop table if exists public.topic_suggestions cascade;

-- Migration 21 (context logs; the columns go with their tables)
drop function if exists public.admin_get_log_items(uuid);
drop function if exists public.admin_search_logs(text, text, boolean, timestamptz, timestamptz, integer, timestamptz, uuid);
drop function if exists public.save_context_logs(uuid, uuid, jsonb);
drop function if exists public.claim_quiet_conversation(interval);
drop function if exists public.log_student_question(uuid, boolean, text);

-- Migration 20 (student IDs and import; the column goes with its table)
drop function if exists public.admin_import_students(jsonb);
drop function if exists public.admin_check_students(jsonb);
drop function if exists public.admin_list_students(text, integer);

-- Migration 19 (student details, private images, reset codes)
drop function if exists public.save_my_details(text, text);
drop table if exists public.student_details cascade;
drop function if exists public.reserve_image(uuid, uuid, integer, boolean);
drop function if exists public.admin_issue_activation_code(text, boolean);

-- Migration 18 (private messages; the functions it redefined are dropped below)
drop function if exists public.log_student_question(uuid, boolean);

-- Migration 17 (entry images; R2 objects are not deleted)
drop function if exists public.unused_images();
drop function if exists public.reserve_image(uuid, uuid, integer);
drop table if exists public.knowledge_images cascade;

-- Migration 16 (entry on/off; the functions it redefined are dropped below)
alter table if exists public.knowledge_entries drop column if exists is_enabled;

-- Migration 15 (stored file cleanup)
drop policy if exists knowledge_files_admin_delete on storage.objects;
drop policy if exists knowledge_files_admin_select on storage.objects;

-- Migration 14 (large documents; its columns go with the table)
drop policy if exists knowledge_files_admin_insert on storage.objects;

-- Migration 13 (documents, retrieval, cache, traces; the column goes with its table)
drop function if exists public.knowledge_version();
drop function if exists public.match_knowledge(text, extensions.vector, integer);
drop function if exists public.entries_needing_embedding(integer);
drop table if exists public.reply_traces         cascade;
drop table if exists public.response_cache       cascade;
drop table if exists public.knowledge_embeddings cascade;
alter table if exists public.knowledge_entries drop column if exists source_document_id;
drop table if exists public.knowledge_documents  cascade;
-- The knowledge-files bucket and the vector extension are left in place.

-- Migration 12 (activation codes)
drop function if exists public.complete_activation(text);
drop function if exists public.activation_code_matches(text, text);
drop function if exists public.admin_list_students();
drop function if exists public.admin_issue_activation_code(text);
drop table if exists public.activation_codes cascade;

-- Migration 11 (entry details and inquiry resolution; columns go with the tables)
drop function if exists public.admin_resolve_inquiry(uuid, uuid);

-- Migration 10 (service functions)
drop function if exists public.record_unanswered_for_message(uuid);
drop function if exists public.record_oassis_response(uuid, text);
drop function if exists public.admin_get_unanswered_inquiries(integer, timestamptz);
drop function if exists public.admin_get_interaction_logs(integer, timestamptz);
drop function if exists public.log_visitor_question(text, boolean);
drop function if exists public.get_published_knowledge(text, integer);
drop function if exists public.submit_response_feedback(uuid, text);
drop function if exists public.archive_my_message(uuid);
drop function if exists public.edit_my_message(uuid, text);
drop function if exists public.get_my_messages(integer, timestamptz, uuid);
drop function if exists public.send_student_message(text);
drop function if exists public.get_or_create_my_conversation();
drop function if exists public.activate_my_account();
drop function if exists public.get_my_profile();
drop function if exists public.close_idle_chat_sessions(interval, uuid);
drop function if exists public.extract_session_keywords(uuid, timestamptz);

-- Migrations 8 .. 1 (tables, reverse order; policies and triggers go with them)
drop table if exists public.chat_messages        cascade;  -- earlier prototype table
drop table if exists public.chat_sessions        cascade;
drop table if exists public.interaction_logs     cascade;
drop table if exists public.unanswered_inquiries cascade;
drop table if exists public.knowledge_entries    cascade;
drop table if exists public.response_feedback    cascade;
drop table if exists public.messages             cascade;
drop table if exists public.conversations        cascade;
drop table if exists public.profiles             cascade;

-- Trigger helpers and access helpers (migration 9)
drop function if exists public.touch_updated_at();
drop function if exists public.stamp_entry_approval();
drop function if exists public.enforce_entry_creator_is_admin();
drop function if exists public.enforce_feedback_targets_oassis_message();
drop function if exists public.stamp_message_edit();
drop function if exists public.enforce_conversation_owner_is_student();
drop function if exists public.is_admin();
drop function if exists public.current_student_profile_id();
drop function if exists public.current_profile_id();

-- Earlier prototype function (safe if it does not exist)
drop function if exists public.handle_new_user();
