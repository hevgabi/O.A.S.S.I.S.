-- C3.3: Link rated OASSIS responses to Admin interaction logs.

alter table public.interaction_logs
add column if not exists response_message_id uuid
references public.messages(message_id)
on delete set null;

create index if not exists
  interaction_logs_response_message_id_idx
on public.interaction_logs(response_message_id);