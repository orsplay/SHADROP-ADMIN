-- Only server-side provisioning may enroll accounts. Never auto-promote a signup.
create table public.shadrop_staff (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'staff' check (role in ('owner', 'staff')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint owner_stays_active check (role <> 'owner' or active)
);
create unique index shadrop_single_owner on public.shadrop_staff (role) where role = 'owner';

alter table public.shadrop_staff enable row level security;
revoke all on table public.shadrop_staff from public, anon, authenticated;
grant select on table public.shadrop_staff to authenticated;
grant select, insert, update, delete on table public.shadrop_staff to service_role;

create policy staff_read_own_membership
  on public.shadrop_staff for select to authenticated
  using (user_id = (select auth.uid()) and active);

-- Use these checks in data policies. They respect the caller's membership policy.
create function public.shadrop_has_access(require_owner boolean default false)
returns boolean language sql stable security invoker set search_path = ''
as $$
  select exists (
    select 1 from public.shadrop_staff
    where user_id = (select auth.uid()) and active
      and (not require_owner or role = 'owner')
  );
$$;
revoke all on function public.shadrop_has_access(boolean) from public, anon, authenticated;
grant execute on function public.shadrop_has_access(boolean) to authenticated;
