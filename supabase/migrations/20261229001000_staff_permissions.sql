begin;
set local lock_timeout='3s';

-- Preserve existing team access. Accounts created after this transaction start read-only.
alter table public.shadrop_staff add column permissions text[] not null
 default array['users','gifts','payments','support','reply','status'];
alter table public.shadrop_staff alter column permissions set default array['support'];
alter table public.shadrop_staff add constraint staff_scopes check (
 permissions <@ array['users','gifts','payments','support','reply','status']
 and (not (permissions && array['reply','status']) or 'support'=any(permissions))
 and (not ('payments'=any(permissions)) or 'users'=any(permissions))
);

-- The staff table already restricts reads to the active current session.
create function public.shadrop_staff_can(scope text) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select from public.shadrop_staff s where s.user_id=auth.uid() and s.active
  and (s.role='owner' or scope=any(s.permissions)))
$$;
revoke all on function public.shadrop_staff_can(text) from public,anon,authenticated;
grant execute on function public.shadrop_staff_can(text) to authenticated;

alter policy team_withdrawals on public.shadrop_withdrawals using ((select public.shadrop_staff_can('payments')));
alter policy team_events on public.shadrop_player_events using ((select public.shadrop_staff_can('users')));
alter policy team_players on public.shadrop_players using ((select public.shadrop_staff_can('users')));
alter policy staff_view on public.shadrop_tickets using ((select public.shadrop_staff_can('support')));
alter policy team_transactions on public.shadrop_transactions using ((select public.shadrop_staff_can('payments')));
alter policy team_inventory on public.shadrop_inventory using ((select public.shadrop_staff_can('gifts')));
alter policy staff_view on public.shadrop_messages using ((select public.shadrop_staff_can('support')));
alter policy team_round_history on shadrop_internal.rounds using ((select public.shadrop_staff_can('users')));
alter policy staff_view on public.shadrop_actions using (
 (select public.shadrop_has_access(true)) or
 ((select public.shadrop_staff_can('users')) and telegram_id is not null and
   case when kind in ('reply','status') then (select public.shadrop_staff_can('support'))
        when kind in ('credit','debit','gift') then (select public.shadrop_staff_can('payments'))
        else kind='block' end)
);

-- These two security-barrier views read restricted NFT metadata outside the ledger RLS.
do $$
declare
 v text;
 src text;
 marker text:='shadrop_has_access(false)';
begin
 foreach v in array array['payment_nft_models','delivery_models'] loop
  src:=pg_get_viewdef(('shadrop_internal.'||v)::regclass);
  if array_length(string_to_array(src,marker),1)<>2 then raise exception 'Unexpected view %',v; end if;
  execute format('create or replace view shadrop_internal.%I with (security_barrier=true) as %s',
   v,replace(src,marker,'shadrop_staff_can(''payments'')'));
 end loop;
end $$;

-- The existing service-only function holds a row lock while executing the action.
do $$
declare
 src text:=pg_get_functiondef('public.shadrop_admin_action(uuid,jsonb)'::regprocedure);
 marker text:='where user_id=actor_id and active for share;';
begin
 if array_length(string_to_array(src,marker),1)<>2 then raise exception 'Unexpected admin action handler'; end if;
 execute replace(src,marker,'where user_id=actor_id and active and (role=''owner'' or op=any(permissions)) for share;');
end $$;

create function public.shadrop_staff_permissions(target uuid,choices text[] default null,previous text[] default null)
returns text[] language plpgsql security definer set search_path='' as $$
declare
 actor_id uuid:=auth.uid();
 old_rights text[];
 rights text[];
begin
 perform 1 from public.shadrop_staff where user_id=actor_id and active and role='owner'
  and shadrop_internal.session_ok(valid_after) for share;
 if not found then raise exception 'denied'; end if;
 select permissions into old_rights from public.shadrop_staff where user_id=target and role='staff' for update;
 if not found then raise exception 'invalid_staff'; end if;
 if choices is null then return old_rights; end if;
 if old_rights is distinct from previous then raise exception 'stale_permissions'; end if;
 select array(select key from unnest(array['users','gifts','payments','support','reply','status']) key
  where key=any(choices)) into rights;
 if cardinality(rights)<>cardinality(choices) then raise exception 'invalid_permissions'; end if;
 if rights<>old_rights then
  update public.shadrop_staff set permissions=rights where user_id=target;
  insert into public.shadrop_actions(request_id,actor,kind,detail)
   values(gen_random_uuid(),actor_id,'permissions',
    jsonb_build_object('target',target,'before',old_rights,'after',rights)::text);
 end if;
 return rights;
end $$;
revoke all on function public.shadrop_staff_permissions(uuid,text[],text[]) from public,anon,authenticated;
grant execute on function public.shadrop_staff_permissions(uuid,text[],text[]) to authenticated;

-- The owner-only journal is the sole report that needs the team permission diff.
do $$
declare
 src text:=pg_get_functiondef('public.shadrop_owner_journal(date,date,uuid,text,text,int,int)'::regprocedure);
 marker text:='''gift'',''maintenance'') then a.detail';
begin
 if array_length(string_to_array(src,marker),1)<>2 then raise exception 'Unexpected journal'; end if;
 execute replace(src,marker,'''gift'',''maintenance'',''permissions'') then a.detail');
end $$;
commit;
