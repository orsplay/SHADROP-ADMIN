begin;
set local lock_timeout='3s';

-- A queued round is already committed but neither its launch time nor its seed
-- can be disclosed while the previous rocket is airborne.
create function shadrop_internal.rocket_create(ts timestamptz) returns shadrop_internal.rocket_rounds
language plpgsql security definer set search_path='' as $$
declare r shadrop_internal.rocket_rounds; s text; v numeric; x int;
begin
 s:=encode(extensions.gen_random_bytes(32),'hex');
 v:=ceil(98::numeric*4294967296/(4294967296-('x'||left(s,8))::bit(32)::bigint));
 x:=greatest(100,least(10000,v))::int;
 insert into shadrop_internal.rocket_rounds(seed,commitment,starts,stop_at,stop_x,capped)
 values(s,encode(sha256(convert_to(s,'UTF8')),'hex'),ts,ts+interval '9 seconds'*ln(x/100.0)::float8,x,v>10000)
 returning * into r;
 return r;
end $$;

revoke all on function shadrop_internal.rocket_create(timestamptz) from public,anon,authenticated,service_role;

create or replace function shadrop_internal.rocket_current() returns shadrop_internal.rocket_rounds
language plpgsql security definer set search_path='' as $$
declare r shadrop_internal.rocket_rounds; ts timestamptz;
begin
 for attempt in 1..2 loop
  if attempt=2 then perform pg_advisory_xact_lock(734201,1);end if;
  ts:=clock_timestamp();
  select * into r from shadrop_internal.rocket_rounds
   where starts<=ts+interval '10 seconds' order by id desc limit 1;
  if found and ts<r.stop_at+interval '3 seconds' then return r;end if;
 end loop;
 return shadrop_internal.rocket_create(ts+interval '10 seconds');
end $$;

create or replace function shadrop_internal.rocket_request(pid bigint,cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r shadrop_internal.rocket_rounds; upcoming shadrop_internal.rocket_rounds;
 dest shadrop_internal.rocket_rounds; queued jsonb; b shadrop_internal.rocket_bets; item public.shadrop_inventory;
 op text:=coalesce(cmd->>'mode','state'); ts timestamptz; err text; funds bigint;
 amount int; target int; due_at timestamptz; gifts jsonb; mine jsonb; players jsonb; hist jsonb; k bigint;
begin
 if not exists(select 1 from public.shadrop_players where telegram_id=pid and not blocked)
 then raise exception 'closed';end if;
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
  target:=coalesce((cmd->>'auto')::int,10000);
  amount:=(cmd->>'thirds')::int;
  if clock_timestamp()>=dest.starts then err:='late';
  elsif exists(select 1 from shadrop_internal.rocket_bets where player=pid and rid=dest.id) then err:='already';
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
     values(pid,'rocket:'||dest.id||':'||pid||':stake','stake',-amount,'THIRD');
   end if;
   due_at:=least(dest.stop_at,dest.starts+interval '9 seconds'*ln(target/100.0)::float8);
   insert into shadrop_internal.rocket_bets(rid,player,stake,gift,auto_x,placed,due)
   values(dest.id,pid,amount,case when item.id is not null then to_jsonb(item) end,target,ts,due_at);
  end if;
 elsif op in ('cash','cancel') then
  perform shadrop_internal.rocket_finish(dest.id,pid,op);
 end if;
 for k in select rid from shadrop_internal.rocket_bets where player=pid and result is null and due<=clock_timestamp()
 loop perform shadrop_internal.rocket_finish(k,pid,'settle');end loop;
 select * into b from shadrop_internal.rocket_bets where rid=r.id and player=pid;
 if found then
  mine:=jsonb_build_object('thirds',b.stake,'gift',b.gift->>'name','auto',b.auto_x,'paid',b.paid_x,'result',b.result,'credit',b.credit);
 end if;
 if upcoming.id is not null then
  select jsonb_build_object('thirds',stake,'gift',gift->>'name','image',gift->>'image','auto',auto_x,'result',result)
   into queued from shadrop_internal.rocket_bets where rid=upcoming.id and player=pid;
 end if;
 if cmd->>'inventory'='yes' or op<>'state' then
  select coalesce(jsonb_agg(jsonb_build_object('id',g.id::text,'name',g.name,'price',g.price,'image',g.image) order by g.id desc),'[]') into gifts
   from public.shadrop_inventory g where g.telegram_id=pid and g.price between 1 and 1000
    and not exists(select from shadrop_internal.stake_lots l where l.inventory=g.id)
    and not exists(select from shadrop_internal.delivery_bills d where d.inventory=g.id and d.paid_at is null and d.reserved_until>now());
 end if;
 ts:=clock_timestamp();
 select coalesce(jsonb_agg(a),'[]') into players from (
  select left(coalesce('@'||nullif(trim(p.username),''),nullif(trim(p.first_name),''),'Игрок'),33) as name,
   case when p.cached_avatar_url like 'https://reofdidwevzyzxnemwuh.supabase.co/storage/v1/object/public/player-avatars/%' then p.cached_avatar_url
        when p.photo_url ~ '^https://(t\.me|cdn[0-9]*\.(telegram\.org|telesco\.pe))/' then p.photo_url end as avatar,
   z.gift->>'name' as gift,z.gift->>'image' as image,z.stake,z.player=pid as me,
   coalesce(z.paid_x,case when z.due<=ts and (z.auto_x<r.stop_x or r.capped) then z.auto_x end) as paid,
   coalesce(z.result,case when z.due<=ts then case when z.auto_x<r.stop_x or r.capped then 'auto' else 'lost' end end) as result
  from shadrop_internal.rocket_bets z join public.shadrop_players p on p.telegram_id=z.player
  where z.rid=r.id and z.result is distinct from 'cancel' order by (z.player=pid) desc,z.placed limit 60
 ) a;
 select coalesce(jsonb_agg(a),'[]') into hist from (
  select id,seed,commitment,stop_x as x,capped from shadrop_internal.rocket_rounds where id<=r.id and stop_at<=ts
  order by id desc limit 24
 ) a;
 return jsonb_build_object('rid',r.id,'commitment',r.commitment,'now',floor(extract(epoch from ts)*1000),
 'start',floor(extract(epoch from r.starts)*1000),'finish',case when ts>=r.stop_at then floor(extract(epoch from r.stop_at)*1000) end,
 'next',case when upcoming.id is not null then jsonb_build_object('rid',upcoming.id,'commitment',upcoming.commitment,'mine',queued) end,
 'mine',mine,'players',players,'history',hist,'gifts',gifts,'error',err);
end $$;

commit;
