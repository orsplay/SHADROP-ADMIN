begin;
set local lock_timeout='3s';
alter table shadrop_internal.invites add column joined_at timestamptz, add column premium boolean, add column tg_level int;
alter table shadrop_internal.invites alter column joined_at set default now();
create table shadrop_internal.task_launch(id boolean primary key check(id), started timestamptz not null default now());
insert into shadrop_internal.task_launch(id) values(true);
create table shadrop_internal.task_claims(
 player bigint references public.shadrop_players on delete cascade, task text, stars int not null check(stars between 2 and 150),
 claimed_at timestamptz not null default now(), primary key(player,task)
);
revoke all on shadrop_internal.task_launch,shadrop_internal.task_claims from public,anon,authenticated;
create index task_invites_by_host on shadrop_internal.invites(host,joined_at);
create table shadrop_internal.profile_checks(
 player bigint primary key references public.shadrop_players on delete cascade,
 name_since timestamptz, bio_since timestamptz, checked_at timestamptz not null
);
revoke all on shadrop_internal.profile_checks from public,anon,authenticated;
create function public.shadrop_check_task_profile(pid bigint,name_ok boolean,bio_ok boolean)
returns void language sql security definer set search_path='' as $$
 insert into shadrop_internal.profile_checks as c(player,name_since,bio_since,checked_at)
 values(pid,case when name_ok then now() end,case when bio_ok then now() end,now())
 on conflict(player) do update set
  name_since=case when name_ok then coalesce(c.name_since,now()) end,
  bio_since=case when bio_ok then coalesce(c.bio_since,now()) end, checked_at=now()
$$;
revoke all on function public.shadrop_check_task_profile(bigint,boolean,boolean) from public,anon,authenticated;
grant execute on function public.shadrop_check_task_profile(bigint,boolean,boolean) to service_role;


create function shadrop_internal.task_list(pid bigint)
returns table(id text,progress bigint,goal int,stars int,previous text,done boolean,locked boolean)
language sql stable security definer set search_path='' as $$
with start as (select started from shadrop_internal.task_launch),
friends as (
 select count(*) n,count(*) filter(where premium) premium_count,
 count(*) filter(where premium and tg_level>=1) vip,
 count(*) filter(where tg_level>=2) two,count(*) filter(where tg_level>=3) three,
 count(*) filter(where tg_level>=10) ten,count(*) filter(where tg_level>=40) forty,count(*) filter(where tg_level>=70) seventy,
 count(*) filter(where exists(select from shadrop_internal.gram_orders where uid=i.guest and paid_at>=i.joined_at and stars>=100)
 or exists(select from shadrop_internal.star_orders where player=i.guest and paid_at>=i.joined_at and stars>=100
 and paid_at<=now()-interval '720 hours' and refunded_at is null and not coalesce(refund_review,false))) funded
 from shadrop_internal.invites i join public.shadrop_players p on p.telegram_id=i.guest,start
 where i.host=pid and i.joined_at>=started and not p.blocked
), upgrades as (
 select count(*) n,count(*) filter(where won and stake::numeric*975<=target::numeric*800) w80,
 count(*) filter(where won and stake::numeric*975<=target::numeric*300) w30,
 count(*) filter(where won and c.collection='Scared Cat') cat,count(*) filter(where won and c.collection='Precious Peach') peach
 from shadrop_internal.rounds r left join shadrop_internal.upgrade_catalog c on c.code=r.gift,start
 where player=pid and created_at>=started
), boxes as (
 select coalesce(sum(quantity),0)::bigint n,count(*) filter(where slug='ice') ice,
 count(*) filter(where slug='anime') anime,count(distinct slug) filter(where created_at>=now()-interval '168 hours') variety,
 count(*) filter(where exists(select from jsonb_array_elements(prizes) j join shadrop_internal.upgrade_catalog c
 on c.code=j->>'code' where c.collection='Durov’s Cap')) cap
 from shadrop_internal.case_orders,start where player=pid and created_at>=started and cost>0
), deposits as (
 select (select coalesce(floor(sum(nano)/10000000),0)::bigint from shadrop_internal.gram_orders,start where uid=pid and paid_at>=started) gram,
 (select count(*) from shadrop_internal.received_nfts,start where sender=pid and received>=started and status='inventory') nft
), profile as (
 select coalesce(max(floor(extract(epoch from checked_at-name_since)/86400)),0)::bigint n,
 coalesce(max(floor(extract(epoch from checked_at-bio_since)/86400)),0)::bigint b,
 count(bio_since) link from shadrop_internal.profile_checks where player=pid
), claims as (select task from shadrop_internal.task_claims where player=pid)
select v.k,least(v.n,v.goal),v.goal,v.reward,v.prev,exists(select from claims where task=v.k),
 v.prev is not null and not exists(select from claims where task=v.prev)
from friends f,upgrades u,boxes b,deposits d,profile p,lateral (values
 ('name1',p.n,1,3,null::text),('name7',p.n,7,10,'name1'),
 ('bio',p.link,1,2,null),('bio7',p.b,7,10,'bio'),
 ('invite1',f.n,1,2,null::text),('invite3',f.n,3,5,'invite1'),('invite5',f.n,5,10,'invite3'),
 ('premium',f.premium_count,1,5,null),('premium10',f.premium_count,10,15,'premium'),
 ('vip',f.vip,1,5,null),('tg2',f.two,1,5,null),('tg3',f.three,1,10,'tg2'),
 ('tg10',f.ten,1,10,'tg3'),('tg40',f.forty,1,12,'tg10'),('tg70',f.seventy,1,15,'tg40'),
 ('funded',f.funded,1,10,null),('funded5',f.funded,5,15,'funded'),
 ('gram10',d.gram,1000,25,null),('gram50',d.gram,5000,100,'gram10'),('nft',d.nft,1,25,null),
 ('up1',u.n,1,2,null),('up10',u.n,10,10,'up1'),
 ('win80',u.w80,1,5,null),('win30',u.w30,1,15,'win80'),
 ('cat',u.cat,1,25,null),('peach',u.peach,1,75,'cat'),
 ('anime',b.anime,1,25,null),('ice',b.ice,1,35,'anime'),('boxes10',b.n,10,50,null),
 ('variety',b.variety,3,25,null),('cap',b.cap,1,150,null)
) v(k,n,goal,reward,prev)
$$;

create function shadrop_internal.task_request(pid bigint,cmd jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare item record; credited int:=0;
begin
 perform 1 from public.shadrop_players where telegram_id=pid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'closed';end if;
 if cmd->>'action'='task_claim' then
  select * into item from shadrop_internal.task_list(pid) where id=cmd->>'task';
  if found and not item.done and not item.locked and item.progress>=item.goal then
   insert into shadrop_internal.task_claims(player,task,stars) values(pid,item.id,item.stars);
   insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
   values(pid,'task:'||pid||':'||item.id,'task_reward',item.stars,'XTR');
   update public.shadrop_players set balance_thirds=balance_thirds+item.stars*3 where telegram_id=pid;
   credited:=item.stars;
  end if;
 end if;
 return jsonb_build_object('tasks',(select jsonb_agg(t) from shadrop_internal.task_list(pid) t),'credited',credited);
end $$;
revoke all on function shadrop_internal.task_list(bigint),shadrop_internal.task_request(bigint,jsonb) from public,anon,authenticated;
grant execute on function shadrop_internal.task_request(bigint,jsonb) to service_role;
do $$
declare src text:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
begin
 if position('if op in (''programs''' in src)=0 or position('perform public.shadrop_launch(' in src)=0 then raise exception 'unexpected player handler';end if;
 src:=replace(src,'if op in (''programs''',$p$if op in ('tasks','task_claim') then
  return shadrop_internal.task_request(tid,cmd);
 end if;
 if op in ('programs'$p$);
 src:=replace(src,'perform public.shadrop_launch(',$p$perform set_config('shadrop.invite_meta',jsonb_build_object('premium',identity_data->'premium','level',identity_data->'tgLevel')::text,true);
  perform public.shadrop_launch($p$);
 execute src;
 src:=pg_get_functiondef('shadrop_internal.link_friend()'::regprocedure);
 if position('invites(guest,host)' in src)=0 then raise exception 'unexpected invite handler';end if;
 src:=replace(src,'invites(guest,host)','invites(guest,host,premium,tg_level)');
 src:=replace(src,'select new.telegram_id,telegram_id from',$p$select new.telegram_id,telegram_id,
   (nullif(current_setting('shadrop.invite_meta',true),'')::jsonb->>'premium')::boolean,
   (nullif(current_setting('shadrop.invite_meta',true),'')::jsonb->>'level')::integer from$p$);
 execute src;
end $$;
commit;
