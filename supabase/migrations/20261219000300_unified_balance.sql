begin;
-- 1 unit = 1/3 star = 1/2 USD cent. Only balance_thirds is writable.
lock table public.shadrop_players in access exclusive mode;
alter table public.shadrop_players rename column balance to balance_thirds;
update public.shadrop_players set balance_thirds=3*balance_thirds+2*usdt_cents;
-- Read-only projections for previous clients.
alter table public.shadrop_players drop column usdt_cents,
 add column balance bigint generated always as (balance_thirds/3) stored,
 add column usdt_cents bigint generated always as (balance_thirds/2) stored;
create or replace function public.shadrop_admin_action(actor_id uuid, cmd jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 op text:=cmd->>'action'; tid bigint:=(cmd->>'player')::bigint; rid uuid:=(cmd->>'request')::uuid;
 reason text:=left(trim(coalesce(cmd->>'reason','')),240); cents bigint; item public.shadrop_gift_catalog;
 ticket public.shadrop_tickets; is_owner boolean; detail_text text;
begin
 select role='owner' into is_owner from public.shadrop_staff where user_id=actor_id and active for share;
 if not found or (not is_owner and op not in ('reply','status')) then raise exception 'forbidden'; end if;
 perform pg_advisory_xact_lock(hashtextextended(rid::text,0));
 if exists(select from public.shadrop_actions where request_id=rid) then return '{"ok":true,"duplicate":true}'; end if;
 if op in ('credit','gift','block') then
  perform 1 from public.shadrop_players where telegram_id=tid for update;
  if not found then raise exception 'player'; end if;
 end if;
 case op
 when 'credit' then
  cents:=(cmd->>'cents')::bigint;
  if cents is null or cents<1 or cents>100000000 or reason='' then raise exception 'amount'; end if;
  update public.shadrop_players set balance_thirds=balance_thirds+2*cents where telegram_id=tid;
  insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency) values(tid,rid::text,'admin_credit',cents,'USDT');
  detail_text:=(cents::numeric/100)::numeric(14,2)::text||' USDT · '||reason;
 when 'gift' then
  select * into strict item from public.shadrop_gift_catalog where code=cmd->>'code';
  insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price)
   values(tid,rid::text,item.name,'SHADROP','catalog_export/Gift_'||item.code||'/base.webp',item.price);
  detail_text:=item.name||' · '||reason;
 when 'block' then
  if (cmd->>'blocked')::boolean and reason='' then raise exception 'reason'; end if;
  update public.shadrop_players set blocked=(cmd->>'blocked')::boolean,
   block_reason=case when (cmd->>'blocked')::boolean then reason end where telegram_id=tid;
  detail_text:=case when (cmd->>'blocked')::boolean then 'Блокировка · '||reason else 'Разблокировка' end;
 when 'maintenance' then
  update public.shadrop_settings set maintenance=(cmd->>'enabled')::boolean,
   notice=coalesce(nullif(reason,''),'Обновляем SHADROP. Зайдите позже.');
  tid:=null;
  detail_text:=case when (cmd->>'enabled')::boolean then 'Начало технических работ' else 'Возобновление работы' end;
 when 'reply','status' then
  select * into strict ticket from public.shadrop_tickets where id=(cmd->>'ticket')::bigint for update;
  tid:=ticket.telegram_id;
  if op='reply' then
   if ticket.status='closed' then raise exception 'closed';end if;
   insert into public.shadrop_messages(ticket_id,agent,body) values(ticket.id,actor_id,trim(cmd->>'body'));
  end if;
  update public.shadrop_tickets set updated_at=clock_timestamp(),
   status=case when op='reply' then 'waiting' else cmd->>'status' end where id=ticket.id;
  detail_text:='#'||ticket.id||' '||coalesce(cmd->>'status','');
 else raise exception 'invalid action';
 end case;
 insert into public.shadrop_actions values(rid,actor_id,tid,op,detail_text,now());
 return '{"ok":true}';
end $$;
commit;
