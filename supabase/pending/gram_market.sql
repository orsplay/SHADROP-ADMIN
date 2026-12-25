begin;
-- Shared Coinbase quotes. Fragment purchase basis: 15,000 micro-USD per Star.
create table shadrop_internal.fx_quotes (
 singleton boolean primary key default true check(singleton),
 ton_request bigint, rub_request bigint, requested_at timestamptz,
 ton_micro bigint, traded_at timestamptz, rub numeric, rub_at timestamptz
);
insert into shadrop_internal.fx_quotes default values;
revoke all on shadrop_internal.fx_quotes from public,anon,authenticated;

create function shadrop_internal.fetch_fx() returns void language plpgsql set search_path='' as $$
declare q shadrop_internal.fx_quotes; ticker jsonb; usd_rub numeric; price bigint; traded timestamptz;
begin
 select * into q from shadrop_internal.fx_quotes for update;
 begin
  select content::jsonb into ticker from net._http_response where id=q.ton_request and status_code=200;
  price:=round((ticker->>'price')::numeric*1000000);
  traded:=(ticker->>'time')::timestamptz;
  if price>0 and traded between now()-interval '5 minutes' and now()
     and (q.traded_at is null or traded>=q.traded_at) then
   update shadrop_internal.fx_quotes set ton_micro=price,traded_at=traded;
  end if;
 exception when data_exception then raise warning 'Invalid Coinbase ticker'; end;
 begin
  select (content::jsonb#>>'{data,rates,RUB}')::numeric into usd_rub from net._http_response
   where id=q.rub_request and status_code=200;
  if usd_rub>0 and usd_rub<100000 then
   update shadrop_internal.fx_quotes set rub=usd_rub,rub_at=q.requested_at;
  end if;
 exception when data_exception then raise warning 'Invalid Coinbase USD/RUB'; end;
 update shadrop_internal.fx_quotes set requested_at=now(),
  ton_request=net.http_get(url:='https://api.exchange.coinbase.com/products/TON-USD/ticker',timeout_milliseconds:=8000),
  rub_request=net.http_get(url:='https://api.coinbase.com/v2/exchange-rates?currency=USD',timeout_milliseconds:=8000);
end $$;
revoke all on function shadrop_internal.fetch_fx() from public,anon,authenticated;
select cron.schedule('shadrop-fx','30 seconds','select shadrop_internal.fetch_fx()');
select shadrop_internal.fetch_fx();

create function public.shadrop_rates() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'starMicro',15000,
 'tonMicro',case when traded_at>now()-interval '5 minutes' then ton_micro end,
 'rub',case when rub_at>now()-interval '5 minutes' then rub end,
 'ttl',greatest(0,floor(extract(epoch from traded_at+interval '5 minutes'-now())*1000)))
 from shadrop_internal.fx_quotes
$$;
revoke all on function public.shadrop_rates() from public,anon,authenticated;
grant execute on function public.shadrop_rates() to service_role;

alter table shadrop_internal.gram_orders add column ton_micro bigint;
create function public.shadrop_market_invoice(session_key text, sender_raw text, receiver_raw text, units integer, amount_nano bigint, memo_hash text)
returns uuid language plpgsql security definer set search_path='' as $$
declare price bigint; player bigint; invoice uuid:=gen_random_uuid();
begin
 select telegram_id into player from public.shadrop_sessions
 where token_hash=session_key and expires_at>now();
 select ton_micro into price from shadrop_internal.fx_quotes where traded_at>now()-interval '5 minutes';
 if price is null or amount_nano not between 1 and 99999999999999
    or units<>floor(amount_nano::numeric*price/15000000000000) then return null; end if;
 perform 1 from public.shadrop_players where telegram_id=player and not blocked for update;
 if not found or exists(select from public.shadrop_settings where maintenance)
  or sender_raw !~ '^0:[0-9a-f]{64}$' or receiver_raw !~ '^0:[0-9a-f]{64}$' or sender_raw=receiver_raw
  or units not between 10 and 10000
  or (select count(*) from shadrop_internal.gram_orders where uid=player and created_at>now()-interval '1 minute')>=5
 then return null; end if;
 insert into shadrop_internal.gram_orders(id,body_hash,uid,sender,receiver,nano,stars,ton_micro)
 values(invoice,memo_hash,player,sender_raw,receiver_raw,amount_nano,units,price);
 return invoice;
end $$;
revoke all on function public.shadrop_market_invoice(text,text,text,integer,bigint,text) from public,anon,authenticated;
grant execute on function public.shadrop_market_invoice(text,text,text,integer,bigint,text) to service_role;
commit;
