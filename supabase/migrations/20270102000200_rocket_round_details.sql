begin;
set local lock_timeout='3s';

-- Only the completed rounds in the public multiplier strip are addressable.
create function public.shadrop_rocket_round(round_id bigint, skip_rows integer default 0)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  r shadrop_internal.rocket_rounds;
  ts timestamptz:=statement_timestamp();
  participants bigint;
  bank bigint;
  players jsonb;
begin
  if not exists(select from public.shadrop_settings where maintenance is false) then
    return jsonb_build_object('error','closed');
  end if;
  select h.* into r from (
    select * from shadrop_internal.rocket_rounds where stop_at<=ts order by id desc limit 24
  ) h where h.id=round_id;
  if not found then return jsonb_build_object('error','expired'); end if;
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
    where not p.blocked order by b.placed,b.player limit 31 offset greatest(0,skip_rows)
  )
  select count(*),coalesce(sum(stake),0),coalesce((select jsonb_agg(v) from visible v),'[]'::jsonb)
  into participants,bank,players from bets;
  return jsonb_build_object('count',participants,'bank',bank,'players',players);
end $$;
revoke all on function public.shadrop_rocket_round(bigint,integer) from public,anon,authenticated;
grant execute on function public.shadrop_rocket_round(bigint,integer) to anon;

-- Use the authenticated player already resolved by shadrop_player_request.
do $install$
declare
  src text:=pg_get_functiondef('shadrop_internal.rocket_request(bigint,jsonb)'::regprocedure);
  anchor text:='if op=''history'' then';
begin
  if array_length(string_to_array(src,anchor),1)<>2 or position('op=''stats''' in src)>0 then
    raise exception 'Unexpected Rocket request handler';
  end if;
  execute replace(src,anchor,$stats$if op='stats' then
   -- Credit excludes the returned item. A winning gift only earns its cash difference.
   return (select jsonb_build_object(
     'games',count(*),
     'wins',count(paid_x),
     'best',max(paid_x),
     'net',coalesce(sum(credit-case when gift is not null and paid_x is not null then 0 else stake end),0)
   ) from shadrop_internal.rocket_bets
   where player=pid and result in ('auto','manual','lost'));
 end if;
 $stats$||anchor);
end $install$;
notify pgrst,'reload schema';
commit;
