begin;
create table shadrop_internal.star_orders (
 id uuid primary key default gen_random_uuid(),
 player bigint not null references public.shadrop_players,
 stars integer not null check(stars between 10 and 10000),
 created_at timestamptz not null default now(),
 checkout text unique,
 charge text unique,
 refunded_at timestamptz,
 refund_review boolean not null default false,
 paid_at timestamptz
);
create index star_orders_recent on shadrop_internal.star_orders(player,created_at desc);
revoke all on shadrop_internal.star_orders from public,anon,authenticated;

create function public.shadrop_stars(op text, amount integer, session_key text default null,
 payload uuid default null, payer bigint default null, event_key text default null, pilot bigint default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare uid bigint; ord shadrop_internal.star_orders;
begin
 if amount is null or amount not between 10 and 10000 then return 'false'; end if;
 if op='create' then
  select telegram_id into uid from public.shadrop_sessions where token_hash=session_key and expires_at>now();
  if pilot is null or uid is distinct from pilot then return 'false';end if;
  perform 1 from public.shadrop_players where telegram_id=uid and not blocked for update;
  if not found or exists(select from public.shadrop_settings where maintenance) then return 'false';end if;
  if (select count(*) from shadrop_internal.star_orders where player=uid and created_at>now()-interval '1 minute')>=5 then return 'false';end if;
  insert into shadrop_internal.star_orders(player,stars) values(uid,amount) returning * into ord;
  return to_jsonb(ord.id);
 end if;
 if nullif(event_key,'') is null then return 'false';end if;
 select * into ord from shadrop_internal.star_orders where id=payload and player=payer and stars=amount for update;
 if not found then return 'false';end if;
 if op='checkout' then
  if ord.charge is not null or ord.created_at<=now()-interval '15 minutes'
   or (ord.checkout is not null and ord.checkout<>event_key)
   or exists(select from public.shadrop_settings where maintenance)
   or not exists(select from public.shadrop_players where telegram_id=payer and not blocked)
   then return 'false';end if;
  update shadrop_internal.star_orders set checkout=event_key where id=payload;
  return 'true';
 end if;
 if op='refund' and ord.checkout is not null then
  if ord.charge is not null and ord.charge<>event_key then return 'false';end if;
  if ord.refunded_at is not null then return 'true';end if;
  if ord.paid_at is not null then
   update public.shadrop_players set balance_thirds=balance_thirds-amount::bigint*3
    where telegram_id=payer and balance_thirds>=amount::bigint*3;
   if found then
    insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
     values(payer,'refund:'||payload,'stars_refund',-amount,'XTR');
   else
    update shadrop_internal.star_orders set refund_review=true where id=payload;
   end if;
  end if;
  update shadrop_internal.star_orders set charge=event_key,refunded_at=now() where id=payload;
  return 'true';
 end if;
 if op='paid' and ord.checkout is not null then
  if ord.charge is not null then return to_jsonb(ord.charge=event_key);end if;
  if exists(select from shadrop_internal.star_orders where charge=event_key) then return 'false';end if;
  update shadrop_internal.star_orders set charge=event_key,paid_at=now() where id=payload;
  insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
   values(payer,'stars:'||payload,'stars_in',amount,'XTR');
  update public.shadrop_players set balance_thirds=balance_thirds+amount::bigint*3 where telegram_id=payer;
  return 'true';
 end if;
 return 'false';
end $$;
revoke all on function public.shadrop_stars(text,integer,text,uuid,bigint,text,bigint) from public,anon,authenticated;
grant execute on function public.shadrop_stars(text,integer,text,uuid,bigint,text,bigint) to service_role;
commit;
