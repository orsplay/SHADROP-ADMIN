begin;
set local lock_timeout='3s';
-- Exact rolling window, starting at rollout. Store RUB once, never trust browser quotes.
create table shadrop_internal.stake_volume(player bigint, played timestamptz, rub numeric not null);
create index stake_volume_expiry on shadrop_internal.stake_volume(played);
create index stake_volume_window on shadrop_internal.stake_volume(player,played);
create table shadrop_internal.stake_lots(
 player bigint references public.shadrop_players(telegram_id) on delete cascade,
 source text check(source in ('balance','gifts')), principal bigint not null check(principal>0),
 rub numeric not null check(rub>0), inventory bigint unique references public.shadrop_inventory(id),
 due timestamptz not null default now()+interval '24 hours',primary key(player,source),
 check((source='gifts')=(inventory is not null))
);
create index stake_due on shadrop_internal.stake_lots(due);
alter table shadrop_internal.reward_account add column daily_units numeric not null default 0 check(daily_units>=0);
revoke all on shadrop_internal.stake_lots,shadrop_internal.stake_volume from public,anon,authenticated,service_role;

create function shadrop_internal.stake_volume_add() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.turnover>coalesce(old.turnover,0) then
  insert into shadrop_internal.stake_volume
   select new.player,now(),(new.turnover-coalesce(old.turnover,0))*.005*rub
   from shadrop_internal.fx_quotes where rub>0;
 end if;
 return new;
end $$;
create trigger stake_games after insert or update of turnover on shadrop_internal.play_days
 for each row execute function shadrop_internal.stake_volume_add();

-- The same inventory row lock serializes checkout and placement.
create function shadrop_internal.stake_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare item_id bigint;
begin
 if tg_table_name='delivery_bills' then
  item_id:=new.inventory;
  perform 1 from public.shadrop_inventory where id=item_id for update;
 else item_id:=old.id;
 end if;
 if exists(select from shadrop_internal.stake_lots where inventory=item_id) then raise exception 'staked';end if;
 return new;
end $$;
create trigger staking_guard before insert or update of checkout on shadrop_internal.delivery_bills
 for each row execute function shadrop_internal.stake_guard();
create trigger staking_owner before update of telegram_id,gift_id on public.shadrop_inventory
 for each row execute function shadrop_internal.stake_guard();

create function shadrop_internal.stake_cap(pid bigint,t timestamptz) returns numeric
language sql stable set search_path='' as $$
 select 100+floor(coalesce(sum(rub),0)/100) from shadrop_internal.stake_volume
 where player=pid and played>t-interval '168 hours' and played<=t
$$;
-- When the limit shrinks, both positions earn in proportion to their size.
create function shadrop_internal.stake_accrue(pid bigint) returns void language plpgsql set search_path='' as $$
declare lot record; total numeric; earned numeric:=0;
begin
 select sum(rub) into total from shadrop_internal.stake_lots where player=pid;
 for lot in select * from shadrop_internal.stake_lots where player=pid and due<=now() for update loop
  while lot.due<=now() loop
   earned:=earned+lot.principal*30::numeric*least(1,shadrop_internal.stake_cap(pid,lot.due)/total);
   lot.due:=lot.due+interval '24 hours';
  end loop;
  update shadrop_internal.stake_lots set due=lot.due where player=pid and source=lot.source;
 end loop;
 if earned>0 then update shadrop_internal.reward_account set daily_units=daily_units+earned where player=pid;end if;
end $$;
create function shadrop_internal.stake_tick() returns void language plpgsql security definer set search_path='' as $$
declare pid bigint;
begin
 for pid in select p.telegram_id from public.shadrop_players p where exists
 (select from shadrop_internal.stake_lots l where l.player=p.telegram_id and l.due<=now())
 order by p.telegram_id limit 500 for update skip locked loop
  perform shadrop_internal.stake_accrue(pid);
 end loop;
 delete from shadrop_internal.stake_volume where played<least(now(),coalesce((select min(due) from shadrop_internal.stake_lots),now()))-interval '169 hours';
end $$;

alter function shadrop_internal.programs(bigint,jsonb) rename to base_programs;
revoke execute on function shadrop_internal.base_programs(bigint,jsonb) from service_role;
create function shadrop_internal.programs(pid bigint,cmd jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 op text:=cmd->>'action'; mode text:=cmd->>'mode'; src text:=cmd->>'source';
 data jsonb; fx numeric; cap numeric; used numeric; credit bigint; paid bigint; qty bigint;
 item public.shadrop_inventory; lot shadrop_internal.stake_lots; a shadrop_internal.reward_account;
begin
 data:=shadrop_internal.base_programs(pid,case when op='stake_start' then '{"action":"programs"}'::jsonb else cmd end);
 if op not in ('stake_start','programs') then return data;end if;
 perform shadrop_internal.stake_accrue(pid);
 select * into strict a from shadrop_internal.reward_account where player=pid;
 select round(.005*rub,8) into fx from shadrop_internal.fx_quotes where rub>0 and rub_at>now()-interval '5 minutes';
 cap:=shadrop_internal.stake_cap(pid,now());
 select coalesce(sum(rub),0) into used from shadrop_internal.stake_lots where player=pid;
 if op='stake_start' then
  if a.locked is not null or cmd->>'key' is distinct from a.stake_key::text then raise exception 'expired';end if;
  if mode='claim' then
   credit:=floor(a.daily_units);
   if fx is null or credit*fx<10000 then raise exception 'minimum';end if;
   update shadrop_internal.reward_account set daily_units=daily_units-credit where player=pid;
   paid:=shadrop_internal.post_reward(pid,'stake_income',credit);
  elsif mode='remove' then
   delete from shadrop_internal.stake_lots where player=pid and source=src returning * into strict lot;
   if src='balance' then paid:=shadrop_internal.post_reward(pid,'stake_release',0,lot.principal);end if;
  elsif mode='add' then
   if coalesce(fx,0)<=0 or cmd->>'quote' is distinct from (fx::float8)::text then raise exception 'rate';end if;
   if src='balance' and cmd->>'kopecks' ~ '^[1-9][0-9]{0,11}$' then
    qty:=floor((cmd->>'kopecks')::numeric/100/fx);
    if qty<=0 or qty>(data->>'funds')::bigint then raise exception 'balance';end if;
    paid:=shadrop_internal.post_reward(pid,'stake_start',0,-qty);
   elsif src='gifts' then
    select * into strict item from public.shadrop_inventory where id=(cmd->>'id')::bigint and telegram_id=pid and price>0 for update;
    if item.price is distinct from (cmd->>'price')::int or exists(select from shadrop_internal.delivery_bills
      where inventory=item.id and paid_at is null and checkout is not null)
    then raise exception 'gift unavailable';end if;
    qty:=item.price::bigint*3;
   else raise exception 'source';end if;
   if used+qty*fx>cap then raise exception 'limit';end if;
   insert into shadrop_internal.stake_lots(player,source,principal,rub,inventory) values(pid,src,qty,qty*fx,item.id);
  else raise exception 'action';end if;
  update shadrop_internal.reward_account set stake_key=gen_random_uuid() where player=pid;
 end if;
 select * into strict a from shadrop_internal.reward_account where player=pid;
 return data||jsonb_build_object('key',a.stake_key,'funds',(data->>'funds')::bigint+coalesce(paid,0),'staking',jsonb_build_object(
 'limit',cap,'quote',fx::float8::text,'income',floor(a.daily_units),'canClaim',coalesce(floor(a.daily_units)*fx>=10000,false),
 'positions',coalesce((select jsonb_object_agg(l.source,jsonb_build_object('value',l.rub,'due',l.due,'name',i.name))
 from shadrop_internal.stake_lots l left join public.shadrop_inventory i on i.id=l.inventory where l.player=pid),'{}'::jsonb),
 'gifts',coalesce((select jsonb_agg(jsonb_build_object('id',i.id::text,'image',i.image,'name',i.name,'price',i.price) order by i.id desc)
 from public.shadrop_inventory i where i.telegram_id=pid and price>0 and not exists(select from shadrop_internal.delivery_bills d
 where d.inventory=i.id and d.paid_at is null and d.checkout is not null)),'[]'::jsonb)));
end $$;
revoke all on function shadrop_internal.stake_guard(),shadrop_internal.stake_volume_add(),shadrop_internal.stake_cap(bigint,timestamptz),
 shadrop_internal.stake_accrue(bigint),shadrop_internal.stake_tick(),shadrop_internal.programs(bigint,jsonb) from public,anon,authenticated,service_role;
grant execute on function shadrop_internal.programs(bigint,jsonb) to service_role;
select cron.schedule('shadrop-stake-income','* * * * *','select shadrop_internal.stake_tick()');
commit;
