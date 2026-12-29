begin;
set local lock_timeout='3s';

alter table shadrop_internal.promo_codes
 alter column expires_at drop not null,
 add column activation_limit integer,
 add column state text not null default 'active' check(state in ('active','paused','disabled')),
 add column min_level integer not null default 1 check(min_level between 1 and 999),
 add column subscribed boolean not null default false,
 add column min_deposit integer not null default 0 check(min_deposit>=0),
 add column sources text not null default 'balance' check(sources in ('balance','all','stars','gram','nft')),
 add column last_days integer check(last_days between 1 and 365000),
 add column deposits_from timestamptz,
 add column deposits_until timestamptz,
 add check((deposits_from is null and deposits_until is null) or
   (last_days is null and deposits_from is not null and deposits_until is not null and deposits_from<deposits_until));
update shadrop_internal.promo_codes c set activation_limit=c.uses_left+(
 select count(*) from public.shadrop_transactions t
 where t.type='promo' and t.operation_id='promo:'||c.id||':'||t.telegram_id
);
alter table shadrop_internal.promo_codes alter column activation_limit set not null,
 add check(activation_limit>=uses_left);

create function public.shadrop_owner_promos(op text default 'list',payload jsonb default '{}',
 page_offset int default 0,page_size int default 10)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 budget bigint; deadline timestamptz; qty int; result jsonb;
begin
 if not exists(select from public.shadrop_staff s where s.user_id=auth.uid() and s.active
   and s.role='owner' and shadrop_internal.session_ok(s.valid_after) for share) then raise exception 'denied';end if;
 if op='create' then
  qty:=(payload->>'limit')::int;
  budget:=(payload->>'stars')::int::bigint*qty;
  deadline:=(payload->>'expires_at')::timestamptz;
  if qty is null or qty<1 or budget is null or budget not between 1 and 9007199254740991
    or (deadline is not null and (not isfinite(deadline) or deadline<=clock_timestamp()))
    or (payload->>'deposits_from')::timestamptz>=deadline then raise exception 'invalid';end if;
  insert into shadrop_internal.promo_codes(code,stars,activation_limit,uses_left,expires_at,
   min_level,subscribed,min_deposit,sources,last_days,deposits_from,deposits_until)
  values(upper(btrim(payload->>'code')),(payload->>'stars')::int,qty,qty,deadline,
   coalesce((payload->>'min_level')::int,1),coalesce((payload->>'subscribed')::boolean,false),
   coalesce((payload->>'min_deposit')::int,0),coalesce(payload->>'sources','balance'),
   (payload->>'last_days')::int,(payload->>'deposits_from')::timestamptz,(payload->>'deposits_until')::timestamptz);
  return '{"ok":true}';
 elsif op in ('pause','resume','disable') then
  update shadrop_internal.promo_codes set state=case op when 'pause' then 'paused' when 'resume' then 'active' else 'disabled' end
  where id=(payload->>'id')::bigint and state=payload->>'state' and state<>'disabled'
    and (op='disable' or ((expires_at is null or expires_at>clock_timestamp()) and uses_left>0
     and ((op='pause' and state='active') or (op='resume' and state='paused'))));
  if not found then raise exception 'changed';end if;
  return '{"ok":true}';
 end if;
 if op is distinct from 'list' or page_size is null or page_size not between 1 and 20 or
   page_offset is null or page_offset<0 then raise exception 'invalid';end if;
 -- Each successful redemption consumes exactly one use in the same transaction as the credit.
 with codes as (
  select c.*,activation_limit-uses_left as used,
    (activation_limit-uses_left)::bigint*stars as spent,
    case when state='disabled' then state when uses_left=0 then 'exhausted'
      when expires_at<=now() then 'expired' else state end as status
  from shadrop_internal.promo_codes c
 )
 select jsonb_build_object('total',count(*),'active',count(*) filter(where status='active'),
   'used',coalesce(sum(used),0),'spent',coalesce(sum(spent),0),
   'items',coalesce((select jsonb_agg(to_jsonb(p) order by p.id desc) from
    (select * from codes order by id desc limit page_size offset page_offset) p),'[]'::jsonb))
 into result from codes;
 return result;
end $$;
revoke all on function public.shadrop_owner_promos(text,jsonb,int,int) from public,anon,authenticated;
grant execute on function public.shadrop_owner_promos(text,jsonb,int,int) to authenticated;

-- The player service cannot read the private Stars billing table. Return the sum only.
create function shadrop_internal.promo_deposits(pid bigint,source_filter text,lo timestamptz,hi timestamptz)
returns numeric language sql stable security definer set search_path='' as $$
 select coalesce(sum(t.amount),0) from public.shadrop_transactions t
 where t.telegram_id=pid and t.currency='XTR' and t.amount>0 and t.created_at>=lo and t.created_at<hi
 and ((source_filter in ('balance','all','gram') and t.type='gram_in')
   or (source_filter in ('all','nft') and t.type in ('nft_in','gift_in'))
   or (source_filter in ('balance','all','stars') and t.type='stars_in' and exists(
    select from shadrop_internal.star_orders s where s.player=pid and 'stars:'||s.id=t.operation_id
      and s.paid_at is not null and s.refunded_at is null and not coalesce(s.refund_review,false))));
$$;
revoke all on function shadrop_internal.promo_deposits(bigint,text,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function shadrop_internal.promo_deposits(bigint,text,timestamptz,timestamptz) to service_role;

create or replace function shadrop_internal.bonus(tid bigint,cmd jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
 state shadrop_internal.bonus_state;
 promo shadrop_internal.promo_codes;
 level_index int; paid numeric; verified boolean;
 amount_in bigint:=0; turnover numeric; reached integer; kind text; opid text;
begin
 perform 1 from public.shadrop_players where telegram_id=tid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'closed';end if;
 insert into shadrop_internal.bonus_state(player) values(tid) on conflict do nothing;
 select * into strict state from shadrop_internal.bonus_state where player=tid for update;
 if cmd->>'action'='claim_levels' then
  select coalesce(sum(stake),0)/3.0 into turnover from shadrop_internal.rounds where player=tid;
  -- Same level thresholds as the daily payout. Sum each unclaimed level at its own rank.
  select max(k+1),sum((shadrop_internal.reward_terms()->'levels'->>(case when k>=99 then 4 when k>=49 then 3 when k>=19 then 2 when k>=6 then 1 else 0 end))::int)
  into reached,amount_in from generate_series(state.claimed_level,998) k
  where turnover>=100*k*k+19900::bigint*k*(k-1)/9702;
  if reached is null then return jsonb_build_object('bonusError','claimed');end if;
  update shadrop_internal.bonus_state set claimed_level=reached where player=tid;
  kind:='level_up';opid:='level-up:'||tid||':'||reached;
 elsif cmd->>'action'='promo' then
  verified:=coalesce(current_setting('shadrop.verified_promo',true)=tid||':'||upper(trim(cmd->>'code')),false);
  if not verified then
   if state.last_attempt>clock_timestamp()-interval '3 seconds' then return jsonb_build_object('bonusError','slow');end if;
   update shadrop_internal.bonus_state set last_attempt=clock_timestamp() where player=tid;
  end if;
  select * into promo from shadrop_internal.promo_codes where code=upper(trim(cmd->>'code')) for update;
  if not found or promo.state='disabled' or promo.expires_at<=clock_timestamp() or promo.uses_left=0 then return jsonb_build_object('bonusError','invalid');end if;
  kind:='promo';opid:='promo:'||promo.id||':'||tid;
  if exists(select from public.shadrop_transactions where operation_id=opid) then return jsonb_build_object('bonusError','used');end if;
  if promo.state='paused' then return jsonb_build_object('bonusError','paused');end if;
  if promo.min_level>1 then
   level_index:=promo.min_level-1;
   select coalesce(sum(stake),0)/3.0 into turnover from shadrop_internal.rounds where player=tid;
   if turnover<100*level_index*level_index+19900::bigint*level_index*(level_index-1)/9702 then
    return jsonb_build_object('bonusError','level','requiredLevel',promo.min_level);
   end if;
  end if;
  if promo.min_deposit>0 then
   paid:=shadrop_internal.promo_deposits(tid,promo.sources,
     coalesce(promo.deposits_from,now()-promo.last_days*interval '24 hours','-infinity'::timestamptz),
     coalesce(promo.deposits_until,'infinity'::timestamptz));
   if paid<promo.min_deposit then
    return jsonb_build_object('bonusError','deposit','requiredDeposit',promo.min_deposit,'deposited',paid,
      'depositSources',promo.sources,'lastDays',promo.last_days,'depositsFrom',promo.deposits_from,'depositsUntil',promo.deposits_until);
   end if;
  end if;
  if promo.subscribed and not verified then
   return jsonb_build_object('bonusError','subscription','promoCode',promo.code);
  end if;
  update shadrop_internal.promo_codes set uses_left=uses_left-1 where id=promo.id;
  amount_in:=promo.stars;
 else raise exception 'closed';
 end if;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(tid,opid,kind,amount_in,'XTR');
 update public.shadrop_players set balance_thirds=balance_thirds+3*amount_in where telegram_id=tid;
 return jsonb_build_object('bonusStars',amount_in);
end$$;

-- Only the server can attest membership. Bind it to one player and one code for
-- this transaction, then recheck the session, eligibility and remaining uses under lock.
create function public.shadrop_finish_promo(session_key text,verified_player bigint,verified_code text)
returns jsonb language plpgsql security invoker set search_path='' as $$
begin
 perform set_config('shadrop.verified_promo',verified_player||':'||verified_code,true);
 return public.shadrop_player_request(session_key,jsonb_build_object('action','promo','code',verified_code));
end $$;
revoke all on function public.shadrop_finish_promo(text,bigint,text) from public,anon,authenticated;
grant execute on function public.shadrop_finish_promo(text,bigint,text) to service_role;
commit;
