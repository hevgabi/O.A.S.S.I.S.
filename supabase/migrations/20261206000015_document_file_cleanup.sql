-- Migration 15: Admins remove an uploaded original when they delete its
-- knowledge_documents record, so the bucket does not keep orphaned files.

create policy knowledge_files_admin_select on storage.objects
  for select to authenticated
  using (bucket_id = 'knowledge-files' and public.is_admin());

create policy knowledge_files_admin_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'knowledge-files' and public.is_admin());
