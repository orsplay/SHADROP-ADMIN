begin;
alter table public.shadrop_sessions add column if not exists via_bot boolean not null default false;
create table if not exists public.shadrop_web_login(
 challenge text primary key, uid bigint not null, fname text not null, uname text,
 expires timestamptz not null default now()+interval '5 minutes',
 approved boolean not null default false
);
alter table public.shadrop_web_login enable row level security;
revoke all on public.shadrop_web_login from public,anon,authenticated;
grant all on public.shadrop_web_login to service_role;
create or replace function public.shadrop_bot_login(op text, k text, who bigint default null, first_name text default null, username text default null, token text default null)
returns boolean language plpgsql security invoker set search_path='' as $$
declare r public.shadrop_web_login; avatar text;
begin
 if op='logout' then
   perform pg_advisory_xact_lock(who);
   delete from public.shadrop_sessions where telegram_id=who and via_bot;
   delete from public.shadrop_web_login where uid=who;
   return true;
 end if;
 if k is null or k !~ '^[A-Za-z0-9_-]{43}$' then return false; end if;
 if op='start' then
   delete from public.shadrop_web_login where expires<=now();
   insert into public.shadrop_web_login(challenge,uid,fname,uname) values(k,who,first_name,username) on conflict do nothing;
   return found;
 elsif op='confirm' then
   update public.shadrop_web_login set approved=true where challenge=k and uid=who and expires>now() and not approved;
   return found;
 elsif op='claim' then
   select * into r from public.shadrop_web_login where challenge=k and approved and expires>now();
   if not found then return false; end if;
   perform pg_advisory_xact_lock(r.uid);
   delete from public.shadrop_web_login where challenge=k and uid=r.uid and approved and expires>now();
   if not found then return false; end if;
   select photo_url into avatar from public.shadrop_players where telegram_id=r.uid;
   perform public.shadrop_player_request(token,'{"action":"state"}'::jsonb,
    jsonb_build_object('tid',r.uid,'fname',r.fname,'uname',r.uname,'photo',avatar,'fingerprint',token));
   update public.shadrop_sessions set via_bot=true where token_hash=token and telegram_id=r.uid;
   if not found then raise exception 'missing session'; end if;
   return true;
 end if;
 return false;
end $$;
revoke all on function public.shadrop_bot_login(text,text,bigint,text,text,text) from public,anon,authenticated;
grant execute on function public.shadrop_bot_login(text,text,bigint,text,text,text) to service_role;
commit;
