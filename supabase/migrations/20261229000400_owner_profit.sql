begin;

-- All values are integer thirds of an internal star. Payouts settle existing
-- player assets, so they are reported separately from the result of play.
create function public.shadrop_owner_profit(start_day date default null, end_day date default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  today date := (now() at time zone 'UTC')::date;
  first_day date := coalesce(start_day,date '2000-01-01');
  last_day date := coalesce(end_day,today);
  lo timestamptz;
  hi timestamptz;
  result jsonb;
begin
  if not exists (
    select from public.shadrop_staff s where s.user_id=auth.uid() and s.active
      and s.role='owner' and shadrop_internal.session_ok(s.valid_after)
  ) then raise exception 'denied'; end if;
  if first_day<date '2000-01-01' or last_day>today or first_day>last_day then
    raise exception 'invalid_period';
  end if;
  lo:=first_day::timestamp at time zone 'UTC';
  hi:=(last_day+1)::timestamp at time zone 'UTC';

  with games as (
    -- The daily settlement freezes gift prices, including prizes later sold or reused.
    select turnover as stakes,turnover-net_loss as prizes,0 as estimates
    from shadrop_internal.play_days where day between first_day and last_day
    union all
    -- Games predating the daily rollup. Upgrade stakes include items as well as funds.
    select stake,case when won then target else 0 end,0
    from shadrop_internal.rounds r where created_at>=lo and created_at<hi
      and not exists(select from shadrop_internal.play_days d
        where d.player=r.player and d.day=(r.created_at at time zone 'UTC')::date)
    union all
    select o.cost,(
      select case when count(c.price)=o.quantity then sum(c.price::bigint*3) end
      from jsonb_array_elements(o.prizes) j
      left join shadrop_internal.upgrade_catalog c on c.code=j->>'code'
    ),o.quantity
    from shadrop_internal.case_orders o where created_at>=lo and created_at<hi
      and not exists(select from shadrop_internal.play_days d
        where d.player=o.player and d.day=(o.created_at at time zone 'UTC')::date)
  ), play as (
    select coalesce(sum(stakes),0) as stakes,
      case when count(prizes)=count(*) then coalesce(sum(prizes),0) end as prizes,
      coalesce(sum(estimates),0) as estimates from games
  ), rewards as (
    -- Only credits actually posted. Exclude unclaimed rewards, principal and admin adjustments.
    select type as kind,amount*case currency when 'THIRD' then 1 when 'XTR' then 3 end as value
    from public.shadrop_transactions
    where created_at>=lo and created_at<hi and type in ('level_reward','level_up','promo','task_reward')
    union all
    select kind,paid_thirds-case when kind='stake_return' then units else 0 end
    from shadrop_internal.reward_log
    where created_at>=lo and created_at<hi
      and kind in ('rakeback','cashback','friends','stake_income','stake_return')
    -- Legacy stake_return recorded the principal (thirds) in units and credited principal + yield.
  ), bonuses as (
    select case when count(value)=count(*) then coalesce(sum(value),0) end as total,
      coalesce(jsonb_object_agg(kind,value),'{}'::jsonb) as items
    from (select kind,case when count(value)=count(*) then sum(value) end value
          from rewards group by kind) grouped
  ), payouts as (
    select coalesce(sum(w.amount_thirds) filter(where w.method<>'NFT'),0) as money,
      coalesce(sum(w.amount_thirds) filter(where w.method='NFT'),0) as gifts,
      count(*) filter(where w.method='NFT') as gift_count
    from public.shadrop_withdrawals w
    left join shadrop_internal.gram_payouts g using(id)
    left join shadrop_internal.nft_payouts n using(id)
    where w.status='paid' and coalesce(g.finished,n.finished,w.created_at)>=lo
      and coalesce(g.finished,n.finished,w.created_at)<hi
  ), fees as (
    -- Each delivery bill charges 25 XTR. A refund reverses it in the period of the refund.
    select 75*count(*) filter(where paid_at>=lo and paid_at<hi) as charged,
           75*count(*) filter(where refunded_at>=lo and refunded_at<hi) as refunded
    from shadrop_internal.delivery_bills where paid_at is not null
      and ((paid_at>=lo and paid_at<hi) or (refunded_at>=lo and refunded_at<hi))
  )
  select jsonb_build_object(
    'profit',p.stakes-p.prizes-b.total+f.charged-f.refunded,
    'stakes',p.stakes,'prizes',p.prizes,'estimates',p.estimates,
    'bonuses',b.total,'rewards',b.items,'fees',f.charged-f.refunded,'refunds',f.refunded,
    'paid',w.money+w.gifts,'money',w.money,'gifts',w.gifts,'giftCount',w.gift_count
  ) into result from play p cross join bonuses b cross join payouts w cross join fees f;
  return result;
end $$;
revoke all on function public.shadrop_owner_profit(date,date) from public,anon,authenticated;
grant execute on function public.shadrop_owner_profit(date,date) to authenticated;
commit;
