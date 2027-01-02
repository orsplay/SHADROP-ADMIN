begin;
set local lock_timeout = '3s';

-- Publish the actual wallet credit only once. Returning the staked gift is not a second win.
create function shadrop_internal.rocket_live_win() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.shadrop_live_wins(won_at,player_name,avatar,game,amount_thirds)
  select clock_timestamp(),left(coalesce(nullif(trim(p.first_name),''),'Игрок'),32),
    case when p.photo_url ~ '^https://(t\.me|cdn[0-9]*\.(telegram\.org|telesco\.pe))/' then p.photo_url end,
    'rocket',new.credit
  from public.shadrop_players p where p.telegram_id=new.player and not p.blocked;

  if found then
    delete from public.shadrop_live_wins
    where id in (select id from public.shadrop_live_wins order by id desc offset 20);
  end if;
  return null;
exception when others then
  -- A feed error must not roll back a payout.
  raise warning 'Rocket LIVE publication failed (%)',sqlstate;
  return null;
end $$;
revoke all on function shadrop_internal.rocket_live_win() from public,anon,authenticated;

create trigger rocket_live_win after update of result on shadrop_internal.rocket_bets
for each row when (old.result is null and new.result in ('auto','manual') and new.credit>0)
execute function shadrop_internal.rocket_live_win();

-- Spectators follow the same clock as players. No client-supplied round or player IDs.
create or replace function public.shadrop_rocket_watch() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r shadrop_internal.rocket_rounds;
  ts timestamptz;
  participants bigint;
  bank bigint;
  recent jsonb;
  players jsonb;
begin
  if not exists (select 1 from public.shadrop_settings where maintenance is false) then
    return jsonb_build_object('error','closed');
  end if;
  r := shadrop_internal.rocket_current();
  ts := clock_timestamp();
  -- Same snapshot for the full bank and the first 60 visible player rows.
  with bets as (
    select b.player,b.placed,b.stake,b.gift,b.credit,b.paid_x,b.result,b.due,b.auto_x
    from shadrop_internal.rocket_bets b
    where b.rid=r.id and b.result is distinct from 'cancel'
  ), visible as (
    select left(coalesce(nullif(trim(p.first_name),''),'Игрок'),32) as name,
      case when p.photo_url ~ '^https://(t\.me|cdn[0-9]*\.(telegram\.org|telesco\.pe))/' then p.photo_url end as avatar,
      b.stake,b.gift->>'name' as gift,
      case when b.gift->>'image' like 'catalog_export/%' then b.gift->>'image' end as image,
      b.credit,
      coalesce(b.paid_x,case when b.due<=ts and (b.auto_x<r.stop_x or r.capped) then b.auto_x end) as paid,
      coalesce(b.result,case when b.due<=ts then
        case when b.auto_x<r.stop_x or r.capped then 'auto' else 'lost' end end) as result
    from bets b join public.shadrop_players p on p.telegram_id=b.player
    where not p.blocked order by b.placed,b.player limit 60
  )
  select count(*),coalesce(sum(stake),0),coalesce((select jsonb_agg(v) from visible v),'[]'::jsonb)
  into participants,bank,players from bets;
  select coalesce(jsonb_agg(h order by h.id desc),'[]'::jsonb) into recent from (
    select id,stop_x as x,capped from shadrop_internal.rocket_rounds
    where id<=r.id and stop_at<=ts order by id desc limit 24
  ) h;
  return jsonb_build_object(
    'rid',r.id,'now',floor(extract(epoch from ts)*1000),
    'start',floor(extract(epoch from r.starts)*1000),
    'finish',case when ts>=r.stop_at then floor(extract(epoch from r.stop_at)*1000) end,
    'count',participants,'bank',bank,'players',players,'history',recent
  );
end $$;
revoke all on function public.shadrop_rocket_watch() from public,anon,authenticated;
grant execute on function public.shadrop_rocket_watch() to anon;
notify pgrst,'reload schema';
commit;
