begin;
create table public.shadrop_project (
 revision integer primary key check(revision>0),
 changed_at timestamptz not null default now(), changed_by uuid default auth.uid(),
 upgrade boolean not null default true, gift_upgrade boolean not null default true,
 sale boolean not null default true, daily boolean not null default true,
 stake_min integer check(stake_min>0),stake_max integer check(stake_max>0),
 check(stake_min<=stake_max),
 stars text not null default 'manual' check(stars in ('manual','off')),
 gram text not null default 'manual' check(gram in ('manual','off')),
 usdt text not null default 'manual' check(usdt in ('manual','off')),
 gift text not null default 'manual' check(gift in ('manual','off')),
 nft text not null default 'manual' check(nft in ('manual','off'))
);
insert into public.shadrop_project(revision) values(1);
alter table public.shadrop_project enable row level security;
revoke all on public.shadrop_project from public,anon,authenticated,service_role;
grant select on public.shadrop_project to authenticated,service_role;
grant insert(revision,upgrade,gift_upgrade,sale,daily,stake_min,stake_max,stars,gram,usdt,gift,nft) on public.shadrop_project to authenticated;
create policy read_project on public.shadrop_project for select to authenticated using ((select public.shadrop_has_access(true)));
create policy save_project on public.shadrop_project for insert to authenticated with check ((select public.shadrop_has_access(true)) and changed_by=(select auth.uid()));
create function shadrop_internal.check_payout_mode() returns trigger language plpgsql set search_path='' as $$
declare cfg public.shadrop_project; mode text;
begin
 select * into strict cfg from public.shadrop_project order by revision desc limit 1;
 mode:=case lower(trim(new.method)) when 'stars' then cfg.stars when 'xtr' then cfg.stars when 'gram' then cfg.gram
 when 'usd' then cfg.usdt when 'usdt' then cfg.usdt when 'gift' then cfg.gift when 'nft' then cfg.nft end;
 if mode is distinct from 'manual' or new.status<>'pending' then raise exception 'payout unavailable';end if;
 return new;
end $$;
create trigger check_payout_mode before insert on public.shadrop_withdrawals for each row execute function shadrop_internal.check_payout_mode();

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
commit;
