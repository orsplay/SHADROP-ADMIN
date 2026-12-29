begin;
set local lock_timeout='4s';
create table shadrop_internal.economy(
 revision bigint generated always as identity primary key,
 since timestamptz not null unique default clock_timestamp(), actor uuid, config jsonb not null
);
revoke all on shadrop_internal.economy from public,anon,authenticated,service_role;
insert into shadrop_internal.economy(since,config) values('-infinity',
 '{"rake":0.1,"dayCap":5,"cash":2,"weekCap":20,"ref":10,"stake":3,"base":100,"step":100,"minimum":10,"daily":[1,2,3,4,5,6,7,8,10],"levels":[1,2,3,4,5]}');

create function shadrop_internal.policy_at(t timestamptz) returns jsonb
language sql stable security definer set search_path='' as $$
 select config from shadrop_internal.economy where since<=t order by since desc limit 1
$$;
create function shadrop_internal.reward_terms() returns jsonb
language sql stable security definer set search_path='' as $$
 with d as (select shadrop_internal.policy_at(date_trunc('day',now(),'UTC')) c),
 w as (select shadrop_internal.policy_at(date_trunc('week',now(),'UTC')-interval '168 hours') c)
 select shadrop_internal.policy_at(now())||jsonb_build_object('rake',d.c->'rake','dayCap',d.c->'dayCap',
  'cash',w.c->'cash','weekCap',w.c->'weekCap') from d,w
$$;
create function shadrop_internal.rake_total(d date,v bigint) returns bigint language sql stable set search_path='' as $$
 select least((c->>'dayCap')::bigint*3000,floor(v*(c->>'rake')::numeric*10)::bigint)
 from (select shadrop_internal.policy_at(d::timestamp at time zone 'UTC') c) s
$$;
create function shadrop_internal.week_total(d date,v numeric) returns bigint language sql stable set search_path='' as $$
 select least((c->>'weekCap')::bigint*3000,floor(greatest(v,0)*(c->>'cash')::numeric*10)::bigint)
 from (select shadrop_internal.policy_at(d::timestamp at time zone 'UTC') c) s
$$;
revoke all on function shadrop_internal.policy_at(timestamptz),shadrop_internal.reward_terms(),shadrop_internal.rake_total(date,bigint),shadrop_internal.week_total(date,numeric) from public,anon,authenticated;
grant execute on function shadrop_internal.reward_terms() to service_role;
alter table shadrop_internal.stake_lots add column rate numeric not null default 3;
alter table shadrop_internal.stake_lots alter column rate set default ((shadrop_internal.policy_at(now())->>'stake')::numeric);
create or replace function shadrop_internal.stake_cap(pid bigint,t timestamptz) returns numeric
language sql stable set search_path='' as $$
 select (shadrop_internal.policy_at(t)->>'base')::int+floor(coalesce(sum(rub),0)/(shadrop_internal.policy_at(t)->>'step')::numeric)
 from shadrop_internal.stake_volume where player=pid and played>t-interval '168 hours' and played<=t
$$;

-- Replace exact fragments only. Abort on schema drift, retaining the dispatcher and its grants.
do $patch$
declare p record; body text;
begin
 for p in select * from (values
 ('shadrop_internal.base_programs','least(15000,turnover)','shadrop_internal.rake_total(day,turnover)'),
 ('shadrop_internal.base_programs','least(60000,greatest(0,coalesce(sum(net_loss),0)*20))','shadrop_internal.week_total(wk-7,coalesce(sum(net_loss),0))'),
 ('shadrop_internal.stake_accrue','lot.principal*30::numeric','lot.principal*lot.rate*10'),
 ('shadrop_internal.programs','credit*fx<10000',$x$credit*fx<(shadrop_internal.policy_at(now())->>'minimum')::numeric*1000$x$),
 ('shadrop_internal.programs','floor(a.daily_units)*fx>=10000',$x$floor(a.daily_units)*fx>=(shadrop_internal.policy_at(now())->>'minimum')::numeric*1000$x$),
 ('shadrop_internal.programs',$x$'value',l.rub,'due'$x$,$x$'rate',l.rate,'value',l.rub,'due'$x$),
 ('shadrop_internal.programs',$x$return data||jsonb_build_object('key'$x$,$x$return data||jsonb_build_object('terms',shadrop_internal.reward_terms(),'key'$x$),
 ('shadrop_internal.programs',$x$if coalesce(fx,0)<=0 or cmd->>'quote'$x$,$x$if (cmd->>'agreedRate')::numeric is distinct from (shadrop_internal.policy_at(now())->>'stake')::numeric and not (cmd->>'agreedRate' is null and (shadrop_internal.policy_at(now())->>'stake')::numeric=3) then raise exception 'rate';end if;
   if coalesce(fx,0)<=0 or cmd->>'quote'$x$),
 ('public.shadrop_player_request',$x$'daily',rules.daily,$x$,$x$'daily',rules.daily,'economy',shadrop_internal.reward_terms(),$x$),
 ('public.shadrop_player_request','select stars into strict reward from (values (0,1),(2,2),(6,3),(9,4),(19,5),(34,6),(49,7),(74,8),(99,10)) t(k,stars)',
 $x$select (shadrop_internal.reward_terms()->'daily'->>idx)::int into strict reward from (values (0,0),(2,1),(6,2),(9,3),(19,4),(34,5),(49,6),(74,7),(99,8)) t(k,idx)$x$),
 ('shadrop_internal.bonus','sum(case when k>=99 then 5 when k>=49 then 4 when k>=19 then 3 when k>=6 then 2 else 1 end)',
 $x$sum((shadrop_internal.reward_terms()->'levels'->>(case when k>=99 then 4 when k>=49 then 3 when k>=19 then 2 when k>=6 then 1 else 0 end))::int)$x$)
 ) a(fn,old,new) loop
  body:=pg_get_functiondef(p.fn::regproc);
  if strpos(body,p.old)=0 then raise exception 'missing % %',p.fn,p.old;end if;
  execute replace(body,p.old,p.new);
 end loop;
end $patch$;
create or replace view shadrop_internal.referral_deposits as
 select i.host,i.guest,t.id deposit,floor(t.amount*(shadrop_internal.policy_at(t.created_at)->>'ref')::numeric*30)::bigint units,c.deposit is not null claimed
 from shadrop_internal.invites i
 join public.shadrop_players g on g.telegram_id=i.guest
 join public.shadrop_transactions t on t.telegram_id=i.guest
 left join shadrop_internal.referral_claims c on c.deposit=t.id
 where not g.blocked and t.amount>0 and t.currency='XTR'
 and t.type in ('stars_in','gram_in','nft_in','gift_in')
 and (t.type<>'stars_in' or exists(
  select 1 from shadrop_internal.star_orders s where s.player=i.guest and 'stars:'||s.id=t.operation_id
  and s.paid_at is not null and s.refunded_at is null and not coalesce(s.refund_review,false)
 ));
grant execute on function shadrop_internal.policy_at(timestamptz) to service_role;
create function public.shadrop_economy(expected bigint default null,changes jsonb default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare current_row shadrop_internal.economy; k text; v numeric; i int;
begin
 if public.shadrop_has_access(true) is not true then raise exception 'denied';end if;
 if changes is not null then
  perform pg_advisory_xact_lock(81745114);
 end if;
 select * into strict current_row from shadrop_internal.economy order by revision desc limit 1;
 if changes is not null then
  if expected is distinct from current_row.revision then raise exception 'stale';end if;
  if jsonb_typeof(changes)<>'object' or changes=current_row.config or
   (changes-array(select jsonb_object_keys(current_row.config)))<>'{}'::jsonb then raise exception 'invalid';end if;
  for k in select jsonb_object_keys(current_row.config) loop
   if k in ('daily','levels') then
    if jsonb_typeof(changes->k) is distinct from 'array' or jsonb_array_length(changes->k)<>jsonb_array_length(current_row.config->k) then raise exception 'invalid';end if;
    for i in 0..jsonb_array_length(changes->k)-1 loop
     if jsonb_typeof(changes->k->i)<>'number' or (changes->k->>i)::numeric not between 1 and 10000 or trunc((changes->k->>i)::numeric)<>(changes->k->>i)::numeric then raise exception 'invalid';end if;
    end loop;
   else
    if jsonb_typeof(changes->k) is distinct from 'number' then raise exception 'invalid';end if;
    v:=(changes->>k)::numeric;
    if k in ('rake','cash','ref','stake') then
     if v<0.1 or v>100 or round(v,1)<>v then raise exception 'invalid';end if;
    elsif v not between 1 and 1000000 or trunc(v)<>v then raise exception 'invalid';
    end if;
   end if;
  end loop;
  insert into shadrop_internal.economy(actor,config) values(auth.uid(),changes) returning * into current_row;
 end if;
 return jsonb_build_object('revision',current_row.revision,'config',current_row.config,'active',shadrop_internal.reward_terms(),'at',now(),
 'players',(select jsonb_build_object('count',count(*),'available',coalesce(sum(balance_thirds),0)) from public.shadrop_players),
 'reserved',(select coalesce(sum(principal),0) from shadrop_internal.stake_lots where source='balance')+
 (select coalesce(sum(locked::bigint*3),0) from shadrop_internal.reward_account),
 'payouts',(select coalesce(sum(amount_thirds),0) from public.shadrop_withdrawals where status in ('pending','processing') and upper(method)='GRAM'),
 'inventory',(select jsonb_build_object('count',count(*),'stars',coalesce(sum(price),0)) from public.shadrop_inventory),
 'income',(select coalesce(sum(daily_units),0) from shadrop_internal.reward_account),
 'history',(select jsonb_agg(jsonb_build_object('revision',revision,'at',since,'config',config) order by revision desc) from
  (select * from shadrop_internal.economy order by revision desc limit 6) h));
end $$;
revoke all on function public.shadrop_economy(bigint,jsonb) from public,anon,service_role;
grant execute on function public.shadrop_economy(bigint,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
