create or replace function public.galma_guard_ryba_pila_private_avatars()
returns trigger
language plpgsql
set search_path to ''
as $function$
begin
  if new.avatar_value in (
    '02_zhenskaya_ryba-pila_diva-compressed.webp',
    '04_zhenskaya_ryba-pila_rozovaya-compressed.webp',
    '05_muzhskaya_ryba-pila_khuligan-compressed.webp',
    '06_zhenskaya_ryba-pila_svetskaya-compressed.webp',
    '07_muzhskaya_ryba-pila_umnik-compressed.webp',
    '08_zhenskaya_ryba-pila_leopard-compressed.webp',
    '09_muzhskaya_ryba-pila_gonshchik-compressed.webp',
    '10_zhenskaya_ryba-pila_milya-compressed.webp',
    '11_muzhskaya_ryba-pila_panama_adidas-compressed.webp',
    '12_zhenskaya_ryba-pila_koroleva-compressed.webp',
    'IMG_2874 (фон удален)-compressed.webp',
    'IMG_2875 (фон удален)-compressed.webp'
  ) and lower(btrim(coalesce(new.nickname, ''))) not in ('рыба пила', 'рыба-пила') then
    raise exception 'Эта личная коллекция аватарок предназначена только для Рыбы-пилы.';
  end if;
  return new;
end;
$function$;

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
      'reason', 'Двенадцать особенных портретов — личный подарок от Ари. Коллекция доступна только этому нику, а менять аватар можно когда угодно — без двухнедельного ожидания.',
      'from', 'Ари',
      'date', '22.12.2026',
      'previewImages', jsonb_build_array(
        'assets/02_zhenskaya_ryba-pila_diva-compressed.webp',
        'assets/04_zhenskaya_ryba-pila_rozovaya-compressed.webp',
        'assets/05_muzhskaya_ryba-pila_khuligan-compressed.webp',
        'assets/06_zhenskaya_ryba-pila_svetskaya-compressed.webp',
        'assets/07_muzhskaya_ryba-pila_umnik-compressed.webp',
        'assets/08_zhenskaya_ryba-pila_leopard-compressed.webp',
        'assets/09_muzhskaya_ryba-pila_gonshchik-compressed.webp',
        'assets/10_zhenskaya_ryba-pila_milya-compressed.webp',
        'assets/11_muzhskaya_ryba-pila_panama_adidas-compressed.webp',
        'assets/12_zhenskaya_ryba-pila_koroleva-compressed.webp',
        'assets/IMG_2874 (фон удален)-compressed.webp',
        'assets/IMG_2875 (фон удален)-compressed.webp'
      )
    ),
    v_creator
  );
  return v_body;
end;
$function$;

update public.galma_player_card_gifts
   set gift = jsonb_set(
     jsonb_set(gift, '{reason}', to_jsonb('Двенадцать особенных портретов — личный подарок от Ари. Коллекция доступна только этому нику, а менять аватар можно когда угодно — без двухнедельного ожидания.'::text)),
     '{previewImages}', jsonb_build_array('assets/02_zhenskaya_ryba-pila_diva-compressed.webp',
        'assets/04_zhenskaya_ryba-pila_rozovaya-compressed.webp',
        'assets/05_muzhskaya_ryba-pila_khuligan-compressed.webp',
        'assets/06_zhenskaya_ryba-pila_svetskaya-compressed.webp',
        'assets/07_muzhskaya_ryba-pila_umnik-compressed.webp',
        'assets/08_zhenskaya_ryba-pila_leopard-compressed.webp',
        'assets/09_muzhskaya_ryba-pila_gonshchik-compressed.webp',
        'assets/10_zhenskaya_ryba-pila_milya-compressed.webp',
        'assets/11_muzhskaya_ryba-pila_panama_adidas-compressed.webp',
        'assets/12_zhenskaya_ryba-pila_koroleva-compressed.webp',
        'assets/IMG_2874 (фон удален)-compressed.webp',
        'assets/IMG_2875 (фон удален)-compressed.webp')
   )
 where lower(btrim(player_key)) in ('рыба пила', 'рыба-пила')
   and gift->>'title' = 'Личная коллекция аватарок';
