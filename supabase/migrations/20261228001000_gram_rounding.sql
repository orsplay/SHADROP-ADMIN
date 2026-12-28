CREATE OR REPLACE FUNCTION public.shadrop_market_invoice(session_key text, sender_raw text, receiver_raw text, units integer, amount_nano bigint, memo_hash text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare credit numeric; price bigint; player bigint; invoice uuid:=gen_random_uuid();
begin
 select telegram_id into player from public.shadrop_sessions
 where token_hash=session_key and expires_at>now();
 select ton_micro into price from shadrop_internal.fx_quotes where traded_at>now()-interval '5 minutes';
 if price is null or amount_nano is null or amount_nano not between 100000000 and 99999999999999
    or units is null or units not between 1 and 10000 then return null; end if;
 -- Older clients quote whole stars by truncation. Always store the server's nearest integer.
 credit:=div(amount_nano::numeric*price+7500000000000,15000000000000);
 if credit not between 1 and 10000 or units not in
    (credit,div(amount_nano::numeric*price,15000000000000)) then return null; end if;
 perform 1 from public.shadrop_players where telegram_id=player and not blocked for update;
 if not found or exists(select from public.shadrop_settings where maintenance)
  or sender_raw !~ '^0:[0-9a-f]{64}$' or receiver_raw !~ '^0:[0-9a-f]{64}$' or sender_raw=receiver_raw
  or (select count(*) from shadrop_internal.gram_orders where uid=player and created_at>now()-interval '1 minute')>=5
 then return null; end if;
 insert into shadrop_internal.gram_orders(id,body_hash,uid,sender,receiver,nano,stars,ton_micro)
 values(invoice,memo_hash,player,sender_raw,receiver_raw,amount_nano,credit::integer,price);
 return invoice;
end $function$;

CREATE OR REPLACE FUNCTION shadrop_internal.wallet_page(pid bigint, params jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with events as (
 select 't'||id ref,created_at,type kind,
 case when type in ('deposit','credit','gram_in','stars_in','gift_in','nft_in','usdt_in','rub_in') then 'in'
 when type in ('withdraw','withdrawal','gram_out','stars_out','gift_out','nft_out','usdt_out','rub_out') then 'out' else 'other' end category,
 amount::numeric*case currency when 'THIRD' then 1 when 'USDT' then 2 else 3 end thirds,
 null::bigint cost,case when type='gram_in' then (
   select replace(trim_scale(o.nano::numeric / 1000000000)::text,'.',',') || ' GRAM'
   from shadrop_internal.gram_orders o
   where o.uid=pid and o.paid_at is not null and 'gram:'||o.id=t.operation_id
 ) end title,'paid' status
 from public.shadrop_transactions t where telegram_id=pid and type not in ('stake','win')
 union all
 select 'w'||id,created_at,'withdrawal','out',-amount_thirds,null,method,status
 from public.shadrop_withdrawals where telegram_id=pid
 union all
 select 'r'||r.request,r.created_at,'upgrade','games',case when r.won then r.target else 0 end,r.stake,c.name,
 case when r.won then 'won' else 'lost' end
 from shadrop_internal.rounds r left join shadrop_internal.upgrade_catalog c on c.code=r.gift where r.player=pid
 union all
 select 'c'||o.request,o.created_at,o.slug,'games',g.total,o.cost,g.names,'opened'
 from shadrop_internal.case_orders o cross join lateral (
 select sum(c.price*3) total,string_agg(c.name,', ') names from jsonb_array_elements(o.prizes) j
 join shadrop_internal.upgrade_catalog c on c.code=j->>'code'
 ) g where o.player=pid
), page as (
 select * from events where (params->>'filter'='all' or category=params->>'filter')
 and (params->>'before' is null or (created_at,ref)<((params->>'before')::timestamptz,params->>'ref'))
 order by created_at desc,ref desc limit 21
)
select jsonb_build_object('entries',coalesce(jsonb_agg(page order by created_at desc,ref desc),'[]')) from page
$function$;
