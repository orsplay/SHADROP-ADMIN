begin;
set local lock_timeout='3s';
create table shadrop_internal.rocket_rounds(
 id bigint generated always as identity primary key,
 seed text not null, commitment text not null, starts timestamptz not null,
 stop_at timestamptz not null, stop_x int not null check(stop_x between 100 and 10000),
 capped boolean not null
);
create table shadrop_internal.rocket_bets(
 rid bigint references shadrop_internal.rocket_rounds, player bigint references public.shadrop_players(telegram_id),
 stake int not null check(stake between 3 and 3000), gift jsonb,
 auto_x int not null check(auto_x between 101 and 10000),
 placed timestamptz not null, due timestamptz not null,
 result text check(result in ('lost','auto','manual','cancel')), paid_x int, credit int,
 primary key(rid,player)
);
create index rocket_unsettled on shadrop_internal.rocket_bets(due) where result is null;
create table shadrop_internal.rocket_dust(player bigint primary key, remainder int not null check(remainder between 0 and 99));
revoke all on shadrop_internal.rocket_rounds,shadrop_internal.rocket_bets,shadrop_internal.rocket_dust from public,anon,authenticated,service_role;

-- Integer hundredths. At exactly x the crash wins, except when the raw result exceeds the cap.
create function shadrop_internal.rocket_current() returns shadrop_internal.rocket_rounds
language plpgsql security definer set search_path='' as $$
declare r shadrop_internal.rocket_rounds; s text; v numeric; x int; ts timestamptz;
begin
 select * into r from shadrop_internal.rocket_rounds order by id desc limit 1;
 if found and clock_timestamp()<r.stop_at+interval '3 seconds' then return r;end if;
 perform pg_advisory_xact_lock(734201,1);
 select * into r from shadrop_internal.rocket_rounds order by id desc limit 1;
 if found and clock_timestamp()<r.stop_at+interval '3 seconds' then return r;end if;
 s:=encode(extensions.gen_random_bytes(32),'hex');
 v:=ceil(98::numeric*4294967296/(4294967296-('x'||left(s,8))::bit(32)::bigint));
 x:=greatest(100,least(10000,v))::int;
 ts:=clock_timestamp()+interval '10 seconds';
 insert into shadrop_internal.rocket_rounds(seed,commitment,starts,stop_at,stop_x,capped)
 values(s,encode(sha256(convert_to(s,'UTF8')),'hex'),ts,ts+interval '9 seconds'*ln(x/100.0)::float8,x,v>10000)
 returning * into r;
 return r;
end $$;

-- Only the clock after acquiring the bet lock can authorize a manual exit.
create function shadrop_internal.rocket_finish(k bigint,pid bigint,mode text) returns void
language plpgsql security definer set search_path='' as $$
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
   values(pid,'rocket:'||k||':'||pid||':'||reason,case when reason='cancel' then 'rocket_cancel' else 'win' end,cash,'THIRD');
  end if;
 end if;
 update shadrop_internal.rocket_bets set result=reason,paid_x=x,credit=cash where rid=k and player=pid;
end $$;

create function shadrop_internal.rocket_settle() returns void
language plpgsql security definer set search_path='' as $$
declare b record;
begin
 for b in select rid,player from shadrop_internal.rocket_bets where result is null and due<=now()
  order by due limit 500 for update skip locked loop
  begin
   perform shadrop_internal.rocket_finish(b.rid,b.player,'settle');
  exception when others then raise warning 'Rocket settlement % failed (%)',b.rid,sqlstate;
  end;
 end loop;
end $$;

create function shadrop_internal.rocket_request(pid bigint,cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r shadrop_internal.rocket_rounds; b shadrop_internal.rocket_bets; item public.shadrop_inventory;
 op text:=coalesce(cmd->>'mode','state'); ts timestamptz; err text; funds bigint;
 amount int; target int; due_at timestamptz; gifts jsonb; mine jsonb; players jsonb; hist jsonb; k bigint;
begin
 if not exists(select 1 from public.shadrop_players where telegram_id=pid and not blocked)
 then raise exception 'closed';end if;
 r:=shadrop_internal.rocket_current();
 if op<>'state' and (cmd->>'round')::bigint is distinct from r.id then err:='late';
 elsif op='bet' then
  select balance_thirds into strict funds from public.shadrop_players where telegram_id=pid and not blocked for update;
  if (select maintenance from public.shadrop_settings) is distinct from false then raise exception 'closed';end if;
  target:=coalesce((cmd->>'auto')::int,10000);
  amount:=(cmd->>'thirds')::int;
  if clock_timestamp()>=r.starts then err:='late';
  elsif exists(select 1 from shadrop_internal.rocket_bets where player=pid and rid=r.id) then err:='already';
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
  if ts>=r.starts then err:='late';end if;
  if err is null then
   if item.id is not null then
    delete from public.shadrop_inventory where id=item.id and telegram_id=pid;
    if not found then raise exception 'closed';end if;
   else
    update public.shadrop_players set balance_thirds=balance_thirds-amount where telegram_id=pid;
    insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
     values(pid,'rocket:'||r.id||':'||pid||':stake','stake',-amount,'THIRD');
   end if;
   due_at:=least(r.stop_at,r.starts+interval '9 seconds'*ln(target/100.0)::float8);
   insert into shadrop_internal.rocket_bets(rid,player,stake,gift,auto_x,placed,due)
   values(r.id,pid,amount,case when item.id is not null then to_jsonb(item) end,target,ts,due_at);
  end if;
 elsif op in ('cash','cancel') then
  perform shadrop_internal.rocket_finish(r.id,pid,op);
 end if;
 for k in select rid from shadrop_internal.rocket_bets where player=pid and result is null and due<=clock_timestamp()
 loop perform shadrop_internal.rocket_finish(k,pid,'settle');end loop;
 select * into b from shadrop_internal.rocket_bets where rid=r.id and player=pid;
 if found then
  mine:=jsonb_build_object('thirds',b.stake,'gift',b.gift->>'name','auto',b.auto_x,'paid',b.paid_x,'result',b.result,'credit',b.credit);
 end if;
 if cmd->>'inventory'='yes' or op<>'state' then
  select coalesce(jsonb_agg(jsonb_build_object('id',g.id::text,'name',g.name,'price',g.price,'image',g.image) order by g.id desc),'[]') into gifts
   from public.shadrop_inventory g where g.telegram_id=pid and g.price between 1 and 1000
    and not exists(select from shadrop_internal.stake_lots l where l.inventory=g.id)
    and not exists(select from shadrop_internal.delivery_bills d where d.inventory=g.id and d.paid_at is null and d.reserved_until>now());
 end if;
 select coalesce(jsonb_agg(a),'[]') into players from (
  select left(coalesce(nullif(p.first_name,''),'Игрок'),24) as name,z.stake,z.paid_x as paid,z.result,z.player=pid as me
  from shadrop_internal.rocket_bets z join public.shadrop_players p on p.telegram_id=z.player
  where z.rid=r.id and z.result is distinct from 'cancel' order by (z.player=pid) desc,z.placed limit 60
 ) a;
 ts:=clock_timestamp();
 select coalesce(jsonb_agg(a),'[]') into hist from (
  select id,seed,commitment,stop_x as x,capped from shadrop_internal.rocket_rounds where id<=r.id and stop_at<=ts
  order by id desc limit 24
 ) a;
 return jsonb_build_object('rid',r.id,'commitment',r.commitment,'now',floor(extract(epoch from ts)*1000),
 'start',floor(extract(epoch from r.starts)*1000),'finish',case when ts>=r.stop_at then floor(extract(epoch from r.stop_at)*1000) end,
 'mine',mine,'players',players,'history',hist,'gifts',gifts,'error',err);
end $$;

revoke all on function shadrop_internal.rocket_current(),shadrop_internal.rocket_settle(),
 shadrop_internal.rocket_finish(bigint,bigint,text),shadrop_internal.rocket_request(bigint,jsonb) from public,anon,authenticated,service_role;
grant execute on function shadrop_internal.rocket_request(bigint,jsonb) to service_role;
do $migration$
declare f regprocedure:='public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure;
 src text:=pg_get_functiondef(f); anchor text:='if op=''game_check'' then';
begin
 if array_length(string_to_array(src,anchor),1) is distinct from 2 then raise exception 'Unexpected request handler';end if;
 execute replace(src,anchor,'if op=''rocket'' then return shadrop_internal.rocket_request(tid,cmd);end if; '||anchor);
end $migration$;
select cron.schedule('shadrop-rocket-settle','2 seconds','select shadrop_internal.rocket_settle()');
commit;
