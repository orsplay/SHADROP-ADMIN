begin;
set local lock_timeout='3s';

-- Older orders must never be republished. Only new results wait for the reveal.
alter table shadrop_internal.case_orders add column announced boolean not null default true;
alter table shadrop_internal.case_orders alter column announced set default false;
alter table shadrop_internal.free_claims add column announced boolean not null default true;
alter table shadrop_internal.free_claims alter column announced set default false;
alter table public.shadrop_live_wins add column case_slug text;

create function shadrop_internal.reveal_case(tid bigint,rid uuid,k text)
returns void language plpgsql security definer set search_path='' as $$
declare results jsonb;
begin
 -- Claim the saved result atomically, including all prizes from a multi-open.
 if k in ('dailybox','friendsbox') then
  update shadrop_internal.free_claims set announced=true
   where player=tid and request=rid and slug=k and not announced
   returning jsonb_build_array(prize) into results;
 else
  update shadrop_internal.case_orders set announced=true
   where player=tid and request=rid and slug=k and not announced
   returning prizes into results;
 end if;
 if not found then return;end if;

 insert into public.shadrop_live_wins(won_at,player_name,avatar,game,case_slug,image,amount_thirds)
 select clock_timestamp(),left(coalesce(nullif(trim(p.first_name),''),'Игрок'),32),
   case when p.photo_url ~ '^https://(t\.me|cdn[0-9]*\.(telegram\.org|telesco\.pe))/' then p.photo_url end,
   'case',k,c.image,case when left(w.code,6)='stars_' then coalesce(w.stars,f.worth)*3 end
 from public.shadrop_players p
 cross join jsonb_to_recordset(results) as w(code text,stars bigint)
 left join shadrop_internal.upgrade_catalog c on c.code=w.code
 left join shadrop_internal.free_rewards f on f.slug=k and f.code=w.code
 where p.telegram_id=tid and not p.blocked and (c.image is not null or left(w.code,6)='stars_');

 delete from public.shadrop_live_wins where id in (select id from public.shadrop_live_wins order by id desc offset 20);
end $$;
revoke all on function shadrop_internal.reveal_case(bigint,uuid,text) from public,anon,authenticated;
grant execute on function shadrop_internal.reveal_case(bigint,uuid,text) to service_role;

-- Leave settlement, odds, history and the upgrade reveal unchanged.
do $install$
declare src text; marker text:=' if op=''reveal_win'' then'; line text;
begin
 src:=pg_get_functiondef('shadrop_internal.open_cases(bigint,jsonb)'::regprocedure);
 foreach line in array array[
  'perform shadrop_internal.live_win(tid,clock_timestamp(),null,credit*3);',
  'perform shadrop_internal.live_win(tid,clock_timestamp(),prize.code,prize.price*3);',
  'delete from public.shadrop_live_wins where id in (select id from public.shadrop_live_wins order by id desc offset 20);'
 ] loop
  if position(line in src)=0 then raise exception 'Unexpected open_cases definition';end if;
  src:=replace(src,line,'');
 end loop;
 if position('live_win' in src)>0 then raise exception 'Unexpected live publisher';end if;
 execute src;

 src:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
 if position(marker in src)=0 or position('reveal_case' in src)>0 then raise exception 'Unexpected player API';end if;
 execute replace(src,marker,$body$
 if op='reveal_case' then
  perform shadrop_internal.reveal_case(tid,(cmd->>'request')::uuid,cmd->>'slug');
  return '{}'::jsonb;
 end if;
$body$||marker);
end $install$;
commit;
