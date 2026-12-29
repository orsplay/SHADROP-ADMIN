-- Aggregate only. The session determines the inviter; no guest IDs or payment details leave the database.
create function shadrop_internal.referral_summary(pid bigint)
returns jsonb language sql stable set search_path='' as $$
 with friends as (
  select g.created_at, i.claimed, fp.paid_at+interval '720 hours' unlocks,
   case when not i.claimed and not g.blocked and fp.valid then least(15000,fp.stars::bigint*30) else 0 end units
  from shadrop_internal.invites i join public.shadrop_players g on g.telegram_id=i.guest
  left join lateral (
   select * from (
    select stars,paid_at,refunded_at is null and not coalesce(refund_review,false) valid,1 src,id::text ref
    from shadrop_internal.star_orders where player=i.guest and paid_at is not null
    union all select stars,paid_at,true,2,id::text from shadrop_internal.gram_orders where uid=i.guest and paid_at is not null
   ) t order by paid_at,src,ref limit 1
  ) fp on true where i.host=pid
 )
 select jsonb_build_object(
  'total',count(*),'funded',count(*) filter(where units>0 or claimed),
  'ready',coalesce(sum(units) filter(where unlocks<=now()),0),
  'waiting',coalesce(sum(units) filter(where unlocks>now()),0),
  'next',min(unlocks) filter(where unlocks>now() and units>0),
  'earned',(select coalesce(sum(units),0) from shadrop_internal.reward_log where player=pid and kind='friends'),
  'days',(select jsonb_agg(jsonb_build_object('date',d,'count',coalesce(n,0)) order by d)
    from (select (now() at time zone 'UTC')::date-i d from generate_series(0,6) i) dates
    left join (select (created_at at time zone 'UTC')::date d,count(*) n from friends group by 1) daily using(d))
 ) from friends
$$;
revoke all on function shadrop_internal.referral_summary from public,anon,authenticated;
do $migration$
declare src text:=pg_get_functiondef('public.shadrop_player_request'::regproc);
 anchor text:='if op=''wallet'' then';
begin
 if strpos(src,anchor)=0 or strpos(src,'referral_summary')>0 then raise exception 'unexpected player dispatcher';end if;
 execute replace(src,anchor,$branch$if op='referrals' then
  if p.blocked or cfg.maintenance then raise exception 'closed';end if;
  return shadrop_internal.referral_summary(tid);
 end if;
 $branch$||anchor);
end $migration$;
