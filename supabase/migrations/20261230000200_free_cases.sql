begin;
set local lock_timeout='3s';
alter table shadrop_internal.invites add column public_nft boolean;
alter table shadrop_internal.invites alter column public_nft set default
  coalesce(nullif(current_setting('shadrop.public_nft',true),'')::boolean,false);

create table shadrop_internal.free_rewards(
 slug text not null,slot int not null,code text not null,worth int not null check(worth>0),
 weight integer not null check(weight>0),primary key(slug,slot),unique(slug,code)
);
create table shadrop_internal.free_claims(
 player bigint not null,request uuid not null,slug text not null,prize jsonb not null,
 claimed_at timestamptz not null default clock_timestamp(), primary key(player,request)
);
create index free_claim_time on shadrop_internal.free_claims(player,slug,claimed_at desc);
create table shadrop_internal.friend_offers(player bigint primary key,code text not null);
revoke all on shadrop_internal.free_rewards,shadrop_internal.free_claims,shadrop_internal.friend_offers from public,anon,authenticated;
insert into shadrop_internal.free_rewards values

('dailybox',0,'stars_1',1,700000),
('dailybox',1,'stars_2',2,180000),
('dailybox',2,'stars_3',3,80000),
('dailybox',3,'stars_5',5,30000),
('dailybox',4,'stars_10',10,8000),
('dailybox',5,'base_5170233102089322756',15,700),
('dailybox',6,'base_5170250947678437525',25,400),
('dailybox',7,'base_5168103777563050263',25,400),
('dailybox',8,'base_5170144170496491616',50,250),
('dailybox',9,'base_5170690322832818290',100,150),
('dailybox',10,'nft_5898012527257715797_5215419044261303613',413,25),
('dailybox',11,'nft_5898012527257715797_5220060624008024803',413,25),
('dailybox',12,'nft_5999277561060787166_5407119983190771543',413,25),
('dailybox',13,'nft_5832644211639321671_5231043117376900268',414,25),
('friendsbox',0,'nft_5898012527257715797_5215419044261303613',413,200000),
('friendsbox',1,'nft_5898012527257715797_5220060624008024803',413,200000),
('friendsbox',2,'nft_5999277561060787166_5407119983190771543',413,200000),
('friendsbox',3,'nft_5832644211639321671_5231043117376900268',414,200000),
('friendsbox',4,'nft_5832644211639321671_5276016974063770668',414,200000);

do $$
begin
 if exists(select from shadrop_internal.free_rewards group by slug having sum(weight)<>1000000)
 or exists(select from shadrop_internal.free_rewards r left join shadrop_internal.upgrade_catalog c using(code)
   where left(r.code,6)<>'stars_' and c.price is distinct from r.worth)
 then raise exception 'invalid free rewards'; end if;
end $$;

create function shadrop_internal.free_case(pid bigint,cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 k text:=cmd->>'slug'; opening boolean:=cmd->>'action'='free_open';
 rid uuid:=(cmd->>'request')::uuid; now_at timestamptz; ready timestamptz;
 progress int:=0; picked text; prev shadrop_internal.free_claims;
 r shadrop_internal.free_rewards; c shadrop_internal.upgrade_catalog;
 prize jsonb; info jsonb; roll bigint; gid text;
begin
 if k is null or k not in ('dailybox','friendsbox') or (opening and rid is null) then raise exception 'invalid';end if;
 perform 1 from public.shadrop_players where telegram_id=pid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings) then raise exception 'locked';end if;
 now_at:=clock_timestamp();
 select max(claimed_at)+interval '24 hours' into ready from shadrop_internal.free_claims where player=pid and slug=k;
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
     and exists(select from shadrop_internal.free_claims f where f.player=i.guest and f.claimed_at>=i.joined_at)
   limit 5
  ) valid;
 end if;
 info:=jsonb_build_object('friends',progress,'offer',picked,'available',k='dailybox' or progress=5);
 if not opening or (k='friendsbox' and progress<5) then return info;end if;
 select * into strict r from shadrop_internal.free_rewards where slug=k and code=picked;
 gid:='free:'||pid||':'||rid;
 prize:=jsonb_build_object('code',picked);
 if left(picked,6)='stars_' then
  insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
   values(pid,gid,'free_case',r.worth,'XTR');
  update public.shadrop_players set balance_thirds=balance_thirds+r.worth*3 where telegram_id=pid;
 else
  select * into strict c from shadrop_internal.upgrade_catalog where code=picked and price=r.worth;
  insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price)
   values(pid,gid,c.name,c.collection,c.image,c.price);
  prize:=prize||jsonb_build_object('gift_id',gid);
 end if;
 if k='friendsbox' then delete from shadrop_internal.friend_offers where player=pid;end if;
 insert into shadrop_internal.free_claims(player,request,slug,prize) values(pid,rid,k,prize)
 returning claimed_at+interval '24 hours' into ready;
 return jsonb_build_object('prizes',jsonb_build_array(prize),'nextAt',ready);
end $$;
revoke all on function shadrop_internal.free_case(bigint,jsonb) from public,anon,authenticated;

do $$
declare src text:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
begin
 if position('if op=''case_open'' then' in src)=0 or position('perform public.shadrop_launch(' in src)=0
 then raise exception 'unexpected player API';end if;
 src:=replace(src,'perform public.shadrop_launch(',$body$perform set_config('shadrop.public_nft',coalesce(identity_data->>'publicNft','false'),true);
  perform public.shadrop_launch($body$);
 src:=replace(src,'if op=''case_open'' then',$body$if op='free_status' then
  return shadrop_internal.free_case(tid,cmd);
 end if;
 if op='free_open' then
  result:=shadrop_internal.free_case(tid,cmd);
  return result||public.shadrop_player_request(session_hash,'{"action":"state"}'::jsonb);
 end if;
 if op='case_open' then$body$);
 execute src;
end $$;
commit;
