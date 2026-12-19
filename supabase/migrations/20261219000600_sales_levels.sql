begin;
grant usage on schema shadrop_internal to service_role;
grant select on shadrop_internal.rounds,shadrop_internal.upgrade_catalog to service_role;
create index shadrop_daily_claim on public.shadrop_transactions(telegram_id,created_at desc) where type='level_reward';
create function public.shadrop_sell(tid bigint,item_id bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 op_id text:='sale:'||tid||':'||item_id;
 value_stars bigint;
begin
 perform 1 from public.shadrop_players where telegram_id=tid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then
  return '{"sold":false}'::jsonb;
 end if;
 select amount into value_stars from public.shadrop_transactions
  where telegram_id=tid and operation_id=op_id and type='sale';
 if not found then
  delete from public.shadrop_inventory where telegram_id=tid and id=item_id and price>0 returning price into value_stars;
  if not found then return '{"sold":false}'::jsonb;end if;
  update public.shadrop_players set balance_thirds=balance_thirds+value_stars*3 where telegram_id=tid;
  insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
   values(tid,op_id,'sale',value_stars,'XTR');
 end if;
 return jsonb_build_object('sold',true,'sale_price',value_stars);
end $$;
revoke all on function public.shadrop_sell(bigint,bigint) from public,anon,authenticated;
grant execute on function public.shadrop_sell(bigint,bigint) to service_role;
create or replace function public.shadrop_player_request(session_hash text,cmd jsonb,identity_data jsonb default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 last_claim timestamptz; reward bigint; turnover numeric; tid bigint; op text:=cmd->>'action'; ticket public.shadrop_tickets; result jsonb:='{}';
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
  return result||jsonb_build_object('now',floor(extract(epoch from now())*1000),
   'nextAt',coalesce(ceil(extract(epoch from last_claim+interval '24 hours')*1000),0),'user',to_jsonb(p)-'block_reason','balance',p.balance,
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
commit;
