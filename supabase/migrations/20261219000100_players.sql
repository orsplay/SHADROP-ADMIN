create table public.shadrop_players (
 telegram_id bigint primary key check(telegram_id between 1 and 9007199254740991),
 username text, first_name text not null, photo_url text,
 created_at timestamptz not null default now(), last_login timestamptz not null default now(),
 login_count bigint not null default 1,
 balance bigint not null default 0 check(balance between 0 and 9007199254740991)
);
create table public.shadrop_player_events (
 id bigint generated always as identity primary key,
 telegram_id bigint not null references public.shadrop_players,
 kind text not null check(kind in ('registered','login')),
 launch_hash text unique not null,
 created_at timestamptz not null default now()
);
create index player_events_time on public.shadrop_player_events(telegram_id,id desc);
create index players_last_login on public.shadrop_players(last_login desc,telegram_id);
create table public.shadrop_inventory (
 id bigint generated always as identity primary key,
 telegram_id bigint not null references public.shadrop_players,
 gift_id text unique not null, name text not null, collection text, image text,
 price bigint not null check(price>=0), acquired_at timestamptz not null default now()
);
create index player_inventory on public.shadrop_inventory(telegram_id,id desc);
create table public.shadrop_transactions (
 id bigint generated always as identity primary key,
 telegram_id bigint not null references public.shadrop_players,
 operation_id text unique not null, amount bigint not null check(amount<>0),
 type text not null, created_at timestamptz not null default now()
);
create index player_transactions on public.shadrop_transactions(telegram_id,id desc);
alter table public.shadrop_players enable row level security;
alter table public.shadrop_player_events enable row level security;
alter table public.shadrop_inventory enable row level security;
alter table public.shadrop_transactions enable row level security;
revoke all on public.shadrop_players,public.shadrop_player_events,public.shadrop_inventory,public.shadrop_transactions from public,anon,authenticated;
grant select on public.shadrop_players,public.shadrop_inventory,public.shadrop_transactions to authenticated;
grant select (id,telegram_id,kind,created_at) on public.shadrop_player_events to authenticated;
grant select,insert,update on public.shadrop_players to service_role;
grant select,insert on public.shadrop_player_events to service_role;
grant select on public.shadrop_inventory,public.shadrop_transactions to service_role;
create policy team_players on public.shadrop_players for select to authenticated using ((select public.shadrop_has_access(false)));
create policy team_events on public.shadrop_player_events for select to authenticated using ((select public.shadrop_has_access(false)));
create policy team_inventory on public.shadrop_inventory for select to authenticated using ((select public.shadrop_has_access(false)));
create policy team_transactions on public.shadrop_transactions for select to authenticated using ((select public.shadrop_has_access(false)));

create function public.shadrop_launch(tid bigint, uname text, fname text, photo text, fingerprint text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare player public.shadrop_players; fresh boolean;
begin
 perform pg_catalog.pg_advisory_xact_lock(tid);
 select * into player from public.shadrop_players where telegram_id=tid;
 fresh := not found;
 if fresh then
   insert into public.shadrop_players(telegram_id,username,first_name,photo_url)
   values(tid,uname,fname,photo) returning * into player;
 end if;
 insert into public.shadrop_player_events(telegram_id,kind,launch_hash)
 values(tid,case when fresh then 'registered' else 'login' end,fingerprint)
 on conflict (launch_hash) do nothing;
 if found and not fresh then
   update public.shadrop_players set username=uname,first_name=fname,photo_url=photo,
     last_login=greatest(now(),last_login),login_count=login_count+1 where telegram_id=tid returning * into player;
 end if;
 return jsonb_build_object('user',to_jsonb(player),'balance',player.balance,
 'items',coalesce((select jsonb_agg(to_jsonb(i)) from (select id,gift_id,name,collection,image,price from public.shadrop_inventory where telegram_id=tid order by id desc)i),'[]'::jsonb),
 'history',coalesce((select jsonb_agg(to_jsonb(t)) from (select type,amount,created_at as date from public.shadrop_transactions where telegram_id=tid order by id desc limit 100)t),'[]'::jsonb));
end $$;
revoke all on function public.shadrop_launch(bigint,text,text,text,text) from public,anon,authenticated;
grant execute on function public.shadrop_launch(bigint,text,text,text,text) to service_role;
