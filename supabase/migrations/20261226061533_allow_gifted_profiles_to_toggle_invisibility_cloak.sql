grant update (invisibility_cloak) on table public.profiles to authenticated;

create or replace function public.galma_guard_invisibility_cloak_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.invisibility_cloak is distinct from old.invisibility_cloak
     and new.invisibility_cloak is true
     and lower(btrim(coalesce(old.nickname, ''))) not in
       ('анастасия а', 'ари', 'ari', 'морти', 'morty') then
    raise exception 'Invisibility cloak is a private gift and is not available for this profile'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists galma_guard_invisibility_cloak_update on public.profiles;
create trigger galma_guard_invisibility_cloak_update
before update of invisibility_cloak on public.profiles
for each row
execute function public.galma_guard_invisibility_cloak_update();
