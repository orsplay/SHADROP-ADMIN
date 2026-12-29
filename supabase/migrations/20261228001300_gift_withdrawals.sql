-- Delivery invoices are separate from deposits. Only the bot may settle them.
create table shadrop_internal.delivery_bills(
 id uuid primary key default gen_random_uuid(), player bigint not null, inventory bigint not null,
 item jsonb not null, created_at timestamptz not null default now(), checkout text unique,
 reserved_until timestamptz, charge text unique, paid_at timestamptz, refunded_at timestamptz
);
create index delivery_player on shadrop_internal.delivery_bills(player,created_at);
create index delivery_hold on shadrop_internal.delivery_bills(inventory) where paid_at is null;
create table shadrop_internal.nft_payouts(
 id bigint primary key references public.shadrop_withdrawals,
 bill uuid not null unique references shadrop_internal.delivery_bills,
 item jsonb not null, slug text, actor uuid, started timestamptz, finished timestamptz
);
revoke all on shadrop_internal.delivery_bills,shadrop_internal.nft_payouts from public,anon,authenticated;

-- Short hold between Telegram pre-checkout and successful_payment. Expires without a worker.
create function shadrop_internal.delivery_hold() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if exists(select from shadrop_internal.delivery_bills where inventory=old.id and paid_at is null and reserved_until>now())
 then raise exception 'delivery reserved';end if;
 if tg_op='DELETE' then return old;end if;
 return new;
end $$;
create trigger delivery_hold before delete or update of telegram_id,gift_id on public.shadrop_inventory
 for each row execute function shadrop_internal.delivery_hold();

do $migration$
declare src text:=pg_get_functiondef('public.shadrop_player_request'::regproc);
 anchor text:='if op=''wallet'' then';
begin
 if strpos(src,anchor)=0 then raise exception 'missing wallet';end if;
 execute replace(src,anchor,$branch$
 if op='nft_invoice' then
  if p.blocked or cfg.maintenance or (select nft from public.shadrop_project order by revision desc limit 1) is distinct from 'manual'
   then raise exception 'closed';end if;
  declare g public.shadrop_inventory; invoice uuid;
  begin
   perform 1 from public.shadrop_players where telegram_id=tid for update;
   select * into strict g from public.shadrop_inventory where telegram_id=tid and id=(cmd->>'inventory')::bigint;
   if (select count(*) from shadrop_internal.delivery_bills where player=tid and created_at>now()-interval '1 minute')>=5
    then raise exception 'slow';end if;
   insert into shadrop_internal.delivery_bills(player,inventory,item) values(tid,g.id,to_jsonb(g)) returning id into invoice;
   return jsonb_build_object('id',invoice,'name',g.name,'fee',25);
  end;
 end if;
 $branch$||anchor);
end $migration$;

create function public.shadrop_delivery_payment(op text,amount integer,payload uuid,payer bigint,event_key text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare b shadrop_internal.delivery_bills; g public.shadrop_inventory; wid bigint; missing boolean;
begin
 select * into b from shadrop_internal.delivery_bills where id=payload and player=payer and amount=25 for update;
 if not found or nullif(trim(event_key),'') is null then return 'false';end if;
 if op='checkout' then
  if b.charge is not null or b.created_at<now()-interval '15 minutes' or (b.checkout is not null and b.checkout<>event_key)
   or (select nft from public.shadrop_project order by revision desc limit 1) is distinct from 'manual'
   or exists(select from public.shadrop_settings where maintenance)
   or not exists(select from public.shadrop_players where telegram_id=payer and not blocked)
   then return 'false';end if;
  perform 1 from public.shadrop_inventory where telegram_id=payer and id=b.inventory and gift_id=b.item->>'gift_id' for update;
  if not found or exists(select from shadrop_internal.delivery_bills where inventory=b.inventory and id<>b.id
   and paid_at is null and reserved_until>now()) then return 'false';end if;
  update shadrop_internal.delivery_bills set checkout=event_key,reserved_until=now()+interval '10 minutes' where id=b.id;
  return 'true';
 elsif op='paid' then
  if b.charge is not null then return to_jsonb(b.charge=event_key);end if;
  if b.checkout is null then return 'false';end if;
  update shadrop_internal.delivery_bills set charge=event_key,paid_at=now() where id=b.id;
  delete from public.shadrop_inventory where telegram_id=payer and id=b.inventory and gift_id=b.item->>'gift_id' returning * into g;
  missing:=not found;
  if missing then g:=jsonb_populate_record(null::public.shadrop_inventory,b.item);end if;
  insert into public.shadrop_withdrawals(telegram_id,amount_thirds,method)
   values(payer,greatest(1,g.price*3),'NFT') returning id into wid;
  insert into shadrop_internal.nft_payouts(id,bill,item,slug)
   values(wid,b.id,to_jsonb(g),(select slug from shadrop_internal.received_nfts where sender=payer and 'telegram-nft:'||nft=g.gift_id limit 1));
  -- Late payment after the hold expired. Never issue an item twice.
  if missing then update public.shadrop_withdrawals set status='rejected' where id=wid;end if;
  return 'true';
 elsif op='refund' and b.charge=event_key then
  if b.refunded_at is not null then return 'true';end if;
  update shadrop_internal.delivery_bills set refunded_at=now() where id=b.id;
  select w.id into wid from public.shadrop_withdrawals w join shadrop_internal.nft_payouts n using(id)
   where n.bill=b.id and w.status='pending' for update of w;
  if found then
   select (jsonb_populate_record(null::public.shadrop_inventory,n.item)).* into strict g from shadrop_internal.nft_payouts n where n.id=wid;
   insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price,acquired_at)
    values(payer,g.gift_id,g.name,g.collection,g.image,g.price,g.acquired_at);
   update public.shadrop_withdrawals set status='rejected' where id=wid;
  end if;
  return 'true';
 end if;
 return 'false';
end $$;
revoke all on function public.shadrop_delivery_payment from public,anon,authenticated;
grant execute on function public.shadrop_delivery_payment to service_role;

create function public.shadrop_manage_nft(wid bigint,decision text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.shadrop_withdrawals; n shadrop_internal.nft_payouts; b shadrop_internal.delivery_bills;
begin
 if public.shadrop_has_access(true) is not true then raise exception 'denied';end if;
 select d.* into strict b from shadrop_internal.delivery_bills d join shadrop_internal.nft_payouts a on a.bill=d.id where a.id=wid for update of d;
 select * into strict w from public.shadrop_withdrawals where id=wid and method='NFT' and telegram_id=b.player for update;
 if decision='approve' and w.status='pending' and b.refunded_at is null then
  update shadrop_internal.nft_payouts set actor=auth.uid(),started=now() where id=wid;
  update public.shadrop_withdrawals set status='processing' where id=wid returning * into w;
 elsif decision='paid' and w.status='processing' and b.refunded_at is null then
  update shadrop_internal.nft_payouts set actor=auth.uid(),finished=now() where id=wid;
  update public.shadrop_withdrawals set status='paid' where id=wid returning * into w;
 elsif decision is distinct from 'show' then raise exception 'state';end if;
 select * into strict n from shadrop_internal.nft_payouts where id=wid;
 return jsonb_build_object('recipient',w.telegram_id,'status',w.status,'slug',n.slug,'charge',b.charge,'refunded',b.refunded_at is not null);
end $$;
revoke all on function public.shadrop_manage_nft from public,anon;
grant execute on function public.shadrop_manage_nft to authenticated;

create view shadrop_internal.delivery_models with (security_barrier=true) as
 select n.id wid,n.item->>'name' item_name,n.item->>'collection' collection,n.item->>'image' image,
 case when b.refunded_at is not null then 'Возврат комиссии Telegram' when w.status='rejected' then 'Проверьте возврат 25 ⭐' else 'Комиссия 25 Telegram Stars' end note
 from shadrop_internal.nft_payouts n join shadrop_internal.delivery_bills b on n.bill=b.id
 join public.shadrop_withdrawals w on w.id=n.id where (select public.shadrop_has_access(false));
revoke all on shadrop_internal.delivery_models from public,anon;
grant select on shadrop_internal.delivery_models to authenticated;

do $history$
declare src text;
begin
 src:=pg_get_functiondef('shadrop_internal.wallet_page'::regproc);
 src:=replace(src,$a$select 'w'||id,created_at,'withdrawal','out',-amount_thirds,null,method,status$a$,
 $a$select 'w'||w.id,w.created_at,case when n.id is null then 'withdrawal' else 'nft_out' end,'out',-w.amount_thirds,null,
 case when n.id is null then w.method else concat_ws(' · ',nullif(n.item->>'collection',''),n.item->>'name','25 Telegram Stars') end,w.status$a$);
 src:=replace(src,'from public.shadrop_withdrawals where telegram_id=pid',
 'from public.shadrop_withdrawals w left join shadrop_internal.nft_payouts n using(id) where w.telegram_id=pid');
 if strpos(src,'25 Telegram Stars')=0 or strpos(src,'nft_payouts n')=0 then raise exception 'wallet history';end if;
 execute src;
 src:=pg_get_functiondef('public.shadrop_payments'::regproc);
 src:=replace(src,$a$w.created_at,'withdrawal','out'$a$,$a$w.created_at,case when d.wid is null then 'withdrawal' else 'nft_out' end,'out'$a$);
 src:=replace(src,'w.method,w.status,null,null,null,null,null from public.shadrop_withdrawals w where',
 'w.method,w.status,null,d.item_name,d.collection,d.image,d.note from public.shadrop_withdrawals w left join shadrop_internal.delivery_models d on d.wid=w.id where');
 if strpos(src,'d.wid is null')=0 or strpos(src,'delivery_models d')=0 then raise exception 'admin history';end if;
 execute src;
end $history$;
