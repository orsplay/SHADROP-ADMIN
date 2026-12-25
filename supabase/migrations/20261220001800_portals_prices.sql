begin;
create extension if not exists pg_cron;
create extension if not exists pg_net;
create table if not exists shadrop_internal.portals_prices(
 collection text not null, model text not null, floor_gram numeric not null check(floor_gram>0),
 quoted_gram numeric generated always as (floor_gram*1.10) stored,
 source_at timestamptz not null, primary key(collection,model)
);
create table if not exists shadrop_internal.portals_task(
 id boolean primary key default true check(id), nonce uuid, started timestamptz
);
revoke all on shadrop_internal.portals_task,shadrop_internal.portals_prices from public,anon,authenticated;
insert into shadrop_internal.portals_task default values on conflict do nothing;
create or replace function shadrop_internal.poll_portals() returns bigint language plpgsql set search_path='' as $$
declare ticket uuid:=gen_random_uuid();
begin
 update shadrop_internal.portals_task set nonce=ticket,started=now() where id;
 return net.http_post(url:='https://reofdidwevzyzxnemwuh.supabase.co/functions/v1/portals-prices',body:=jsonb_build_object('ticket',ticket),timeout_milliseconds:=45000);
end $$;
revoke all on function shadrop_internal.poll_portals() from public,anon,authenticated;
create or replace function public.portals_begin(ticket uuid) returns boolean language plpgsql security definer set search_path='' as $$
begin
 update shadrop_internal.portals_task set nonce=null where nonce=ticket and started>now()-interval '2 minutes';
 return found;
end $$;
create or replace function public.portals_save(prices jsonb,stamp timestamptz) returns integer language plpgsql security definer set search_path='' as $$
declare n int;
begin
 if stamp is null or stamp>now()+interval '10 minutes' then raise exception 'timestamp';end if;
 insert into shadrop_internal.portals_prices as p(collection,model,floor_gram,source_at)
 select collection,model,price,stamp from jsonb_to_recordset(prices) as x(collection text,model text,price numeric)
 on conflict(collection,model) do update set floor_gram=excluded.floor_gram,source_at=excluded.source_at where p.source_at<excluded.source_at;
 get diagnostics n=row_count;
 return n;
end $$;
revoke all on function public.portals_begin(uuid),public.portals_save(jsonb,timestamptz) from public,anon,authenticated;
grant execute on function public.portals_begin(uuid),public.portals_save(jsonb,timestamptz) to service_role;
commit;
