create unique index if not exists galma_bot_table_invites_one_pending_per_inviter
  on public.galma_bot_table_invites(inviter_id) where status = 'pending';
create unique index if not exists galma_bot_table_invites_one_pending_per_invitee
  on public.galma_bot_table_invites(invitee_id) where status = 'pending';

create or replace function private.galma_casper_send_table_invite(p_table_id uuid, p_invitee_id uuid)
returns public.galma_bot_table_invites language plpgsql security definer set search_path to ''
as $function$
declare v_uid uuid := auth.uid(); v_table public.galma_tables; v_invite public.galma_bot_table_invites;
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_invitee_id is null or p_invitee_id=v_uid then raise exception 'Invalid invitee'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text,0));
  update public.galma_bot_table_invites set status='expired',responded_at=clock_timestamp()
   where status='pending' and expires_at<=clock_timestamp();
  if exists(select 1 from public.galma_bot_table_invites i where i.inviter_id=v_uid and i.status='pending') then
    raise exception 'You already have a pending invitation';
  end if;
  if exists(select 1 from public.galma_bot_table_invites i where i.invitee_id=p_invitee_id and i.status='pending') then
    raise exception 'Player already has a pending invitation';
  end if;
  select * into v_table from public.galma_tables where id=p_table_id for update;
  if not found or v_table.status<>'waiting' then raise exception 'Your table is not waiting'; end if;
  if v_table.wait_expires_at is not null and v_table.wait_expires_at<=clock_timestamp() then raise exception 'Your table has expired'; end if;
  if v_uid not in (v_table.player1_id,v_table.player2_id) then raise exception 'Only a seated host can invite'; end if;
  if (v_table.player1_id is null) = (v_table.player2_id is null) then raise exception 'Table must have exactly one seated host'; end if;
  if v_table.settings ? 'league_challenge_id' or v_table.settings ? 'raut_id' or v_table.settings ? 'gambit_id' then raise exception 'Invites from this table are not available'; end if;
  if not exists(select 1 from public.profiles p where p.id=p_invitee_id and coalesce(p.invisibility_cloak,false)=false) then raise exception 'Player is not publicly available'; end if;
  if not exists(select 1 from public.galma_bot_presence p where p.player_id=p_invitee_id and p.last_seen_at>clock_timestamp()-interval '45 seconds') then raise exception 'Player is no longer playing with Casper'; end if;
  if exists(select 1 from public.galma_tables t where t.status<>'closed' and (t.player1_id=p_invitee_id or t.player2_id=p_invitee_id or p_invitee_id=any(t.spectators))) then raise exception 'Player is already at another table'; end if;
  insert into public.galma_bot_table_invites(table_id,inviter_id,invitee_id,status,created_at,expires_at)
  values(p_table_id,v_uid,p_invitee_id,'pending',clock_timestamp(),clock_timestamp()+interval '20 seconds') returning * into v_invite;
  return v_invite;
end; $function$;

create or replace function private.galma_cancel_casper_invites_on_table_change()
returns trigger language plpgsql security definer set search_path to ''
as $function$
begin
  update public.galma_bot_table_invites i set status='cancelled',responded_at=clock_timestamp()
   where i.table_id=new.id and i.status='pending'
     and (new.status<>'waiting' or (i.inviter_id is distinct from new.player1_id and i.inviter_id is distinct from new.player2_id));
  return new;
end; $function$;
drop trigger if exists galma_cancel_casper_invites_on_table_change on public.galma_tables;
create trigger galma_cancel_casper_invites_on_table_change
after update of status,player1_id,player2_id on public.galma_tables
for each row execute function private.galma_cancel_casper_invites_on_table_change();