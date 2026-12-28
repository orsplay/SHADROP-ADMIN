create or replace function public.shadrop_market_invoice(session_key text, sender_raw text, receiver_raw text, units integer, amount_nano bigint, memo_hash text)
returns uuid language plpgsql security definer set search_path='' as $$
declare price bigint; player bigint; invoice uuid:=gen_random_uuid();
begin
 select telegram_id into player from public.shadrop_sessions
 where token_hash=session_key and expires_at>now();
 select ton_micro into price from shadrop_internal.fx_quotes where traded_at>now()-interval '5 minutes';
 if price is null or amount_nano not between 100000000 and 99999999999999
    or units<>floor(amount_nano::numeric*price/15000000000000) then return null; end if;
 perform 1 from public.shadrop_players where telegram_id=player and not blocked for update;
 if not found or exists(select from public.shadrop_settings where maintenance)
  or sender_raw !~ '^0:[0-9a-f]{64}$' or receiver_raw !~ '^0:[0-9a-f]{64}$' or sender_raw=receiver_raw
  or units not between 1 and 10000
  or (select count(*) from shadrop_internal.gram_orders where uid=player and created_at>now()-interval '1 minute')>=5
 then return null; end if;
 insert into shadrop_internal.gram_orders(id,body_hash,uid,sender,receiver,nano,stars,ton_micro)
 values(invoice,memo_hash,player,sender_raw,receiver_raw,amount_nano,units,price);
 return invoice;
end $$;
