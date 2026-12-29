begin;
set local lock_timeout='3s';

-- Only confirmed pay-ins and live or settled payouts. Compare canonical TON
-- addresses in private tables, never expose them in the player directory.
create index if not exists gram_paid_sender on shadrop_internal.gram_orders(lower(sender),uid) where paid_at is not null;
create index if not exists gram_recipient on shadrop_internal.gram_payouts(recipient);
create index if not exists risk_recent_rewards on public.shadrop_transactions(telegram_id,created_at)
 where amount>0 and type in ('level_reward','level_up','promo','task_reward','friends','cashback','rakeback','stake_income');
create view shadrop_internal.wallet_activity as
 select uid as player,lower(sender) as wallet,false as payout from shadrop_internal.gram_orders
 where paid_at is not null and sender is not null
 union all
 select w.telegram_id,p.recipient,true
 from shadrop_internal.gram_payouts p join public.shadrop_withdrawals w using(id)
 where w.method='GRAM' and w.status in ('pending','processing','paid');
revoke all on shadrop_internal.wallet_activity from public,anon,authenticated;

create function shadrop_internal.risk_profile(pid bigint)
returns jsonb language sql stable set search_path='' as $$
 with mine as materialized (
  select wallet,bool_or(payout) as payout from shadrop_internal.wallet_activity
  where player=pid group by wallet
 ), matched as (
  select a.player,bool_or(m.payout and a.payout) as same_out
  from mine m join shadrop_internal.wallet_activity a using(wallet)
  where a.player<>pid group by a.player
 ), rewards as (
  select distinct telegram_id from public.shadrop_transactions
  where (telegram_id=pid or telegram_id in (select player from matched))
   and created_at>=now()-interval '168 hours' and amount>0
   and type in ('level_reward','level_up','promo','task_reward','friends','cashback','rakeback','stake_income')
 ), signals as (
  select m.player,m.same_out,
   exists(select from shadrop_internal.invites i where (i.host=pid and i.guest=m.player)
     or (i.guest=pid and i.host=m.player)) as referral,
   exists(select from rewards where telegram_id=pid) and exists(select from rewards where telegram_id=m.player) as bonuses
  from matched m
 ), ranked as (
  select *,same_out or referral or bonuses as high,count(*) over() as total
  from signals order by high desc,player limit 10
 )
 select jsonb_build_object(
   'level',case when bool_or(high) then 'high' when count(*)>0 then 'medium'
           when exists(select from mine) then 'low' else 'unknown' end,
   'count',coalesce(max(total),0),
   'peers',coalesce(jsonb_agg(jsonb_build_object('id',player::text,'payout',same_out,
       'referral',referral,'bonuses',bonuses) order by high desc,player),'[]'::jsonb)
 ) from ranked;
$$;
revoke all on function shadrop_internal.risk_profile(bigint) from public,anon,authenticated;

-- Save only high-risk reasons on the pending request. A seven-day signal
-- expiring must never release a held payout to the automated worker.
alter table shadrop_internal.gram_payouts add column review jsonb;

create function shadrop_internal.review_new_gram() returns trigger
language plpgsql set search_path='' as $$
declare report jsonb;
begin
 select shadrop_internal.risk_profile(w.telegram_id) into strict report
 from public.shadrop_withdrawals w where w.id=new.id;
 if report->>'level'='high' then
  update shadrop_internal.gram_payouts set approved=false,review=report where id=new.id;
 end if;
 return null;
end $$;
revoke all on function shadrop_internal.review_new_gram() from public,anon,authenticated;
create trigger review_new_gram after insert on shadrop_internal.gram_payouts
 for each row execute function shadrop_internal.review_new_gram();

create function public.shadrop_owner_risks(player_ids bigint[])
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select from public.shadrop_staff s where s.user_id=auth.uid() and s.active
    and s.role='owner' and shadrop_internal.session_ok(s.valid_after)) then raise exception 'denied';end if;
 if player_ids is null or cardinality(player_ids)>20 then raise exception 'invalid_players';end if;
 return (select coalesce(jsonb_object_agg(u.telegram_id,coalesce(p.review,shadrop_internal.risk_profile(u.telegram_id))),'{}'::jsonb)
    from public.shadrop_players u
    left join public.shadrop_withdrawals w on w.telegram_id=u.telegram_id and w.method='GRAM' and w.status='pending'
    left join shadrop_internal.gram_payouts p on p.id=w.id
    where u.telegram_id=any(player_ids));
end $$;
revoke all on function public.shadrop_owner_risks(bigint[]) from public,anon,authenticated;
grant execute on function public.shadrop_owner_risks(bigint[]) to authenticated;

-- The worker checks this gate again when claiming a pending withdrawal.
-- Keep the existing mode and all configured amount limits in force.
create or replace function shadrop_internal.auto_gram_allowed(pid bigint, amount bigint, exclude_id bigint)
returns boolean language sql volatile set search_path='' as $$
 select cfg.gram='auto' and amount<=coalesce(cfg.gram_per_request*1000000000,1e30)
 and coalesce(s.player_total,0)+amount<=coalesce(cfg.gram_per_player*1000000000,1e30)
 and coalesce(s.total,0)+amount<=coalesce(cfg.gram_per_day*1000000000,1e30)
 and (shadrop_internal.risk_profile(pid)->>'level')<>'high'
 from (select * from public.shadrop_project order by revision desc limit 1) cfg
 cross join (
  select sum(p.nano) filter(where w.telegram_id=pid) player_total,sum(p.nano) total
  from shadrop_internal.gram_payouts p join public.shadrop_withdrawals w using(id)
  where p.id is distinct from exclude_id and w.status in ('paid','processing','pending')
  and (p.started>now()-interval '24 hours' or (p.started is null and w.created_at>now()-interval '24 hours'))
 ) s;
$$;
revoke all on function shadrop_internal.auto_gram_allowed(bigint,bigint,bigint) from public,anon,authenticated;

create or replace function public.shadrop_manage_gram(wid bigint, decision text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.shadrop_withdrawals; p shadrop_internal.gram_payouts; mode text;
begin
 if not exists(select from public.shadrop_staff s where s.user_id=auth.uid() and s.active
    and s.role='owner' and shadrop_internal.session_ok(s.valid_after)) then raise exception 'denied';end if;
 select * into strict w from public.shadrop_withdrawals where id=wid and method='GRAM' for update;
 select * into strict p from shadrop_internal.gram_payouts where id=wid for update;
 select gram into mode from public.shadrop_project order by revision desc limit 1;
 if decision='reject' and w.status='pending' then
  update public.shadrop_players set balance_thirds=balance_thirds+w.amount_thirds where telegram_id=w.telegram_id;
  update public.shadrop_withdrawals set status='rejected' where id=wid returning * into w;
  update shadrop_internal.gram_payouts set actor=auth.uid(),finished=now() where id=wid returning * into p;
 elsif decision in ('approve','prepare') and w.status='pending' and mode in ('auto','manual') then
  if exists(select from public.shadrop_players where telegram_id=w.telegram_id and blocked)
   or exists(select from public.shadrop_settings where maintenance) then raise exception 'closed';end if;
  if decision='prepare' and (not p.approved or mode<>'auto'
      or shadrop_internal.auto_gram_allowed(w.telegram_id,p.nano,p.id) is not true) then raise exception 'review';end if;
  update public.shadrop_withdrawals set status='processing' where id=wid returning * into w;
  update shadrop_internal.gram_payouts set actor=auth.uid(),started=now() where id=wid returning * into p;
 elsif decision is distinct from 'show' then raise exception 'changed';
 end if;
 return jsonb_build_object('status',w.status,'nano',p.nano,'address',p.friendly,'source',p.source_friendly,
   'risk',case when w.status='pending' then coalesce(p.review,shadrop_internal.risk_profile(w.telegram_id)) end,
  'automated',p.automated,'auto',p.approved and mode='auto' and w.created_at>now()-interval '24 hours' and shadrop_internal.auto_gram_allowed(w.telegram_id,p.nano,p.id),'enabled',mode<>'off','hash',p.tx_hash,
  'memo',case when w.status='processing' and not p.automated then 'SD-'||p.request_id end);
end $$;
revoke all on function public.shadrop_manage_gram(bigint,text) from public,anon;
grant execute on function public.shadrop_manage_gram(bigint,text) to authenticated;
commit;
