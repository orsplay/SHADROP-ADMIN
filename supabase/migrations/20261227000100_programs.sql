begin;
set local lock_timeout='3s';
-- One unit = 1/3000 star. Carry sub-third credits between rewards.
alter table public.shadrop_players add column invite_code uuid not null unique default gen_random_uuid();
create table shadrop_internal.invites(
 guest bigint primary key references public.shadrop_players on delete cascade,
 host bigint not null references public.shadrop_players on delete cascade,
 claimed boolean not null default false, check(guest<>host)
);
create index invites_pending on shadrop_internal.invites(host) where not claimed;
create index stars_first_payment on shadrop_internal.star_orders(player,paid_at) where paid_at is not null;
create index gram_first_payment on shadrop_internal.gram_orders(uid,paid_at) where paid_at is not null;
create table shadrop_internal.play_days(
 player bigint references public.shadrop_players on delete cascade, day date,
 turnover bigint not null, net_loss bigint not null, taken bigint not null default 0,
 primary key(player,day)
);
create table shadrop_internal.reward_account(
 player bigint primary key references public.shadrop_players on delete cascade,
 remainder_units int not null default 0 check(remainder_units between 0 and 999),
 last_week date, locked int check(locked between 100 and 1000), unlock_at timestamptz,
 stake_key uuid not null default gen_random_uuid()
);
create index stakes_due on shadrop_internal.reward_account(unlock_at) where unlock_at is not null;
create table shadrop_internal.reward_log(
 id uuid primary key default gen_random_uuid(), player bigint not null, kind text not null,
 units bigint not null, paid_thirds bigint not null, created_at timestamptz not null default now()
);
revoke all on shadrop_internal.invites,shadrop_internal.reward_account,shadrop_internal.reward_log,shadrop_internal.play_days from public,anon,authenticated;

create function shadrop_internal.link_friend() returns trigger language plpgsql security definer set search_path='' as $$
declare ref text:=current_setting('shadrop.ref',true);
begin
 if ref ~ '^ref_[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' then
  insert into shadrop_internal.invites(guest,host)
  select new.telegram_id,telegram_id from public.shadrop_players where invite_code=substr(ref,5)::uuid and not blocked and telegram_id<>new.telegram_id;
 end if;
 return new;
end $$;
create trigger first_invite after insert on public.shadrop_players for each row execute function shadrop_internal.link_friend();

-- Snapshot the outcome at settlement, including prizes later sold or used.
create function shadrop_internal.record_play() returns trigger language plpgsql security definer set search_path='' as $$
declare cost3 bigint; prize3 bigint;
begin
 if tg_table_name='rounds' then
  cost3:=new.stake; prize3:=case when new.won then new.target else 0 end;
 else
  cost3:=new.cost;
  select sum(c.price::bigint*3) into prize3 from jsonb_array_elements(new.prizes) j
   join shadrop_internal.upgrade_catalog c on c.code=j->>'code'
   having count(*)=jsonb_array_length(new.prizes);
 end if;
 if cost3>0 and prize3 is not null then
  perform 1 from public.shadrop_players where telegram_id=new.player for update;
  insert into shadrop_internal.play_days as d(player,day,turnover,net_loss)
   values(new.player,(new.created_at at time zone 'UTC')::date,cost3,cost3-prize3)
   on conflict(player,day) do update set turnover=d.turnover+excluded.turnover,net_loss=d.net_loss+excluded.net_loss;
 end if;
 return new;
end $$;
create trigger on_upgrade after insert on shadrop_internal.rounds for each row execute function shadrop_internal.record_play();
create trigger on_case after insert on shadrop_internal.case_orders for each row execute function shadrop_internal.record_play();

create function shadrop_internal.post_reward(pid bigint,k text,u bigint,principal3 bigint default 0)
returns bigint language plpgsql security definer set search_path='' as $$
declare old_units int; paid bigint; rid uuid;
begin
 select remainder_units into strict old_units from shadrop_internal.reward_account where player=pid for update;
 paid:=principal3+(old_units+u)/1000;
 update shadrop_internal.reward_account set remainder_units=(old_units+u)%1000 where player=pid;
 insert into shadrop_internal.reward_log(player,kind,units,paid_thirds) values(pid,k,u,paid) returning id into rid;
 if paid<>0 then
  insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency) values(pid,'reward:'||rid,k,paid,'THIRD');
  update public.shadrop_players set balance_thirds=balance_thirds+paid where telegram_id=pid and balance_thirds+paid>=0;
  if not found then raise exception 'limit';end if;
 end if;
 return paid;
end $$;

create function shadrop_internal.release_stakes() returns void language plpgsql security definer set search_path='' as $$
declare a record;
begin
 for a in select r.* from shadrop_internal.reward_account r join public.shadrop_players p on p.telegram_id=r.player
  where r.unlock_at<=now() order by r.unlock_at limit 500 for update of p skip locked
 loop
  update shadrop_internal.reward_account set locked=null,unlock_at=null,stake_key=gen_random_uuid()
   where player=a.player and unlock_at<=now();
  if found then perform shadrop_internal.post_reward(a.player,'stake_return',a.locked*3,a.locked*3);end if;
 end loop;
end $$;

create function shadrop_internal.programs(pid bigint,cmd jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 today date:=(now() at time zone 'UTC')::date;
 wk date:=date_trunc('week',today::timestamp)::date;
 a shadrop_internal.reward_account; funds bigint; act text:=cmd->>'action';
 rake bigint; cash bigint:=0; friends bigint; ids bigint[]; qty int; u bigint:=0; paid bigint:=0;
begin
 select balance_thirds into funds from public.shadrop_players where telegram_id=pid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'closed';end if;
 insert into shadrop_internal.reward_account(player) values(pid) on conflict do nothing;
 select * into strict a from shadrop_internal.reward_account where player=pid for update;
 select coalesce(sum(least(15000,turnover)-taken),0) into rake from shadrop_internal.play_days
  where player=pid and taken<least(15000,turnover);
 if a.last_week is distinct from wk then
  select least(60000,greatest(0,coalesce(sum(net_loss),0)*20)) into cash from shadrop_internal.play_days
   where player=pid and day>=wk-7 and day<wk;
 end if;
 select coalesce(sum(least(15000,first_pay.stars::bigint*30)),0),array_agg(i.guest) into friends,ids
 from shadrop_internal.invites i join public.shadrop_players g on g.telegram_id=i.guest
 cross join lateral (
  select * from (
   select stars,paid_at,refunded_at is null and not coalesce(refund_review,false) valid,1 src,id::text ref
   from shadrop_internal.star_orders where player=i.guest and paid_at is not null
   union all select stars,paid_at,true,2,id::text from shadrop_internal.gram_orders where uid=i.guest and paid_at is not null
  ) t order by paid_at,src,ref limit 1
 ) first_pay where i.host=pid and not i.claimed and not g.blocked and first_pay.valid and first_pay.paid_at<=now()-interval '720 hours';
 if act='rakeback' and rake>0 then
  update shadrop_internal.play_days set taken=least(15000,turnover) where player=pid and taken<least(15000,turnover);
  u:=rake; rake:=0;
 elsif act='cashback' and cash>0 then
  update shadrop_internal.reward_account set last_week=wk where player=pid;
  u:=cash; cash:=0;
 elsif act='friends' and friends>0 then
  update shadrop_internal.invites set claimed=true where guest=any(ids) and host=pid;
  u:=friends; friends:=0;
 elsif act='stake_start' then
  if a.locked is not null or cmd->>'key' is distinct from a.stake_key::text or coalesce(cmd->>'stars','') !~ '^[0-9]{3,4}$' then raise exception 'limit';end if;
  qty:=(cmd->>'stars')::int;
  if qty not between 100 and 1000 or funds<qty*3 then raise exception 'limit';end if;
  update shadrop_internal.reward_account set locked=qty,unlock_at=now()+interval '168 hours' where player=pid;
  paid:=shadrop_internal.post_reward(pid,act,0,-3*qty);
 end if;
 if u>0 then paid:=shadrop_internal.post_reward(pid,act,u);end if;
 select * into strict a from shadrop_internal.reward_account where player=pid;
 return jsonb_build_object('rakeback',rake,'cashback',cash,'friends',friends,'carry',a.remainder_units,'locked',a.locked,
  'unlock',a.unlock_at,'key',a.stake_key,'claimed',u,'paid',paid,'funds',funds+paid);
end $$;
revoke all on function shadrop_internal.link_friend(),shadrop_internal.record_play(),shadrop_internal.post_reward(bigint,text,bigint,bigint),
 shadrop_internal.release_stakes(),shadrop_internal.programs(bigint,jsonb) from public,anon,authenticated,service_role;
grant execute on function shadrop_internal.programs(bigint,jsonb) to service_role;
do $$
declare src text:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
begin
 if position('perform public.shadrop_launch(' in src)=0 or position('if op in (''promo'',''claim_levels'') then' in src)=0 then raise exception 'unexpected handler';end if;
 src:=replace(src,'perform public.shadrop_launch(',$x$perform set_config('shadrop.ref',coalesce(identity_data->>'ref',''),true);
  perform public.shadrop_launch($x$);
 src:=replace(src,'if op in (''promo'',''claim_levels'') then',$x$if op in ('programs','rakeback','cashback','friends','stake_start') then
  return shadrop_internal.programs(tid,cmd);
 end if;
 if op in ('promo','claim_levels') then$x$);
 execute src;
end $$;
select cron.schedule('shadrop-release-stakes','* * * * *','select shadrop_internal.release_stakes()');

commit;
