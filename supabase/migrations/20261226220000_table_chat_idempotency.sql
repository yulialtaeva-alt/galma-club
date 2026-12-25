alter table public.galma_table_messages
  add column if not exists client_message_id uuid;

create unique index if not exists galma_table_messages_client_message_uidx
  on public.galma_table_messages (table_id, author_id, client_message_id)
  where client_message_id is not null;
