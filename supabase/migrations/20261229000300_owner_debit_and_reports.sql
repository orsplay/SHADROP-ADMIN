begin;
-- Debit only the available balance, in the same integer thirds as the ledger.
create or replace function public.shadrop_owner_debit(
  player_id bigint, debit_thirds bigint, expected_thirds bigint, reason text, request_key uuid
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor_id uuid := auth.uid();
  note text;
  available bigint;
begin
  perform 1 from public.shadrop_staff s
    where s.user_id=actor_id and s.active and s.role='owner'
      and shadrop_internal.session_ok(s.valid_after) for share;
  if not found then raise exception 'denied'; end if;
  reason := btrim(reason);
  if reason is null or reason !~ '[^[:space:]]' or length(reason)>240 or request_key is null
     or player_id is null or expected_thirds is null or debit_thirds is null or debit_thirds<1
     or expected_thirds<debit_thirds then raise exception 'invalid_debit'; end if;
  note := '-'||round(debit_thirds::numeric/3,3)::text||' ★ · '||reason;
  perform pg_advisory_xact_lock(hashtextextended(request_key::text,0));
  if exists(select from public.shadrop_actions where request_id=request_key) then
    if not exists(select from public.shadrop_actions where request_id=request_key and actor=actor_id
        and telegram_id=player_id and kind='debit' and detail=note) then
      raise exception 'request_conflict';
    end if;
    return '{"ok":true,"duplicate":true}';
  end if;
  update public.shadrop_players set balance_thirds=balance_thirds-debit_thirds
    where telegram_id=player_id and balance_thirds=expected_thirds and balance_thirds>=debit_thirds
    returning balance_thirds into available;
  if not found then raise exception 'balance_changed'; end if;
  insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
    values(player_id,request_key::text,'admin_debit',-debit_thirds,'THIRD');
  insert into public.shadrop_actions(request_id,actor,telegram_id,kind,detail)
    values(request_key,actor_id,player_id,'debit',note);
  return jsonb_build_object('ok',true,'available',available);
end $$;
revoke all on function public.shadrop_owner_debit(bigint,bigint,bigint,text,uuid) from public,anon,authenticated;
grant execute on function public.shadrop_owner_debit(bigint,bigint,bigint,text,uuid) to authenticated;

-- Match the existing overview's settled money movements. Keep the end date inclusive.
create or replace function public.shadrop_admin_flows(
  start_day date default null, end_day date default null, player_id bigint default null
) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare
  today date := (now() at time zone 'UTC')::date;
  last_day date := coalesce(end_day,today);
  result jsonb;
begin
  if not exists(select from public.shadrop_staff where user_id=auth.uid() and active) then
    raise exception 'denied';
  end if;
  if last_day>today or last_day<date '2000-01-01' or start_day<date '2000-01-01' or start_day>last_day then
    raise exception 'invalid_period';
  end if;
  with ledger as (
    select created_at at time zone 'UTC' as stamp,
      amount::numeric*case currency when 'THIRD' then 1 when 'USDT' then 2 else 3 end as val
    from public.shadrop_transactions
    where type in ('deposit','gram_in','stars_in','withdraw','withdrawal','gram_out','stars_out')
      and (player_id is null or telegram_id=player_id)
      and created_at >= (coalesce(start_day,date '2000-01-01')::timestamp at time zone 'UTC')
      and created_at < ((last_day+1)::timestamp at time zone 'UTC')
    union all
    select created_at at time zone 'UTC',-amount_thirds
    from public.shadrop_withdrawals
    where status='paid' and (player_id is null or telegram_id=player_id)
      and created_at >= (coalesce(start_day,date '2000-01-01')::timestamp at time zone 'UTC')
      and created_at < ((last_day+1)::timestamp at time zone 'UTC')
  ), bounds as (
    select coalesce(start_day,min(stamp)::date,last_day) as first_day from ledger
  ), units as (
    select first_day,case when last_day=first_day then 'hour'
      when last_day-first_day>=120 then 'month' else 'day' end as unit from bounds
  ), amounts as (
    select date_trunc(unit,stamp) as tick, sum(greatest(val,0)) as incoming,
      sum(greatest(-val,0)) as outgoing,count(*) as operations from ledger cross join units group by 1
  ), series as (
    select t as tick,coalesce(incoming,0) as incoming,coalesce(outgoing,0) as outgoing,
           coalesce(operations,0) as operations
    from units cross join lateral generate_series(date_trunc(unit,first_day::timestamp),
      date_trunc(unit,last_day::timestamp+interval '23 hours'),('1 '||unit)::interval) t
    left join amounts on amounts.tick=t
  )
  select jsonb_build_object('start',first_day,'end',last_day,'unit',unit,
    'points',(select jsonb_agg(jsonb_build_object('d',to_char(tick,'YYYY-MM-DD HH24:MI'),
        'incoming',incoming,'outgoing',outgoing,'operations',operations) order by tick) from series))
  into result from units;
  return result;
end $$;
revoke all on function public.shadrop_admin_flows(date,date,bigint) from public,anon,authenticated;
grant execute on function public.shadrop_admin_flows(date,date,bigint) to authenticated;

notify pgrst,'reload schema';
commit;
