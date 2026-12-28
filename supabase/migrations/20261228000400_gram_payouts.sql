-- GRAM: the existing withdrawal ledger is the sole source of history and status.
create table shadrop_internal.gram_payouts (
 id bigint primary key references public.shadrop_withdrawals,
 request_id uuid unique not null,
 recipient text not null check(recipient ~ '^0:[0-9a-f]{64}$'),
 nano bigint not null check(nano between 100000000 and 5000000000),
 ton_micro bigint not null check(ton_micro>0),
 sender text not null check(sender ~ '^0:[0-9a-f]{64}$' and sender<>recipient),
 friendly text not null, source_friendly text not null, body_hash text unique not null,
 approved boolean not null default false, poll_id bigint, polled timestamptz, page_offset integer not null default 0,
 started timestamptz, actor uuid, finished timestamptz,
 tx_hash text unique
);
revoke all on shadrop_internal.gram_payouts from public,anon,authenticated;
create unique index gram_active_player on public.shadrop_withdrawals(telegram_id)
 where method='GRAM' and status in ('pending','processing');

create function public.shadrop_gram_withdraw(session_key text, req uuid, dest text, src text, nano_in bigint, rate_in bigint, address_in text, source_in text, memo_hash text)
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
 if (nano_in between 100000000 and 5000000000) is not true then raise exception 'limit'; end if;
 cost:=ceil(nano_in::numeric*rate/5000000000000)::bigint;
 if cost>funds then raise exception 'funds';end if;
 perform pg_advisory_xact_lock(28467090);
 insert into public.shadrop_withdrawals(telegram_id,amount_thirds,method) values(pid,cost,'GRAM') returning id into wid;
 insert into shadrop_internal.gram_payouts(id,request_id,recipient,nano,ton_micro,sender,friendly,source_friendly,body_hash,approved)
 select wid,req,dest,nano_in,rate,src,address_in,source_in,memo_hash,
 (select gram='auto' from public.shadrop_project order by revision desc limit 1)
 and coalesce(sum(p.nano) filter(where w.telegram_id=pid),0)+nano_in<=5000000000
 and coalesce(sum(p.nano),0)+nano_in<=20000000000
 from shadrop_internal.gram_payouts p join public.shadrop_withdrawals w using(id)
 where w.created_at>now()-interval '24 hours' and w.status in ('paid','processing','pending');
 update public.shadrop_players set balance_thirds=balance_thirds-cost where telegram_id=pid;
 return jsonb_build_object('id',wid);
end $$;
revoke all on function public.shadrop_gram_withdraw(text,uuid,text,text,bigint,bigint,text,text,text) from public,anon,authenticated;
grant execute on function public.shadrop_gram_withdraw(text,uuid,text,text,bigint,bigint,text,text,text) to service_role;
alter table public.shadrop_project drop constraint shadrop_project_gram_check,
 add constraint shadrop_project_gram_check check(gram in ('manual','auto','off'));
create or replace function shadrop_internal.check_payout_mode() returns trigger language plpgsql set search_path='' as $$
declare cfg public.shadrop_project; mode text;
begin
 select * into strict cfg from public.shadrop_project order by revision desc limit 1;
 mode:=case lower(trim(new.method)) when 'stars' then cfg.stars when 'xtr' then cfg.stars when 'gram' then cfg.gram
 when 'usd' then cfg.usdt when 'usdt' then cfg.usdt when 'gift' then cfg.gift when 'nft' then cfg.nft end;
 if mode is null or mode not in ('manual','auto') or new.status<>'pending' then raise exception 'payout unavailable';end if;
 return new;
end $$;

create function public.shadrop_manage_gram(wid bigint, decision text)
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
  'auto',p.approved and mode='auto','enabled',mode<>'off','hash',p.tx_hash,
  'memo',case when w.status='processing' then 'SD-'||p.request_id end);
end $$;
revoke all on function public.shadrop_manage_gram(bigint,text) from public,anon;
grant execute on function public.shadrop_manage_gram(bigint,text) to authenticated;
-- Only a confirmed incoming message on the recipient account can settle a payout.
create function shadrop_internal.settle_gram_payout(wid bigint, tx jsonb)
returns boolean language plpgsql set search_path='' as $$
declare m jsonb:=tx->'in_msg'; d jsonb:=tx->'description';
begin
 if (tx->>'hash' ~ '^[A-Za-z0-9+/]{43}=$' and (tx->>'mc_block_seqno')::bigint>0
   and tx->>'end_status' in ('active','uninit') and d @> '{"aborted":false}'
   and (d#>>'{compute_ph,success}'='true' or (tx->>'end_status'='uninit' and d#>>'{compute_ph,skipped}'='true'))
   and (d->'action' is null or d->'action'='null' or d->'action' @> '{"success":true}')
   and m @> '{"bounced":false}') is not true then return false;end if;
 update shadrop_internal.gram_payouts set tx_hash=tx->>'hash',finished=now(),poll_id=null
 where id=wid and started is not null and finished is null and tx_hash is null
 and recipient=lower(tx->>'account') and recipient=lower(m->>'destination')
 and sender=lower(m->>'source') and nano::text=m->>'value'
 and body_hash=m#>>'{message_content,hash}'
 and to_timestamp((tx->>'now')::bigint)>=started-interval '30 seconds';
 if not found then return false;end if;
 update public.shadrop_withdrawals set status='paid' where id=wid and status='processing';
 if not found then raise exception 'state';end if;
 return true;
end $$;
revoke all on function shadrop_internal.settle_gram_payout(bigint,jsonb) from public,anon,authenticated;

create function shadrop_internal.poll_gram_payouts() returns void language plpgsql set search_path='' as $$
declare p shadrop_internal.gram_payouts; batch jsonb; tx jsonb;
begin
 <<orders>>
 for p in select * from shadrop_internal.gram_payouts where started is not null and finished is null
 and (polled is null or polled<now()-case when poll_id is not null then interval '8 seconds'
 when started<now()-interval '1 day' then interval '15 minutes' else interval '15 seconds' end)
 order by polled nulls first limit 3 for update skip locked loop
  if p.poll_id is not null then
   select case when status_code=200 then content::jsonb->'transactions' end into batch
   from net._http_response where id=p.poll_id;
   if jsonb_typeof(batch)='array' then
    for tx in select jsonb_array_elements(batch) loop
     if shadrop_internal.settle_gram_payout(p.id,tx) then continue orders;end if;
    end loop;
    if jsonb_array_length(batch)=100 then p.page_offset:=p.page_offset+100;end if;
   end if;
   update shadrop_internal.gram_payouts set poll_id=null,page_offset=p.page_offset where id=p.id;
  else
   update shadrop_internal.gram_payouts set polled=now(),poll_id=net.http_get(
    url:='https://toncenter.com/api/v3/transactions',params:=jsonb_build_object('account',p.recipient,
    'start_utime',floor(extract(epoch from p.started))-30,'sort','asc','offset',p.page_offset,'limit',100),timeout_milliseconds:=8000) where id=p.id;
  end if;
 end loop orders;
end $$;
revoke all on function shadrop_internal.poll_gram_payouts() from public,anon,authenticated;
select cron.schedule('shadrop-check-payouts','10 seconds','select shadrop_internal.poll_gram_payouts()');
