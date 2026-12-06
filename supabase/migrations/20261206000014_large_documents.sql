-- Migration 14: large official files (up to 20 MB)
-- The app uploads the file straight to the knowledge-files bucket; the
-- ingest-document Edge Function then reads it in parts (15 PDF pages or one
-- block of text at a time) and records progress here.

alter table public.knowledge_documents
  add column total_parts integer,
  add column parts_done  integer not null default 0,
  add column gemini_file text;

comment on column public.knowledge_documents.total_parts is
  'Number of parts the file is read in. NULL until counted.';
comment on column public.knowledge_documents.gemini_file is
  'Temporary Gemini File API name while a PDF is being read. Server-side use.';

update storage.buckets set file_size_limit = 20971520 where id = 'knowledge-files';

-- Admins upload originals directly; nobody else can write or read them.
create policy knowledge_files_admin_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'knowledge-files' and public.is_admin());
