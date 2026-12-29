begin;
set local lock_timeout='3s';

-- One row per active player/hour. This also covers sessions reused without a new login.
create table shadrop_internal.player_activity (
  bucket timestamp not null,
  player bigint not null references public.shadrop_players(telegram_id) on delete cascade,
  last_seen timestamptz not null,
  primary key(bucket,player)
);
create index player_activity_last_seen on shadrop_internal.player_activity(last_seen);
alter table shadrop_internal.player_activity enable row level security;
revoke all on shadrop_internal.player_activity from public,anon,authenticated,service_role;

create function shadrop_internal.record_visit(pid bigint) returns void
language plpgsql security definer set search_path='' set lock_timeout='250ms' as $$
begin
  insert into shadrop_internal.player_activity as a(bucket,player,last_seen)
  values(date_trunc('hour',now() at time zone 'UTC'),pid,now())
  on conflict(bucket,player) do update set last_seen=excluded.last_seen
    where a.last_seen<=excluded.last_seen-interval '25 seconds';
exception when others then
  -- A failed sample must not interrupt a balance refresh or the result of a game.
  raise warning 'Activity sample skipped (%)',sqlstate;
end $$;
revoke all on function shadrop_internal.record_visit(bigint) from public,anon,authenticated;
grant execute on function shadrop_internal.record_visit(bigint) to service_role;

-- Preserve the installed version, including any independently deployed player features.
do $$
declare
  src text:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
  marker text:=substring(src from $pattern$if op='state' then\s+if p.blocked or cfg.maintenance then return result;end if;$pattern$);
begin
  if marker is null or array_length(string_to_array(src,marker),1)<>2 or position('record_visit(' in src)>0
  then raise exception 'Unexpected state handler'; end if;
  execute replace(src,marker,marker||E'\n  perform shadrop_internal.record_visit(tid);');
end $$;

create function public.shadrop_owner_analytics(
  start_day date default null,end_day date default null,online_only boolean default false
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  today date:=(now() at time zone 'UTC')::date;
  last_day date:=coalesce(end_day,today);
  first_day date:=start_day;
  lo timestamptz;
  hi timestamptz;
  grain text;
  result jsonb;
  modes jsonb;
begin
  if not exists (
    select from public.shadrop_staff s where s.user_id=auth.uid() and s.active
      and s.role='owner' and shadrop_internal.session_ok(s.valid_after)
  ) then raise exception 'denied'; end if;

  select jsonb_build_object('online',count(distinct player)) into result
    from shadrop_internal.player_activity where last_seen>=now()-interval '2 minutes';
  if online_only then return result; end if;
  if first_day is null then
    select least(last_day,(min(created_at) at time zone 'UTC')::date)
      into first_day from public.shadrop_players;
  end if;
  if first_day<date '2000-01-01' or last_day>today or first_day>last_day then
    raise exception 'invalid_period';
  end if;
  lo:=first_day::timestamp at time zone 'UTC';
  hi:=(last_day+1)::timestamp at time zone 'UTC';
  grain:=case when last_day=first_day then 'hour' when last_day-first_day<=120 then 'day' else 'month' end;

  -- Deduplicate at each chart interval and again across the entire selected period.
  with events(player,at_utc) as (
    select player,bucket from shadrop_internal.player_activity
      where bucket>=first_day::timestamp and bucket<(last_day+1)::timestamp
    union all
    select telegram_id,created_at at time zone 'UTC' from public.shadrop_players
      where created_at>=lo and created_at<hi
    union all
    select telegram_id,created_at at time zone 'UTC' from public.shadrop_player_events
      where created_at>=lo and created_at<hi
    union all
    select player,created_at at time zone 'UTC' from shadrop_internal.rounds
      where created_at>=lo and created_at<hi
    union all
    select player,created_at at time zone 'UTC' from shadrop_internal.case_orders
      where created_at>=lo and created_at<hi
  ), visits as (
    select player,date_trunc(grain,at_utc) as bucket,
      bool_or(at_utc::date>(p.created_at at time zone 'UTC')::date) as returned,
      date_trunc(grain,p.created_at at time zone 'UTC')=date_trunc(grain,at_utc)
        and p.created_at>=lo as registered
    from events e join public.shadrop_players p on p.telegram_id=e.player
    group by player,bucket,p.created_at
  ), counts as (
    select bucket,count(*) as visitors,count(*) filter(where registered) as signups
    from visits group by bucket
  ), series as (
    select t,coalesce(visitors,0) as active,coalesce(signups,0) as signups
    from generate_series(date_trunc(grain,first_day::timestamp),date_trunc(grain,(last_day+1)::timestamp-interval '1 second'),
      ('1 '||grain)::interval) t left join counts on bucket=t
  )
  select result||jsonb_build_object(
    'start',first_day,'end',last_day,'unit',grain,
    'trackedFrom',(select min(bucket)::date from shadrop_internal.player_activity),
    'visitors',count(distinct player),'registered',count(*) filter(where registered),
    'returned',count(distinct player) filter(where returned),
    'points',(select jsonb_agg(jsonb_build_object(
      'd',to_char(t,'YYYY-MM-DD HH24:MI'),'visitors',active,'registered',signups
    ) order by t) from series)
  ) into result from visits;

  -- Money stays in integer thirds of a star. Each order costs "cost" in total.
  with upgrades as (
    select player,(created_at at time zone 'UTC')::date as day,count(*) as games,
      sum(stake) as stakes,sum(case when won then target else 0 end) as prizes
    from shadrop_internal.rounds where created_at>=lo and created_at<hi group by player,day
  ), orders as (
    select player,(created_at at time zone 'UTC')::date as day,quantity,cost,prizes
    from shadrop_internal.case_orders where created_at>=lo and created_at<hi
  ), cases as (
    select o.*,sum(cost) over(partition by player,day) as day_stakes from orders o
  ), results as (
    select 'upgrade' as mode,player,games,stakes,prizes,false as estimated from upgrades
    union all
    -- Use the frozen daily settlement only if it reconciles with all stakes on that day.
    -- For older cases use catalog prices, never treating an unknown prize as zero.
    select 'cases',c.player,sum(c.quantity),c.day_stakes,
      case when d.player is not null then d.turnover-d.net_loss-coalesce(u.prizes,0)
        when count(v.prize)=count(*) then sum(v.prize) end,d.player is null
    from cases c left join upgrades u using(player,day)
    left join shadrop_internal.play_days d on d.player=c.player and d.day=c.day
      and d.turnover=c.day_stakes+coalesce(u.stakes,0)
    left join lateral (
      select sum(g.price::bigint*3) as prize from jsonb_array_elements(c.prizes) j
        left join shadrop_internal.upgrade_catalog g on g.code=j->>'code'
      where d.player is null
      having count(*)=c.quantity and count(g.price)=c.quantity
    ) v on true
    group by c.player,c.day,c.day_stakes,d.player,d.turnover,d.net_loss,u.prizes
  ), totals as (
    select mode,count(distinct player) as players,sum(games) as games,sum(stakes) as stakes,
      case when count(prizes)=count(*) then sum(prizes) end as prizes,bool_or(estimated) as estimated
    from results group by mode
  )
  select jsonb_build_object('players',(select count(distinct player) from results),
    'modes',coalesce(jsonb_agg(to_jsonb(totals)),'[]'::jsonb)) into modes from totals;
  return result||modes;
end $$;
revoke all on function public.shadrop_owner_analytics(date,date,boolean) from public,anon,authenticated;
grant execute on function public.shadrop_owner_analytics(date,date,boolean) to authenticated;
commit;
