-- Staged only. Provision receiver:<numeric Telegram ID> in market_auth separately.
create table shadrop_internal.received_nfts(
 nft bigint primary key, receiver bigint not null, message_id bigint not null,
 sender bigint, slug text not null, code text not null, received timestamptz not null,
 status text not null default 'review', price bigint, unique(receiver,message_id)
);
revoke all on shadrop_internal.received_nfts from public,anon,authenticated;
create function public.shadrop_receive_nft(secret text, receiver_id bigint, sender_id bigint,
 message_id_in bigint,nft_id bigint,slug_in text,code_in text,received_at timestamptz)
returns text language plpgsql security definer set search_path='' as $$
declare since timestamptz; v bigint; op text:='telegram-nft:'||nft_id;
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
 perform 1 from public.shadrop_players where telegram_id=sender_id and not blocked for update;
 if not found then return 'review';end if;
 select stars into v from shadrop_internal.nft_prices where code=code_in;
 if v is null or v<=0 then return 'review';end if;
 insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price)
 select sender_id,op,c.name,c.collection,c.image,v from shadrop_internal.upgrade_catalog c where c.code=code_in;
 if not found then raise exception 'catalog';end if;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(sender_id,op,'nft_in',v,'XTR');
 update shadrop_internal.received_nfts set status='inventory',price=v where nft=nft_id;
 return 'inventory';
end $$;
revoke all on function public.shadrop_receive_nft(text,bigint,bigint,bigint,bigint,text,text,timestamptz) from public;
grant execute on function public.shadrop_receive_nft(text,bigint,bigint,bigint,bigint,text,text,timestamptz) to anon,authenticated;
