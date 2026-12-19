alter table public.shadrop_players
 add column blocked boolean not null default false,
 add column block_reason text,
 add column usdt_cents bigint not null default 0 check(usdt_cents between 0 and 9007199254740991);
alter table public.shadrop_transactions add column currency text not null default 'XTR' check(currency in ('XTR','USDT'));
alter table public.shadrop_staff add column valid_after timestamptz not null default '-infinity';
create schema if not exists shadrop_internal;
revoke all on schema shadrop_internal from public,anon,authenticated;
grant usage on schema shadrop_internal to authenticated;
create function shadrop_internal.session_ok(since_time timestamptz) returns boolean
 language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.sessions s where s.user_id=(select auth.uid())
  and s.id=((select auth.jwt())->>'session_id')::uuid and s.created_at>since_time)
$$;
revoke all on function shadrop_internal.session_ok(timestamptz) from public,anon;
grant execute on function shadrop_internal.session_ok(timestamptz) to authenticated;
alter policy staff_read_own_membership on public.shadrop_staff using
 (user_id=(select auth.uid()) and active and shadrop_internal.session_ok(valid_after));
create function shadrop_internal.expire_staff() returns trigger language plpgsql set search_path='' as $$
begin
 if new.active<>old.active then new.valid_after=clock_timestamp(); end if;
 return new;
end $$;
create trigger expire_staff before update of active on public.shadrop_staff for each row execute function shadrop_internal.expire_staff();

create table public.shadrop_settings(
 id boolean primary key default true check(id), maintenance boolean not null default false,
 notice text not null default 'Обновляем SHADROP. Зайдите позже.' check(length(notice)<=240)
);
insert into public.shadrop_settings default values;
create table public.shadrop_sessions(
 token_hash text primary key,telegram_id bigint not null references public.shadrop_players,
 expires_at timestamptz not null default now()+interval '8 hours'
);
create index shadrop_expiry on public.shadrop_sessions(expires_at);
create index shadrop_session_owner on public.shadrop_sessions(telegram_id);
create table public.shadrop_tickets(
 id bigint generated always as identity primary key,
 telegram_id bigint not null references public.shadrop_players,
 subject text not null check(length(subject) between 1 and 100),
 status text not null default 'open' check(status in ('open','progress','waiting','closed')),
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create index player_tickets on public.shadrop_tickets(telegram_id,updated_at desc);
create index inbox_order on public.shadrop_tickets(updated_at desc);
create table public.shadrop_messages(
 id bigint generated always as identity primary key, ticket_id bigint not null references public.shadrop_tickets,
 agent uuid, body text not null check(length(body) between 1 and 2000),
 created_at timestamptz not null default now()
);
create index ticket_thread on public.shadrop_messages(ticket_id,id);
create table public.shadrop_actions(
 request_id uuid primary key,actor uuid not null,telegram_id bigint references public.shadrop_players,
 kind text not null,detail text not null,created_at timestamptz not null default now()
);
create index player_audit on public.shadrop_actions(telegram_id,created_at desc);
create table public.shadrop_gift_catalog(code text primary key,name text not null,price bigint not null);
insert into public.shadrop_gift_catalog values
 ('5170145012310081615','Сердце',15),('5170233102089322756','Мишка',15),('5170250947678437525','Подарок',25),
 ('5168103777563050263','Роза',25),('5170144170496491616','Торт',50),('5170314324215857265','Букет',50),
 ('5170564780938756245','Ракета',50),('5168043875654172773','Кубок',100),('5170690322832818290','Кольцо',100),
 ('5170521118301225164','Алмаз',100);
do $$
declare t text;
begin
 foreach t in array array['shadrop_settings','shadrop_sessions','shadrop_tickets','shadrop_messages','shadrop_actions','shadrop_gift_catalog'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on public.%I from public,anon,authenticated',t);
  execute format('grant select,insert,update,delete on public.%I to service_role',t);
  if t<>'shadrop_sessions' then
   execute format('grant select on public.%I to authenticated',t);
   execute format('create policy staff_view on public.%I for select to authenticated using ((select public.shadrop_has_access(false)))',t);
  end if;
 end loop;
end $$;
grant insert on public.shadrop_transactions,public.shadrop_inventory to service_role;
grant usage on sequence public.shadrop_transactions_id_seq,public.shadrop_inventory_id_seq,public.shadrop_tickets_id_seq,public.shadrop_messages_id_seq to service_role;

create function public.shadrop_admin_action(actor_id uuid, cmd jsonb)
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
  update public.shadrop_players set usdt_cents=usdt_cents+cents where telegram_id=tid;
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

create function public.shadrop_player_request(session_hash text,cmd jsonb,identity_data jsonb default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 tid bigint; op text:=cmd->>'action'; ticket public.shadrop_tickets; result jsonb:='{}';
 p public.shadrop_players; cfg public.shadrop_settings; ticket_key bigint:=(cmd->>'ticket')::bigint;
begin
 if identity_data is not null then
  tid:=(identity_data->>'tid')::bigint;
  perform public.shadrop_launch(tid,identity_data->>'uname',identity_data->>'fname',identity_data->>'photo',identity_data->>'fingerprint');
  delete from public.shadrop_sessions where expires_at<=now();
  insert into public.shadrop_sessions(token_hash,telegram_id) values(session_hash,tid);
 else
  select telegram_id into tid from public.shadrop_sessions where token_hash=session_hash and expires_at>now();
  if not found then raise exception 'expired'; end if;
 end if;
 select * into strict p from public.shadrop_players where telegram_id=tid;
 select * into strict cfg from public.shadrop_settings;
 result:=jsonb_build_object('blocked',p.blocked,'reason',p.block_reason,'maintenance',cfg.maintenance,'notice',cfg.notice);
 if op='state' then
  if p.blocked or cfg.maintenance then return result;end if;
  return result||jsonb_build_object('user',to_jsonb(p)-'block_reason','balance',p.balance,
   'items',coalesce((select jsonb_agg(to_jsonb(g) order by g.id desc) from public.shadrop_inventory g where g.telegram_id=tid),'[]'::jsonb),
   'history',coalesce((select jsonb_agg(to_jsonb(t)) from (select type,amount,currency,created_at as date from public.shadrop_transactions where telegram_id=tid order by id desc limit 100)t),'[]'::jsonb));
 end if;
 if op not in ('tickets','new','message') or op is null then raise exception 'invalid action';end if;
 if op in ('new','message') then
  perform pg_advisory_xact_lock(tid);
  if exists(select from public.shadrop_messages m join public.shadrop_tickets t on m.ticket_id=t.id
    where t.telegram_id=tid and agent is null and m.created_at>clock_timestamp()-interval '2 seconds') then raise exception 'slow';end if;
 end if;
 if op='new' then
  if (select count(*) from public.shadrop_tickets where telegram_id=tid and status<>'closed')>=5 then raise exception 'limit';end if;
  insert into public.shadrop_tickets(telegram_id,subject) values(tid,trim(cmd->>'subject')) returning id into ticket_key;
 end if;
 if ticket_key is not null then
  select * into ticket from public.shadrop_tickets where id=ticket_key and telegram_id=tid for update;
  if not found then raise exception 'ticket';end if;
 end if;
 if op in ('new','message') then
  if ticket.id is null or ticket.status='closed' then raise exception 'closed';end if;
  insert into public.shadrop_messages(ticket_id,body) values(ticket.id,trim(cmd->>'body'));
  update public.shadrop_tickets set updated_at=clock_timestamp(),status=case when status='waiting' then 'open' else status end where id=ticket.id;
 end if;
 return jsonb_build_object('ticket',ticket_key,'tickets',coalesce((select jsonb_agg(jsonb_build_object('id',id,'subject',subject,'status',status,'updated_at',updated_at) order by updated_at desc) from public.shadrop_tickets where telegram_id=tid),'[]'::jsonb),
 'messages',coalesce((select jsonb_agg(jsonb_build_object('id',id,'staff',agent is not null,'body',body,'created_at',created_at) order by id) from public.shadrop_messages where ticket_id=ticket_key),'[]'::jsonb));
end $$;
revoke all on function public.shadrop_player_request(text,jsonb,jsonb),public.shadrop_admin_action(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.shadrop_player_request(text,jsonb,jsonb),public.shadrop_admin_action(uuid,jsonb) to service_role;
