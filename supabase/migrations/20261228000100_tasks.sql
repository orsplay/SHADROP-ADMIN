begin;
set local lock_timeout='3s';
alter table shadrop_internal.invites add column joined_at timestamptz, add column premium boolean, add column tg_level int;
alter table shadrop_internal.invites alter column joined_at set default now();
create table shadrop_internal.task_launch(id boolean primary key check(id), started timestamptz not null default now());
insert into shadrop_internal.task_launch(id) values(true);
create table shadrop_internal.task_claims(
 player bigint references public.shadrop_players on delete cascade, task text, step int not null check(step between 1 and 3), stars int not null check(stars between 2 and 150),
 claimed_at timestamptz not null default now(), primary key(player,task,step)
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
returns table(id text,stage int,progress bigint,goal int,stars int,done boolean)
language sql stable security definer set search_path='' as $$
with rules(k,goals,rewards) as (values
 ('invite',array[1,3,5],array[2,5,10]),
 ('premium',array[1,5,10],array[5,10,15]),
 ('vip',array[1,2,4],array[5,10,15]),
 ('tg2',array[1,2,3],array[3,5,10]),
 ('tg3',array[1,2,3],array[5,10,12]),
 ('tg10',array[1,2,3],array[10,12,15]),
 ('tg40',array[1,2,3],array[10,12,15]),
 ('tg70',array[1,2,3],array[10,12,15]),
 ('funded',array[1,3,5],array[10,12,15]),
 ('name',array[1,3,7],array[3,5,10]),
 ('bio',array[0,3,7],array[2,5,10]),
 ('gram',array[1000,5000,10000],array[25,100,150]),
 ('nft',array[1,3,5],array[25,50,100]),
 ('up',array[1,10,25],array[2,10,15]),
 ('win80',array[1,3,5],array[3,5,10]),
 ('win30',array[1,3,5],array[5,10,15]),
 ('cat',array[1,2,3],array[25,50,75]),
 ('peach',array[1,2,3],array[75,100,150]),
 ('anime',array[1,3,5],array[25,35,50]),
 ('ice',array[1,3,5],array[35,50,75]),
 ('boxes',array[10,20,30],array[50,75,100]),
 ('variety',array[2,3,4],array[25,35,50]),
 ('cap',array[1,2,3],array[50,100,150])
), last_claim as (
 select task,max(claimed_at) since,max(step) taken from shadrop_internal.task_claims where player=pid group by task
), stages as (
 select k,least(3,coalesce(taken,0)+1) step_no,coalesce(taken=3,false) finished,
 coalesce(since,started) cutoff,goals,rewards from rules cross join shadrop_internal.task_launch left join last_claim on task=k
), friends as materialized (
 select i.* from shadrop_internal.invites i join public.shadrop_players p on p.telegram_id=i.guest
 where host=pid and joined_at is not null and not p.blocked
), counts as (
 select *,case
 when finished then goals[3]
 when k='funded' then (select count(*) from friends i where
  exists(select from shadrop_internal.gram_orders where uid=i.guest and paid_at>=i.joined_at and paid_at>cutoff and stars>=100)
  or exists(select from shadrop_internal.star_orders where player=i.guest and paid_at>=i.joined_at and paid_at>cutoff and stars>=100
    and paid_at<=now()-interval '720 hours' and refunded_at is null and not coalesce(refund_review,false)))
 when k in ('invite','premium','vip','tg2','tg3','tg10','tg40','tg70') then
  (select count(*) from friends where joined_at>cutoff and case k
    when 'invite' then true when 'premium' then premium when 'vip' then premium and tg_level>=1
    when 'tg2' then tg_level=2 when 'tg3' then tg_level between 3 and 9 when 'tg10' then tg_level between 10 and 39
    when 'tg40' then tg_level between 40 and 69 when 'tg70' then tg_level>=70 end)
 when k in ('name','bio') then coalesce((select floor(extract(epoch from (checked_at-greatest(cutoff,
   case k when 'name' then name_since else bio_since end)))/86400)::bigint from shadrop_internal.profile_checks
   where player=pid and checked_at>cutoff and (case k when 'name' then name_since else bio_since end) is not null),-1)
 when k='gram' then (select coalesce(floor(sum(nano)/10000000),0)::bigint from shadrop_internal.gram_orders where uid=pid and paid_at>cutoff)
 when k='nft' then (select count(*) from shadrop_internal.received_nfts where sender=pid and status='inventory' and received>cutoff)
 when k in ('up','win80','win30','cat','peach') then
  (select count(*) from shadrop_internal.rounds r left join shadrop_internal.upgrade_catalog c on c.code=r.gift
   where r.player=pid and r.created_at>cutoff and case k when 'up' then true
    when 'win80' then won and stake::numeric*975<=target::numeric*800
    when 'win30' then won and stake::numeric*975<=target::numeric*300
    when 'cat' then won and c.collection='Scared Cat' when 'peach' then won and c.collection='Precious Peach' end)
 when k='variety' then (select count(distinct slug) from shadrop_internal.case_orders where player=pid and cost>0
   and created_at>greatest(cutoff,now()-interval '168 hours'))
 when k='cap' then (select count(*) from shadrop_internal.case_orders o cross join lateral jsonb_array_elements(o.prizes) j
   join shadrop_internal.upgrade_catalog c on c.code=j->>'code' where o.player=pid and o.cost>0 and o.created_at>cutoff and c.collection='Durov’s Cap')
 else (select coalesce(sum(quantity),0)::bigint from shadrop_internal.case_orders where player=pid and cost>0 and created_at>cutoff and (k='boxes' or slug=k))
 end n from stages
)
select k,step_no,case when goals[step_no]=0 then (n>=0)::int else greatest(0,least(n,goals[step_no])) end,
 greatest(1,goals[step_no]),rewards[step_no],finished from counts
$$;


create function shadrop_internal.task_request(pid bigint,cmd jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare item record; credited int:=0;
begin
 perform 1 from public.shadrop_players where telegram_id=pid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'closed';end if;
 if cmd->>'action'='task_claim' then
  select * into item from shadrop_internal.task_list(pid) where id=cmd->>'task';
  if found and not item.done and item.stage::text=cmd->>'stage' and item.progress>=item.goal then
   insert into shadrop_internal.task_claims(player,task,step,stars) values(pid,item.id,item.stage,item.stars);
   insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
   values(pid,'task:'||pid||':'||item.id||':'||item.stage,'task_reward',item.stars,'XTR');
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
