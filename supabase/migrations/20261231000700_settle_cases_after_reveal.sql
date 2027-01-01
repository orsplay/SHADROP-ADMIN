begin;
set local lock_timeout='3s';

-- Only new draws create a pending reward. Keep the gift details as they were at purchase.
create table shadrop_internal.pending_case_rewards (
 player bigint not null references public.shadrop_players(telegram_id),
 request uuid not null, slug text not null,
 cash_thirds int not null check(cash_thirds>=0 and cash_thirds%3=0),
 gifts jsonb not null check(jsonb_typeof(gifts)='array' and jsonb_array_length(gifts)<=10),
 release_at timestamptz not null default clock_timestamp()+interval '30 seconds',
 primary key(player,request,slug),
 check(cash_thirds>0 or jsonb_array_length(gifts)>0)
);
create index pending_case_release on shadrop_internal.pending_case_rewards(release_at);
revoke all on shadrop_internal.pending_case_rewards from public,anon,authenticated;

create or replace function shadrop_internal.open_cases(tid bigint, cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 rid uuid:=(cmd->>'request')::uuid; k text:=cmd->>'slug'; n int:=(cmd->>'quantity')::int;
 funds bigint; fee int; prev shadrop_internal.case_orders; prize shadrop_internal.upgrade_catalog;
 roll bigint; prizes jsonb:='[]'; gid text;
 quote jsonb; tickets int:=100000; picked text; credit int; cash int:=0; gifts jsonb:='[]';
begin
 if rid is null or k is null or n is null or n not between 1 and 10 then raise exception 'invalid';end if;
 select balance_thirds into funds from public.shadrop_players where telegram_id=tid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'locked';end if;
 select * into prev from shadrop_internal.case_orders where player=tid and request=rid;
 if found then
  if prev.slug<>k or prev.quantity<>n then raise exception 'invalid';end if;
  return jsonb_build_object('prizes',prev.prizes);
 end if;
 if left(k,6)='change' then
  select shadrop_internal.change_quote(k,rub::numeric) into quote from shadrop_internal.fx_quotes
    where rub>0 and rub_at>now()-interval '5 minutes';
  tickets:=3000000;
  fee:=(quote->>'thirds')::int*n;
  if fee is null or fee is distinct from (cmd->>'cost')::int then raise exception 'catalog';end if;
 else
  select min(p.cost)*n*3 into fee from shadrop_internal.case_prizes p
  join shadrop_internal.upgrade_catalog c on c.code=p.code and c.price=p.worth
  where p.slug=k having sum(weight)=100000 and min(p.cost)=max(p.cost);
  if fee is null or fee is distinct from (cmd->>'cost')::int then raise exception 'invalid';end if;
 end if;
 if funds<fee then raise exception 'funds';end if;
 update public.shadrop_players set balance_thirds=funds-fee where telegram_id=tid;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(tid,'case:'||tid||':'||rid,'stake',-fee,'THIRD');
 for i in 1..n loop
  loop
   roll:=('x'||left(replace(gen_random_uuid()::text,'-',''),8))::bit(32)::bigint;
   exit when roll<(4294967296::bigint/tickets)*tickets;
  end loop;
  if quote is not null then
   select code,worth into strict picked,credit from (
    select code,worth,slot,sum((quote->'weights'->>slot)::int) over(order by slot) cap
    from shadrop_internal.change_prizes where slug=k
   ) t where t.cap>roll%tickets order by t.slot limit 1;
   if left(picked,6)='stars_' then
    cash:=cash+credit*3;
    prizes:=prizes||jsonb_build_array(jsonb_build_object('code',picked,'stars',credit));
    continue;
   end if;
   select * into strict prize from shadrop_internal.upgrade_catalog where code=picked and price=credit;
  else
   select c.* into strict prize from (
    select code,slot,sum(weight) over(order by slot) cap from shadrop_internal.case_prizes where slug=k
   ) t join shadrop_internal.upgrade_catalog c using(code)
   where t.cap>roll%tickets order by t.slot limit 1;
  end if;
  gid:='case:'||tid||':'||rid||':'||i;
  gifts:=gifts||jsonb_build_object('gift_id',gid,'name',prize.name,'collection',prize.collection,
                                   'image',prize.image,'price',prize.price);
  prizes:=prizes||jsonb_build_array(jsonb_build_object('code',prize.code,'gift_id',gid));
 end loop;
 insert into shadrop_internal.pending_case_rewards(player,request,slug,cash_thirds,gifts)
 values(tid,rid,k,cash,gifts);
 insert into shadrop_internal.case_orders(player,request,slug,quantity,cost,prizes) values(tid,rid,k,n,fee,prizes);
 return jsonb_build_object('prizes',prizes);
end $$;

create or replace function shadrop_internal.free_case(pid bigint,cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 k text:=cmd->>'slug'; opening boolean:=cmd->>'action'='free_open';
 rid uuid:=(cmd->>'request')::uuid; now_at timestamptz; ready timestamptz;
 progress int:=0; picked text; prev shadrop_internal.free_claims;
 r shadrop_internal.free_rewards; c shadrop_internal.upgrade_catalog;
 prize jsonb; info jsonb; roll bigint; gid text; cash int:=0; gifts jsonb:='[]';
begin
 if k is null or k not in ('dailybox','friendsbox') or (opening and rid is null) then raise exception 'invalid';end if;
 perform 1 from public.shadrop_players where telegram_id=pid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings) then raise exception 'locked';end if;
 now_at:=clock_timestamp();
 select max(claimed_at)+interval '24 hours' into ready from shadrop_internal.free_claims where player=pid and slug=k and reset_at is null;
 if opening then
  select * into prev from shadrop_internal.free_claims where player=pid and request=rid;
  if found then
   if prev.slug<>k then raise exception 'invalid';end if;
   return jsonb_build_object('prizes',jsonb_build_array(prev.prize),'nextAt',ready);
  end if;
 end if;
 if ready>now_at then return jsonb_build_object('nextAt',ready);end if;
 if k='friendsbox' then
  select code into picked from shadrop_internal.friend_offers where player=pid;
 end if;
 if picked is null and (opening or k='friendsbox') then
  loop
   roll:=('x'||left(replace(gen_random_uuid()::text,'-',''),8))::bit(32)::bigint;
   exit when roll<4294000000;
  end loop;
  select code into strict picked from (
    select code,slot,sum(weight) over(order by slot) cap from shadrop_internal.free_rewards where slug=k
  ) t where cap>roll%1000000 order by slot limit 1;
  if k='friendsbox' then insert into shadrop_internal.friend_offers values(pid,picked);end if;
 end if;
 if k='friendsbox' then
  select count(*) into progress from (
   select distinct i.guest from shadrop_internal.invites i join public.shadrop_players p on p.telegram_id=i.guest
   where i.host=pid and i.guest<>pid and not p.blocked and i.tg_level>=2 and i.public_nft is not null
     and (i.premium or i.public_nft) and i.joined_at>=coalesce(ready,'-infinity'::timestamptz)
     and exists(select from shadrop_internal.free_claims f where f.player=i.guest and f.claimed_at>=i.joined_at
       and not exists(select from shadrop_internal.pending_case_rewards q
                      where q.player=f.player and q.request=f.request and q.slug=f.slug))
   limit 5
  ) valid;
 end if;
 info:=jsonb_build_object('friends',progress,'offer',picked,'available',k='dailybox' or progress=5);
 if k='friendsbox' then
  if cmd->>'reveal'='true' or opening then
   update shadrop_internal.friend_offers set revealed=true where player=pid and not revealed;
  end if;
  info:=info||jsonb_build_object('revealed',(select revealed from shadrop_internal.friend_offers where player=pid));
 end if;
 if not opening or (k='friendsbox' and progress<5) then return info;end if;
 select * into strict r from shadrop_internal.free_rewards where slug=k and code=picked;
 gid:='free:'||pid||':'||rid;
 prize:=jsonb_build_object('code',picked);
 if left(picked,6)='stars_' then
  cash:=r.worth*3;
 else
  select * into strict c from shadrop_internal.upgrade_catalog where code=picked and price=r.worth;
  gifts:=jsonb_build_array(jsonb_build_object('gift_id',gid,
    'name',case when k='friendsbox' then 'Любая модель' else c.name end,
    'collection',c.collection,'price',c.price,
    'image',case when k='friendsbox' then split_part(c.image,'/models/',1)||'/base.webp' else c.image end));
  prize:=prize||jsonb_build_object('gift_id',gid);
 end if;
 if k='friendsbox' then delete from shadrop_internal.friend_offers where player=pid;end if;
 insert into shadrop_internal.pending_case_rewards(player,request,slug,cash_thirds,gifts)
 values(pid,rid,k,cash,gifts);
 insert into shadrop_internal.free_claims(player,request,slug,prize) values(pid,rid,k,prize)
 returning claimed_at+interval '24 hours' into ready;
 return jsonb_build_object('prizes',jsonb_build_array(prize),'nextAt',ready);
end $$;

create or replace function shadrop_internal.reveal_case(tid bigint,rid uuid,k text)
returns void language plpgsql security definer set search_path='' as $$
declare results jsonb; pending shadrop_internal.pending_case_rewards;
begin
 -- Use the same lock order as open_cases and free_case, including the scheduled fallback.
 perform 1 from public.shadrop_players where telegram_id=tid for update;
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

 -- A missing row denotes a legacy order that was already paid at draw time.
 delete from shadrop_internal.pending_case_rewards where player=tid and request=rid and slug=k
 returning * into pending;
 if found then
  if pending.cash_thirds>0 then
   update public.shadrop_players set balance_thirds=balance_thirds+pending.cash_thirds where telegram_id=tid;
   if k='dailybox' then
    insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
    values(tid,'free:'||tid||':'||rid,'free_case',pending.cash_thirds/3,'XTR');
   else
    insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
    values(tid,'case_win:'||tid||':'||rid,'win',pending.cash_thirds,'THIRD');
   end if;
  end if;
  insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price)
  select tid,g.gift_id,g.name,g.collection,g.image,g.price
  from jsonb_to_recordset(pending.gifts) as g(gift_id text,name text,collection text,image text,price int);
 end if;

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

-- A retry also returns the latest wallet. Only the player's own saved result can be redeemed.
do $install$
declare
 src text:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
 marker text:=$body$perform shadrop_internal.reveal_case(tid,(cmd->>'request')::uuid,cmd->>'slug');
  return '{}'::jsonb;$body$;
begin
 if position(marker in src)=0 then raise exception 'Unexpected case reveal API';end if;
 execute replace(src,marker,$body$perform shadrop_internal.reveal_case(tid,(cmd->>'request')::uuid,cmd->>'slug');
  return public.shadrop_player_request(session_hash,'{"action":"state"}'::jsonb);$body$);
end $install$;

-- Finish interrupted openings even if the Mini App never reconnects.
create function shadrop_internal.finish_abandoned_cases() returns void
language plpgsql security definer set search_path='' as $$
declare q record;
begin
 for q in
  select r.player,r.request,r.slug from shadrop_internal.pending_case_rewards r
  join public.shadrop_players p on p.telegram_id=r.player
  where r.release_at<=now() order by r.release_at limit 200 for update of p skip locked
 loop
  begin
   perform shadrop_internal.reveal_case(q.player,q.request,q.slug);
  exception when others then
   raise warning 'Case % settlement failed (%)',q.request,sqlstate;
  end;
 end loop;
end $$;
revoke all on function shadrop_internal.finish_abandoned_cases() from public,anon,authenticated;
select cron.schedule('shadrop-finish-cases','10 seconds','select shadrop_internal.finish_abandoned_cases()');
commit;
