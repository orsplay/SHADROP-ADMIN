-- Only change new valuations. Existing inventory keeps its issued price.
set local lock_timeout = '4s';
alter table shadrop_internal.portals_prices
 alter column quoted_gram set expression as (floor_gram * 1.02);

create or replace view shadrop_internal.nft_prices as
select c.code,c.name,c.collection,p.floor_gram as portals,t.gram as telegram,
 ceil(least(p.floor_gram,t.gram)*1.02/0.016)::bigint as stars
from shadrop_internal.upgrade_catalog c
left join shadrop_internal.portals_prices p on regexp_replace(lower(p.collection),'[^a-z0-9]','','g')=regexp_replace(lower(c.collection),'[^a-z0-9]','','g')
 and lower(p.model)=lower(c.name) and p.source_at>now()-interval '2 hours'
left join shadrop_internal.tg_floors t on c.code=t.code and t.observed>now()-interval '8 hours'
where left(c.code,4)='nft_';

create or replace function public.shadrop_receive_nft(secret text, receiver_id bigint, sender_id bigint,
 message_id_in bigint,nft_id bigint,slug_in text,code_in text,received_at timestamptz,telegram_nano bigint default null)
returns text language plpgsql security definer set search_path='' as $$
declare since timestamptz; v bigint; market numeric; rate bigint; op text:='telegram-nft:'||nft_id;
begin
 select activated into since from shadrop_internal.market_auth where scope='receiver:'||receiver_id
 and digest=encode(sha256(convert_to(secret,'UTF8')),'hex');
 if since is null then raise exception 'denied';end if;
 if received_at is null or received_at<since or received_at>now()+interval '1 minute' then return 'skip';end if;
 insert into shadrop_internal.received_nfts(nft,receiver,message_id,sender,slug,code,received)
 values(nft_id,receiver_id,message_id_in,sender_id,slug_in,code_in,received_at)
 on conflict do nothing;
 if not found then return 'duplicate';end if;
 if sender_id is null or sender_id=receiver_id or (select maintenance from public.shadrop_settings)
 or (select nft from public.shadrop_project order by revision desc limit 1)='off' then return 'review';end if;
 perform pg_advisory_xact_lock(sender_id);
 perform 1 from public.shadrop_players where telegram_id=sender_id and not blocked and created_at<received_at+interval '1 second' for update;
 if not found then return 'review';end if;
 -- Keep the exact model for display, but value every model at its collection floor.
 perform 1 from shadrop_internal.upgrade_catalog where code=code_in and left(code,4)='nft_';
 if not found then return 'review';end if;
 select least(min(p.portals),min(p.telegram),case when telegram_nano>0 then telegram_nano/1000000000::numeric end)
 into market from shadrop_internal.nft_prices p
 where split_part(p.code,'_',2)=split_part(code_in,'_',2);
 select ton_micro into rate from shadrop_internal.fx_quotes where traded_at between now()-interval '5 minutes' and now();
 if market is null or market<=0 or rate is null or rate<=0 then return 'review';end if;
 v:=ceil(market*1.02*rate/15000)::bigint;
 if v is null or v<=0 then return 'review';end if;
 insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price)
 select sender_id,op,c.name,c.collection,c.image,v from shadrop_internal.upgrade_catalog c where c.code=code_in;
 if not found then raise exception 'catalog';end if;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(sender_id,op,'nft_in',v,'XTR');
 update shadrop_internal.received_nfts set status='inventory',price=v,floor_gram=market,ton_micro=rate where nft=nft_id;
 return 'inventory';
end $$;
