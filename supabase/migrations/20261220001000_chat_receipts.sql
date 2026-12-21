alter table public.shadrop_tickets add column player_read_id bigint not null default 0;

create or replace function public.shadrop_player_request(session_hash text,cmd jsonb,identity_data jsonb default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 last_claim timestamptz; reward bigint; turnover numeric; tid bigint; op text:=cmd->>'action'; ticket public.shadrop_tickets; result jsonb:='{}';
 rules public.shadrop_project; p public.shadrop_players; cfg public.shadrop_settings; ticket_key bigint:=(cmd->>'ticket')::bigint;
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
 if op='reveal_win' then
  update shadrop_internal.rounds set announced=true
   where player=tid and request=(cmd->>'request')::uuid and won and not announced;
  return '{}'::jsonb;
 end if;
 if op in ('state','daily','sell','upgrade') then
  select * into strict rules from public.shadrop_project order by revision desc limit 1;
  if (op='daily' and not rules.daily) or (op='sell' and not rules.sale) then raise exception 'disabled';end if;
  if op='upgrade' and not exists(select 1 from shadrop_internal.rounds where player=tid and request=(cmd->>'request')::uuid) then
   if not rules.upgrade or (cmd->>'inventory' is not null and not rules.gift_upgrade)
    or (cmd->>'stake')::bigint < rules.stake_min::bigint*3
    or (cmd->>'stake')::bigint > rules.stake_max::bigint*3 then raise exception 'disabled';end if;
  end if;
 end if;
 if op='daily' then
  perform 1 from public.shadrop_players where telegram_id=tid and not blocked for update;
  if not found or (select maintenance from public.shadrop_settings for share) then
   return public.shadrop_player_request(session_hash,'{"action":"state"}'::jsonb);
  end if;
  select max(created_at) into last_claim from public.shadrop_transactions where telegram_id=tid and type='level_reward';
  if last_claim is null or last_claim+interval '24 hours'<=now() then
   select coalesce(sum(stake),0)/3.0 into turnover from shadrop_internal.rounds where player=tid;
   select stars into strict reward from (values (0,25),(2,40),(6,60),(9,80),(19,100),(34,150),(49,200),(74,300),(99,500)) t(k,stars)
    where turnover>=100*k*k+19900*k*(k-1)/9702 order by k desc limit 1;
   update public.shadrop_players set balance_thirds=balance_thirds+3*reward where telegram_id=tid;
   insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
   values(tid,'daily:'||gen_random_uuid(),'level_reward',reward,'XTR');
  end if;
  return public.shadrop_player_request(session_hash,'{"action":"state"}'::jsonb);
 end if;
 if op='sell' then
  result:=public.shadrop_sell(tid,(cmd->>'inventory')::bigint);
  return result||public.shadrop_player_request(session_hash,'{"action":"state"}'::jsonb);
 end if;
 if op='upgrade' then
  result:=public.shadrop_upgrade(tid,cmd);
  return result||public.shadrop_player_request(session_hash,'{"action":"state"}'::jsonb);
 end if;
 select * into strict p from public.shadrop_players where telegram_id=tid;
 select * into strict cfg from public.shadrop_settings;
 result:=jsonb_build_object('blocked',p.blocked,'reason',p.block_reason,'maintenance',cfg.maintenance,'notice',cfg.notice);
 if op='state' then
  if p.blocked or cfg.maintenance then return result;end if;
  select result||jsonb_build_object('stats',jsonb_build_object(
   'games',count(*),'wins',count(*) filter(where won),
   'turnover',coalesce(sum(stake),0)/3.0,'best',coalesce(max(target) filter(where won),0)/3.0,
   'bestMultiplier',coalesce(max(target::numeric/stake) filter(where won),0),
   'bestImage',(array_agg(c.image order by target desc,created_at desc) filter(where won))[1],
   'bestName',(array_agg(c.name order by target desc,created_at desc) filter(where won))[1]
  )) into result from shadrop_internal.rounds r left join shadrop_internal.upgrade_catalog c on c.code=r.gift where r.player=tid;
  select max(created_at) into last_claim from public.shadrop_transactions where telegram_id=tid and type='level_reward';
  return result||jsonb_build_object('rules',jsonb_build_object('upgrade',rules.upgrade,'gift_upgrade',rules.gift_upgrade,
   'sale',rules.sale,'daily',rules.daily,'stake_min',rules.stake_min,'stake_max',rules.stake_max),'now',floor(extract(epoch from now())*1000),
   'nextAt',coalesce(ceil(extract(epoch from last_claim+interval '24 hours')*1000),0),'user',to_jsonb(p)-'block_reason','balance',p.balance,
   'items',coalesce((select jsonb_agg(to_jsonb(g) order by g.id desc) from public.shadrop_inventory g where g.telegram_id=tid),'[]'::jsonb),
   'history',coalesce((select jsonb_agg(to_jsonb(t)) from (select type,amount,currency,created_at as date from public.shadrop_transactions where telegram_id=tid order by id desc limit 100)t),'[]'::jsonb));
 end if;
 if op='read' then
  update public.shadrop_tickets t set player_read_id=m.id
   from public.shadrop_messages m
   where t.id=ticket_key and t.telegram_id=tid and m.ticket_id=t.id
    and m.id=(cmd->>'message')::bigint and m.agent is not null and t.player_read_id<m.id;
  return '{}'::jsonb;
 end if;
 if op='photo' then
  select jsonb_build_object('photo',m.photo) into result from public.shadrop_messages m
   join public.shadrop_tickets t on m.ticket_id=t.id
   where m.id=(cmd->>'message')::bigint and t.telegram_id=tid and m.has_photo;
  if not found then raise exception 'ticket';end if;
  return result;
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
  if cmd->>'photo' is not null and (select count(*) from public.shadrop_messages m
   join public.shadrop_tickets t on t.id=m.ticket_id where t.telegram_id=tid and m.has_photo
   and m.created_at>now()-interval '24 hours')>=30 then raise exception 'limit';end if;
  insert into public.shadrop_messages(ticket_id,body,photo) values(ticket.id,trim(cmd->>'body'),cmd->>'photo');
  update public.shadrop_tickets set updated_at=clock_timestamp(),status=case when status='waiting' then 'open' else status end where id=ticket.id;
 end if;
 return jsonb_build_object('ticket',ticket_key,'tickets',coalesce((select jsonb_agg(jsonb_build_object('id',id,'subject',subject,'status',status,'updated_at',updated_at) order by updated_at desc) from public.shadrop_tickets where telegram_id=tid),'[]'::jsonb),
 'messages',coalesce((select jsonb_agg(jsonb_build_object('id',id,'photo',has_photo,'staff',agent is not null,'body',body,'created_at',created_at) order by id) from public.shadrop_messages where ticket_id=ticket_key),'[]'::jsonb));
end $$;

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
   insert into public.shadrop_messages(ticket_id,agent,body,photo) values(ticket.id,actor_id,trim(cmd->>'body'),cmd->>'photo');
  end if;
  update public.shadrop_tickets set updated_at=clock_timestamp(),
   status=case when op='reply' then 'waiting' else cmd->>'status' end where id=ticket.id;
  detail_text:='#'||ticket.id||' '||coalesce(cmd->>'status','');
 else raise exception 'invalid action';
 end case;
 insert into public.shadrop_actions values(rid,actor_id,tid,op,detail_text,now());
 return '{"ok":true}';
end $$;
