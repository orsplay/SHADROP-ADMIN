alter table shadrop_internal.gram_payouts drop constraint gram_payouts_nano_check,
 add constraint gram_payouts_nano_check check(nano between 100000000 and 9007199254740991),
 add column automated boolean not null default false;
-- Existing requests always require manual review.
update shadrop_internal.gram_payouts set approved=false where started is null and finished is null;
create table shadrop_internal.payout_node (
 singleton boolean primary key default true check(singleton),
 digest text not null, sender text not null, friendly text not null,
 heartbeat timestamptz, balance_nano bigint
);
revoke all on shadrop_internal.payout_node from public,anon,authenticated;
alter table public.shadrop_project
 add column gram_per_request numeric(12,3) check(gram_per_request>=0.1),
 add column gram_per_player numeric(12,3) check(gram_per_player>=0.1),
 add column gram_per_day numeric(12,3) check(gram_per_day>=0.1);
grant insert(gram_per_request,gram_per_player,gram_per_day) on public.shadrop_project to authenticated;

create function shadrop_internal.auto_gram_allowed(pid bigint, amount bigint, exclude_id bigint)
returns boolean language sql volatile set search_path='' as $$
 select cfg.gram='auto' and amount<=coalesce(cfg.gram_per_request*1000000000,1e30)
 and coalesce(s.player_total,0)+amount<=coalesce(cfg.gram_per_player*1000000000,1e30)
 and coalesce(s.total,0)+amount<=coalesce(cfg.gram_per_day*1000000000,1e30)
 from (select * from public.shadrop_project order by revision desc limit 1) cfg
 cross join (
  select sum(p.nano) filter(where w.telegram_id=pid) player_total,sum(p.nano) total
  from shadrop_internal.gram_payouts p join public.shadrop_withdrawals w using(id)
  where p.id is distinct from exclude_id and w.status in ('paid','processing','pending')
  and (p.started>now()-interval '24 hours' or (p.started is null and w.created_at>now()-interval '24 hours'))
 ) s;
$$;
revoke all on function shadrop_internal.auto_gram_allowed(bigint,bigint,bigint) from public,anon,authenticated;

create or replace function public.shadrop_gram_withdraw(session_key text, req uuid, dest text, src text, nano_in bigint, rate_in bigint, address_in text, source_in text, memo_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare pid bigint; funds bigint; cost bigint; rate bigint; wid bigint;
begin
 select telegram_id into pid from public.shadrop_sessions where token_hash=session_key and expires_at>now();
 select balance_thirds into funds from public.shadrop_players where telegram_id=pid and not blocked for update;
 if not found or exists(select from public.shadrop_settings where maintenance) then raise exception 'closed';end if;
 select p.id into wid from shadrop_internal.gram_payouts p join public.shadrop_withdrawals w using(id)
 where p.request_id=req and w.telegram_id=pid and p.recipient=dest and p.nano=nano_in and p.ton_micro=rate_in;
 if found then return jsonb_build_object('id',wid); end if;
 if exists(select from public.shadrop_withdrawals where telegram_id=pid and method='GRAM' and status in ('pending','processing'))
 then raise exception 'active'; end if;
 select ton_micro into rate from shadrop_internal.fx_quotes where traded_at between now()-interval '5 minutes' and now();
 if rate is null or rate is distinct from rate_in or rate<=0 then raise exception 'rate';end if;
 if (nano_in between 100000000 and 9007199254740991) is not true then raise exception 'limit'; end if;
 cost:=ceil(nano_in::numeric*rate/5000000000000)::bigint;
 if cost>funds then raise exception 'funds';end if;
 perform pg_advisory_xact_lock(28467090);
 insert into public.shadrop_withdrawals(telegram_id,amount_thirds,method) values(pid,cost,'GRAM') returning id into wid;
 insert into shadrop_internal.gram_payouts(id,request_id,recipient,nano,ton_micro,sender,friendly,source_friendly,body_hash,approved)
 values(wid,req,dest,nano_in,rate,src,address_in,source_in,memo_hash,
 shadrop_internal.auto_gram_allowed(pid,nano_in,wid));
 update public.shadrop_players set balance_thirds=balance_thirds-cost where telegram_id=pid;
 return jsonb_build_object('id',wid);
end $$;

create function public.shadrop_payout_worker(secret_token text, funds bigint, take_id bigint default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare node shadrop_internal.payout_node; item record;
begin
 select * into node from shadrop_internal.payout_node where
 digest=encode(sha256(convert_to(secret_token,'UTF8')),'hex') for update;
 if not found then raise exception 'denied';end if;
 update shadrop_internal.payout_node set heartbeat=now(),balance_nano=funds where singleton;
 if exists(select from public.shadrop_settings where maintenance) then return null;end if;
 if exists(select from shadrop_internal.gram_payouts where automated and finished is null)
 then return null; end if;
 perform pg_advisory_xact_lock(28467090);
 select p.*,w.telegram_id into item from shadrop_internal.gram_payouts p
 join public.shadrop_withdrawals w using(id) join public.shadrop_players u on u.telegram_id=w.telegram_id
 where p.approved and w.status='pending' and p.started is null and p.finished is null and not u.blocked
 and w.created_at>now()-interval '24 hours' and p.recipient<>node.sender and p.nano+50000000<=funds
 and (take_id is null or p.id=take_id)
 and shadrop_internal.auto_gram_allowed(w.telegram_id,p.nano,p.id)
 order by p.id limit 1 for update of w,p skip locked;
 if not found then return null;end if;
 if take_id is not null then
  update public.shadrop_withdrawals set status='processing' where id=item.id;
  update shadrop_internal.gram_payouts set started=now(),automated=true,sender=node.sender,source_friendly=node.friendly where id=item.id;
 end if;
 return jsonb_build_object('id',item.id,'nano',item.nano,'recipient',item.recipient,'memo','SD-'||item.request_id,'sender',node.sender);
end $$;
revoke all on function public.shadrop_payout_worker(text,bigint,bigint) from public,authenticated;
grant execute on function public.shadrop_payout_worker(text,bigint,bigint) to anon;

create function public.shadrop_payout_state() returns jsonb language sql security definer set search_path='' as $$
 select jsonb_build_object('address',friendly,'online',heartbeat>now()-interval '2 minutes','funds',balance_nano)
 from shadrop_internal.payout_node where public.shadrop_has_access(true);
$$;
revoke all on function public.shadrop_payout_state() from public,anon;
grant execute on function public.shadrop_payout_state() to authenticated;
create or replace function public.shadrop_manage_gram(wid bigint, decision text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.shadrop_withdrawals; p shadrop_internal.gram_payouts; mode text;
begin
 if public.shadrop_has_access(true) is not true then raise exception 'denied';end if;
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
  if decision='prepare' and (not p.approved or mode<>'auto') then raise exception 'review';end if;
  update public.shadrop_withdrawals set status='processing' where id=wid returning * into w;
  update shadrop_internal.gram_payouts set actor=auth.uid(),started=now() where id=wid returning * into p;
 elsif decision is distinct from 'show' then raise exception 'changed';
 end if;
 return jsonb_build_object('status',w.status,'nano',p.nano,'address',p.friendly,'source',p.source_friendly,
  'automated',p.automated,'auto',p.approved and mode='auto' and w.created_at>now()-interval '24 hours' and shadrop_internal.auto_gram_allowed(w.telegram_id,p.nano,p.id),'enabled',mode<>'off','hash',p.tx_hash,
  'memo',case when w.status='processing' and not p.automated then 'SD-'||p.request_id end);
end $$;
