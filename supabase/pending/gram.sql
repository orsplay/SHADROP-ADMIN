-- Mainnet only. Keep the receiver fixed while invoices are outstanding.
create table shadrop_internal.gram_orders (
 id uuid primary key, body_hash text unique not null, uid bigint not null references public.shadrop_players(telegram_id),
 sender text not null, receiver text not null, nano bigint not null check(nano>0),
 stars integer not null check(stars>0), created_at timestamptz not null default now(),
 tx_hash text unique, paid_at timestamptz
);
create index gram_pending on shadrop_internal.gram_orders(receiver,created_at) where tx_hash is null;
revoke all on shadrop_internal.gram_orders from public,anon,authenticated;

create function public.shadrop_gram_invoice(session_key text, sender_raw text, receiver_raw text, units integer, rate integer, memo_hash text)
returns uuid language plpgsql security definer set search_path='' as $$
declare player bigint; invoice uuid:=gen_random_uuid();
begin
 select telegram_id into player from public.shadrop_sessions
 where token_hash=session_key and expires_at>now();
 perform 1 from public.shadrop_players where telegram_id=player and not blocked for update;
 if not found or exists(select from public.shadrop_settings where maintenance)
  or sender_raw !~ '^0:[0-9a-f]{64}$' or receiver_raw !~ '^0:[0-9a-f]{64}$' or sender_raw=receiver_raw
  or units not between 10 and 10000 or rate<=0 or (units::bigint*1000000000)%rate<>0
  or (select count(*) from shadrop_internal.gram_orders where uid=player and created_at>now()-interval '1 minute')>=5
 then return null; end if;
 insert into shadrop_internal.gram_orders(id,body_hash,uid,sender,receiver,nano,stars)
 values(invoice,memo_hash,player,sender_raw,receiver_raw,units::bigint*1000000000/rate,units);
 return invoice;
end $$;
revoke all on function public.shadrop_gram_invoice(text,text,text,integer,integer,text) from public,anon,authenticated;
grant execute on function public.shadrop_gram_invoice(text,text,text,integer,integer,text) to service_role;

-- Only the server's TON Center response reaches this function.
create function shadrop_internal.credit_gram(tx jsonb) returns boolean
language plpgsql set search_path='' as $$
declare m jsonb:=tx->'in_msg'; d jsonb:=tx->'description';
 memo text:=m#>>'{message_content,hash}'; o shadrop_internal.gram_orders;
begin
 if (memo is not null and tx->>'hash' ~ '^[A-Za-z0-9+/]{43}=$'
  and (tx->>'mc_block_seqno')::bigint>0 and tx->>'end_status'='active'
  and d @> '{"aborted":false,"compute_ph":{"success":true}}'
  and (d->'action' is null or d->'action'='null' or d->'action' @> '{"success":true}')
  and m @> '{"bounced":false}'
 ) is not true then return false; end if;
 update shadrop_internal.gram_orders set tx_hash=tx->>'hash',paid_at=to_timestamp((tx->>'now')::bigint)
 where body_hash=memo and tx_hash is null
  and receiver=lower(tx->>'account') and receiver=lower(m->>'destination')
  and sender=lower(m->>'source') and nano::text=m->>'value'
  and to_timestamp((tx->>'now')::bigint) between created_at-interval '30 seconds' and created_at+interval '15 minutes'
 returning * into o;
 if not found then return false; end if;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(o.uid,'gram:'||o.id,'gram_in',o.stars,'XTR');
 update public.shadrop_players set balance_thirds=balance_thirds+o.stars::bigint*3 where telegram_id=o.uid;
 return true;
end $$;
revoke all on function shadrop_internal.credit_gram(jsonb) from public,anon,authenticated;

-- pg_net + pg_cron. A closed browser cannot interrupt reconciliation.
create table shadrop_internal.gram_scan (
 receiver text primary key, request_id bigint, requested timestamptz, page_offset integer default 0,
 since bigint, last_ok timestamptz
);
revoke all on shadrop_internal.gram_scan from public,anon,authenticated;
create function shadrop_internal.poll_gram() returns void language plpgsql set search_path='' as $$
declare scan shadrop_internal.gram_scan; batch jsonb; tx jsonb; first_time bigint;
begin
 insert into shadrop_internal.gram_scan(receiver)
 select distinct receiver from shadrop_internal.gram_orders where tx_hash is null and created_at>now()-interval '24 hours'
 on conflict do nothing;
 for scan in select * from shadrop_internal.gram_scan for update skip locked loop
  if scan.request_id is not null then
   select case when status_code=200 then content::jsonb->'transactions' end into batch
    from net._http_response where id=scan.request_id;
   if not found and scan.requested>now()-interval '1 minute' then continue; end if;
   if jsonb_typeof(batch)='array' then
    for tx in select jsonb_array_elements(batch) loop
     perform shadrop_internal.credit_gram(tx);
    end loop;
    scan.last_ok:=now();
    scan.page_offset:=case when jsonb_array_length(batch)=100 then scan.page_offset+100 else 0 end;
   end if;
  end if;
  select floor(extract(epoch from min(created_at)))::bigint-30 into first_time
   from shadrop_internal.gram_orders where receiver=scan.receiver and tx_hash is null and created_at>now()-interval '24 hours';
  if first_time is null then
   delete from shadrop_internal.gram_scan where receiver=scan.receiver;
   continue;
  end if;
  if scan.page_offset=0 then scan.since:=first_time; end if;
  update shadrop_internal.gram_scan set requested=now(),page_offset=scan.page_offset,
   since=scan.since,last_ok=scan.last_ok,
   request_id=net.http_get(url:='https://toncenter.com/api/v3/transactions',
    params:=jsonb_build_object('account',scan.receiver,'start_utime',scan.since,'sort','asc','offset',scan.page_offset,'limit',100),
    timeout_milliseconds:=8000)
   where receiver=scan.receiver;
 end loop;
end $$;
revoke all on function shadrop_internal.poll_gram() from public,anon,authenticated;
create or replace function public.shadrop_gram_status(session_key text, invoice uuid)
returns text language sql stable security definer set search_path='' as $$
 select case when o.tx_hash is not null then 'paid' else 'pending' end
 from shadrop_internal.gram_orders o join public.shadrop_sessions s on s.telegram_id=o.uid
 where s.token_hash=session_key and s.expires_at>now() and o.id=invoice
$$;
revoke all on function public.shadrop_gram_status(text,uuid) from public,anon,authenticated;
grant execute on function public.shadrop_gram_status(text,uuid) to service_role;
select cron.schedule('shadrop-gram','5 seconds','select shadrop_internal.poll_gram()');

