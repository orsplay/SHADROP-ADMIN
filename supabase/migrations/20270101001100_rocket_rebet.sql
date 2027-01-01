begin;
set local lock_timeout='3s';

-- Keep the original stakes/refunds for audit. Only a cancelled attempt frees the slot.
alter table shadrop_internal.rocket_bets
 add column attempt integer not null default 1 check(attempt>0),
 drop constraint rocket_bets_pkey,
 add primary key(rid,player,attempt);
create unique index rocket_one_active_bet on shadrop_internal.rocket_bets(rid,player)
 where result is distinct from 'cancel';

CREATE OR REPLACE FUNCTION shadrop_internal.rocket_finish(k bigint, pid bigint, mode text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b shadrop_internal.rocket_bets; r shadrop_internal.rocket_rounds;
 ts timestamptz; x int; reason text; cash int:=0; units int; item public.shadrop_inventory;
begin
 select * into b from shadrop_internal.rocket_bets where rid=k and player=pid and result is null for update;
 if not found then return;end if;
 select * into strict r from shadrop_internal.rocket_rounds where id=k;
 ts:=clock_timestamp();
 if ts<r.starts then
  if mode<>'cancel' then return;end if;
  reason:='cancel';x:=100;
 elsif ts>=b.due then
  if b.auto_x<r.stop_x or r.capped then reason:='auto';x:=b.auto_x;
  else reason:='lost';end if;
 elsif mode='cash' and ts<r.stop_at then
  x:=least(b.auto_x-1,r.stop_x-1,floor(100*exp(extract(epoch from ts-r.starts)/9))::int);
  reason:='manual';
 else return;
 end if;
 if x is not null then
  perform 1 from public.shadrop_players where telegram_id=pid for update;
  if b.gift is not null then
   item:=jsonb_populate_record(null::public.shadrop_inventory,b.gift);
   insert into public.shadrop_inventory overriding system value select item.*;
  end if;
  units:=b.stake*(x-case when b.gift is null then 0 else 100 end);
  if reason<>'cancel' then
   units:=units+coalesce((select remainder from shadrop_internal.rocket_dust where player=pid),0);
   insert into shadrop_internal.rocket_dust values(pid,units%100)
   on conflict(player) do update set remainder=excluded.remainder;
  end if;
  cash:=units/100;
  if cash>0 then
   update public.shadrop_players set balance_thirds=balance_thirds+cash where telegram_id=pid;
   insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
   values(pid,'rocket:'||k||':'||pid||':'||b.attempt||':'||reason,case when reason='cancel' then 'rocket_cancel' else 'win' end,cash,'THIRD');
  end if;
 end if;
 update shadrop_internal.rocket_bets set result=reason,paid_x=x,credit=cash where rid=k and player=pid and attempt=b.attempt;
end $function$;

CREATE OR REPLACE FUNCTION shadrop_internal.rocket_request(pid bigint, cmd jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r shadrop_internal.rocket_rounds; upcoming shadrop_internal.rocket_rounds;
 dest shadrop_internal.rocket_rounds; queued jsonb; b shadrop_internal.rocket_bets; item public.shadrop_inventory;
 op text:=coalesce(cmd->>'mode','state'); ts timestamptz; err text; funds bigint;
 -- Missing attempt is valid only for the first bet (older clients).
 requested int:=coalesce((cmd->>'attempt')::int,1);
 amount int; target int; due_at timestamptz; gifts jsonb; mine jsonb; players jsonb; hist jsonb; k bigint;
begin
 if not exists(select 1 from public.shadrop_players where telegram_id=pid and not blocked)
 then raise exception 'closed';end if;
 if op='history' then
  return (select jsonb_build_object('history',coalesce(jsonb_agg(a order by a.id desc),'[]'::jsonb)) from (
   select h.id,h.seed,h.commitment,h.stop_x as x,h.capped,true as mine
   from shadrop_internal.rocket_bets z join shadrop_internal.rocket_rounds h on h.id=z.rid
   where z.player=pid and z.result is distinct from 'cancel'
    and h.stop_at<=statement_timestamp() and z.rid<coalesce((cmd->>'before')::bigint,9223372036854775807)
   order by z.rid desc limit 25
  ) a);
 end if;
 r:=shadrop_internal.rocket_current();
 if clock_timestamp()>=r.starts then
  select * into upcoming from shadrop_internal.rocket_rounds where id>r.id order by id limit 1;
  if not found then
   perform pg_advisory_xact_lock(734201,1);
   select * into upcoming from shadrop_internal.rocket_rounds where id>r.id order by id limit 1;
   if not found and clock_timestamp()<r.stop_at+interval '3 seconds' then
    upcoming:=shadrop_internal.rocket_create(r.stop_at+interval '13 seconds');
   end if;
  end if;
 end if;
 dest:=r;
 if op in ('bet','cancel') and upcoming.id is not null and (cmd->>'round')::bigint=upcoming.id then
  dest:=upcoming;
 end if;
 if op<>'state' and (cmd->>'round')::bigint is distinct from dest.id then err:='late';
 elsif op='bet' then
  select balance_thirds into strict funds from public.shadrop_players where telegram_id=pid and not blocked for update;
  if (select maintenance from public.shadrop_settings) is distinct from false then raise exception 'closed';end if;
  -- The player row lock serializes submissions, including a retry after a lost response.
  select * into b from shadrop_internal.rocket_bets where rid=dest.id and player=pid order by attempt desc limit 1;
  target:=coalesce((cmd->>'auto')::int,10000);
  amount:=(cmd->>'thirds')::int;
  if clock_timestamp()>=dest.starts then err:='late';
  elsif b.rid is not null and b.result is distinct from 'cancel' then err:='already';
  elsif requested<>coalesce(b.attempt,0)+1 then err:='stale';
  elsif amount is null or amount not between 3 and 3000 or target not between 101 and 10000 then err:='limit';
  elsif cmd->>'gift' is not null then
   select * into item from public.shadrop_inventory g where g.telegram_id=pid and g.id=(cmd->>'gift')::bigint
    and g.price*3=amount and not exists(select from shadrop_internal.stake_lots l where l.inventory=g.id)
    and not exists(select from shadrop_internal.delivery_bills d where d.inventory=g.id and d.paid_at is null and d.reserved_until>now())
    for update;
   if not found then err:='gift';end if;
  elsif funds<amount then err:='funds';
  end if;
  ts:=clock_timestamp();
  if ts>=dest.starts then err:='late';end if;
  if err is null then
   if item.id is not null then
    delete from public.shadrop_inventory where id=item.id and telegram_id=pid;
    if not found then raise exception 'closed';end if;
   else
    update public.shadrop_players set balance_thirds=balance_thirds-amount where telegram_id=pid;
    insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
     values(pid,'rocket:'||dest.id||':'||pid||':'||requested||':stake','stake',-amount,'THIRD');
   end if;
   due_at:=least(dest.stop_at,dest.starts+interval '9 seconds'*ln(target/100.0)::float8);
   insert into shadrop_internal.rocket_bets(rid,player,attempt,stake,gift,auto_x,placed,due)
   values(dest.id,pid,requested,amount,case when item.id is not null then to_jsonb(item) end,target,ts,due_at);
  end if;
 elsif op in ('cash','cancel') then
  -- Never apply a delayed cancel/cash request to a replacement bet.
  perform 1 from shadrop_internal.rocket_bets
   where rid=dest.id and player=pid and attempt=requested and result is null for update;
  if found then
   perform shadrop_internal.rocket_finish(dest.id,pid,op);
  elsif exists(select from shadrop_internal.rocket_bets where rid=dest.id and player=pid and result is null) then
   err:='stale';
  end if;
 end if;
 for k in select rid from shadrop_internal.rocket_bets where player=pid and result is null and due<=clock_timestamp()
 loop perform shadrop_internal.rocket_finish(k,pid,'settle');end loop;
 select * into b from shadrop_internal.rocket_bets where rid=r.id and player=pid order by attempt desc limit 1;
 if found then
  mine:=jsonb_build_object('attempt',b.attempt,'thirds',b.stake,'gift',b.gift->>'name','auto',b.auto_x,'paid',b.paid_x,'result',b.result,'credit',b.credit);
 end if;
 if upcoming.id is not null then
  select jsonb_build_object('attempt',attempt,'thirds',stake,'gift',gift->>'name','image',gift->>'image','auto',auto_x,'result',result)
   into queued from shadrop_internal.rocket_bets where rid=upcoming.id and player=pid order by attempt desc limit 1;
 end if;
 if cmd->>'inventory'='yes' or op<>'state' then
  select coalesce(jsonb_agg(jsonb_build_object('id',g.id::text,'name',g.name,'price',g.price,'image',g.image) order by g.id desc),'[]') into gifts
   from public.shadrop_inventory g where g.telegram_id=pid and g.price between 1 and 1000
    and not exists(select from shadrop_internal.stake_lots l where l.inventory=g.id)
    and not exists(select from shadrop_internal.delivery_bills d where d.inventory=g.id and d.paid_at is null and d.reserved_until>now());
 end if;
 ts:=clock_timestamp();
 select coalesce(jsonb_agg(a),'[]') into players from (
  select left(coalesce(nullif(trim(p.first_name),''),'Игрок'),33) as name,
   case when p.cached_avatar_url like 'https://reofdidwevzyzxnemwuh.supabase.co/storage/v1/object/public/player-avatars/%' then p.cached_avatar_url
        when p.photo_url ~ '^https://(t\.me|cdn[0-9]*\.(telegram\.org|telesco\.pe))/' then p.photo_url end as avatar,
   z.gift->>'name' as gift,z.gift->>'image' as image,z.stake,z.credit,z.player=pid as me,
   coalesce(z.paid_x,case when z.due<=ts and (z.auto_x<r.stop_x or r.capped) then z.auto_x end) as paid,
   coalesce(z.result,case when z.due<=ts then case when z.auto_x<r.stop_x or r.capped then 'auto' else 'lost' end end) as result
  from shadrop_internal.rocket_bets z join public.shadrop_players p on p.telegram_id=z.player
  where z.rid=r.id and z.result is distinct from 'cancel' order by (z.player=pid) desc,z.placed limit 60
 ) a;
 select coalesce(jsonb_agg(a),'[]') into hist from (
  select id,seed,commitment,stop_x as x,capped,
   exists(select 1 from shadrop_internal.rocket_bets z where z.rid=rocket_rounds.id
          and z.player=pid and z.result is distinct from 'cancel') as mine
  from shadrop_internal.rocket_rounds where id<=r.id and stop_at<=ts
  order by id desc limit 24
 ) a;
 return jsonb_build_object('rid',r.id,'commitment',r.commitment,'now',floor(extract(epoch from ts)*1000),
 'start',floor(extract(epoch from r.starts)*1000),'finish',case when ts>=r.stop_at then floor(extract(epoch from r.stop_at)*1000) end,
 'next',case when upcoming.id is not null then jsonb_build_object('rid',upcoming.id,'commitment',upcoming.commitment,'mine',queued) end,
 'funds',(select balance_thirds from public.shadrop_players where telegram_id=pid),
 'mine',mine,'players',players,'history',hist,'gifts',gifts,'error',err);
end $function$;

commit;
