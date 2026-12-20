begin;
create table public.shadrop_withdrawals(
 id bigint generated always as identity primary key,
 telegram_id bigint not null references public.shadrop_players,
 amount_thirds bigint not null check(amount_thirds between 1 and 9007199254740991),
 method text not null check(length(trim(method)) between 1 and 80),
 status text not null default 'pending' check(status in ('pending','processing','paid','rejected','cancelled')),
 created_at timestamptz not null default now()
);
create index withdrawal_order on public.shadrop_withdrawals(created_at desc,id desc);
alter table public.shadrop_withdrawals enable row level security;
revoke all on public.shadrop_withdrawals from public,anon,authenticated;
grant select on public.shadrop_withdrawals to authenticated;
grant select,insert,update on public.shadrop_withdrawals to service_role;
grant usage on sequence public.shadrop_withdrawals_id_seq to service_role;
create policy team_withdrawals on public.shadrop_withdrawals for select to authenticated using ((select public.shadrop_has_access(false)));
create or replace function public.shadrop_overview()
returns jsonb language sql stable security invoker set search_path='' as $$
 with days as (select (now() at time zone 'UTC')::date-i as d from generate_series(0,29) i),
 players as (select count(*) as users, coalesce(sum(balance_thirds),0) as balance from public.shadrop_players),
 registrations as (select (created_at at time zone 'UTC')::date as d,count(*) as n from public.shadrop_players
 where created_at>=now()-interval '30 days' group by 1),
 ledger as (select (created_at at time zone 'UTC')::date as d,type,
 amount::numeric*case currency when 'THIRD' then 1 when 'USDT' then 2 else 3 end as v from public.shadrop_transactions),
 flows as (select d,sum(greatest(v,0)) as incoming,sum(greatest(-v,0)) as outgoing,
 sum(v) filter(where type in ('deposit','gram_in','stars_in')) as deposits,
 sum(abs(v)) filter(where type in ('withdraw','withdrawal','gram_out','stars_out')) as withdrawals
 from ledger group by d),
 daily as (select d,coalesce(n,0) as users,coalesce(incoming,0) as incoming,coalesce(outgoing,0) as outgoing,
 coalesce(deposits,0) as deposits,coalesce(withdrawals,0) as withdrawals
 from days left join flows using(d) left join registrations using(d))
 select jsonb_build_object('users',users,'balance',balance,
 'deposits',(select coalesce(sum(deposits),0) from flows),
 'withdrawals',(select coalesce(sum(withdrawals),0) from flows),
 'tickets',(select count(*) from public.shadrop_tickets where status<>'closed'),
 'requests',(select count(*) from public.shadrop_withdrawals where status in ('pending','processing')),
 'days',(select jsonb_agg(to_jsonb(daily) order by d) from daily))
 from players where (select public.shadrop_has_access(false))
$$;
revoke all on function public.shadrop_overview() from public,anon;
grant execute on function public.shadrop_overview() to authenticated;
commit;
