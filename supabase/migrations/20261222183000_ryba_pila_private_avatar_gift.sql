create or replace function public.enforce_avatar_change_cooldown()
returns trigger
language plpgsql
set search_path to ''
as $function$
begin
  if new.avatar_type is distinct from old.avatar_type
     or new.avatar_value is distinct from old.avatar_value then
    if old.role is distinct from 'admin'
       and lower(btrim(coalesce(old.nickname, ''))) not in ('ари', 'ari', 'gros', 'рыба пила', 'рыба-пила')
       and old.avatar_changed_at is not null
       and now() < old.avatar_changed_at + interval '14 days' then
      raise exception 'Аватарку можно менять один раз в 14 дней.';
    end if;
    new.avatar_changed_at := now();
  end if;
  return new;
end;
$function$;

create or replace function public.galma_guard_ryba_pila_private_avatars()
returns trigger
language plpgsql
set search_path to ''
as $function$
begin
  if new.avatar_value in (
    '02_zhenskaya_ryba-pila_diva-compressed.webp',
    '04_zhenskaya_ryba-pila_rozovaya-compressed.webp',
    '06_zhenskaya_ryba-pila_svetskaya-compressed.webp',
    '08_zhenskaya_ryba-pila_leopard-compressed.webp',
    '10_zhenskaya_ryba-pila_milya-compressed.webp',
    '12_zhenskaya_ryba-pila_koroleva-compressed.webp'
  ) and lower(btrim(coalesce(new.nickname, ''))) not in ('рыба пила', 'рыба-пила') then
    raise exception 'Эта личная коллекция аватарок предназначена только для Рыбы-пилы.';
  end if;
  return new;
end;
$function$;

drop trigger if exists galma_guard_ryba_pila_private_avatars on public.profiles;
create trigger galma_guard_ryba_pila_private_avatars
before insert or update on public.profiles
for each row execute function public.galma_guard_ryba_pila_private_avatars();

create or replace function private.galma_claim_ryba_pila_welcome()
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_nick text;
  v_body jsonb;
  v_creator uuid;
begin
  if v_uid is null then return null; end if;
  select p.nickname into v_nick from public.profiles p where p.id = v_uid;
  if lower(pg_catalog.btrim(coalesce(v_nick, ''))) not in ('рыба пила', 'рыба-пила') then return null; end if;

  update private.galma_private_welcomes w
     set user_id = v_uid, seen_at = pg_catalog.now()
   where w.welcome_key = 'ryba_pila' and w.user_id is null and w.seen_at is null
  returning w.body into v_body;
  if v_body is null then return null; end if;

  select p.id into v_creator
    from public.profiles p
   where lower(pg_catalog.btrim(p.nickname)) in ('ари', 'ari') and p.role = 'admin'
   order by case when lower(pg_catalog.btrim(p.nickname)) = 'ари' then 0 else 1 end
   limit 1;
  if v_creator is null then raise exception 'Не найден администратор для оформления подарка.'; end if;

  insert into public.galma_player_card_gifts (player_key, player_nickname, gift, created_by)
  values (
    lower(pg_catalog.btrim(v_nick)), v_nick,
    jsonb_build_object(
      'kind', 'Памятный',
      'title', 'Личная коллекция аватарок',
      'reason', 'Шесть особенных портретов — личный подарок от Ари. Коллекция доступна только этому нику, а менять аватар можно без двухнедельного ожидания.',
      'from', 'Ари',
      'date', '22.12.2026',
      'previewImages', jsonb_build_array(
        'assets/02_zhenskaya_ryba-pila_diva-compressed.webp',
        'assets/04_zhenskaya_ryba-pila_rozovaya-compressed.webp',
        'assets/06_zhenskaya_ryba-pila_svetskaya-compressed.webp',
        'assets/08_zhenskaya_ryba-pila_leopard-compressed.webp'
      )
    ),
    v_creator
  );
  return v_body;
end;
$function$;

revoke all on function private.galma_claim_ryba_pila_welcome() from public, anon, authenticated;

create or replace function public.galma_claim_ryba_pila_welcome()
returns jsonb
language sql
security definer
set search_path to ''
as $function$
  select private.galma_claim_ryba_pila_welcome();
$function$;

revoke all on function public.galma_claim_ryba_pila_welcome() from public, anon;
grant execute on function public.galma_claim_ryba_pila_welcome() to authenticated;

insert into private.galma_private_welcomes (welcome_key, body)
values (
  'ryba_pila',
  jsonb_build_object(
    'title', 'Добро пожаловать, Рыба-пила! ❤️',
    'button', 'Войти в клуб',
    'footer', 'Буду рада встретиться за партией. Твоя Ари 🫶',
    'paragraphs', jsonb_build_array(
      'Очень рада, что ты заглянула в Гальму. Располагайся, знакомься с клубом и выбирай настроение на каждый день.',
      'Я приготовила для тебя личную коллекцию аватарок. Она будет доступна только твоему нику, а менять портреты можно когда угодно — без двухнедельного ожидания.',
      'Пусть здесь тебе будет уютно, весело и всегда найдётся повод сыграть ещё одну партию!'
    )
  )
)
on conflict (welcome_key) do nothing;
