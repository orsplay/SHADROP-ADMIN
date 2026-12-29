-- Keep invite rows and the reward ledger private. Only the authenticated dispatcher supplies pid.
create function shadrop_internal.referral_page(pid bigint, page_offset integer)
returns jsonb language sql stable security definer set search_path='' as $$
 select shadrop_internal.referral_summary(pid) || jsonb_build_object('members',(
  select coalesce(jsonb_agg(jsonb_build_object('name',m.display_name,'joined',m.created_at)
   order by m.created_at desc,m.guest desc),'[]'::jsonb)
  from (
   select i.guest,g.created_at,left(coalesce(nullif(trim(g.first_name),''),'Игрок'),64) display_name
   from shadrop_internal.invites i join public.shadrop_players g on g.telegram_id=i.guest
   where i.host=pid order by g.created_at desc,i.guest desc
   limit 20 offset greatest(0,coalesce(page_offset,0))
  ) m
 ))
$$;
revoke all on function shadrop_internal.referral_page(bigint,integer) from public,anon,authenticated;
grant execute on function shadrop_internal.referral_page(bigint,integer) to service_role;

do $migration$
declare src text:=pg_get_functiondef('public.shadrop_player_request'::regproc);
 a int:=strpos(src,'return shadrop_internal.referral_summary(tid) ||');
 b int;
begin
 if a=0 then raise exception 'missing referral branch';end if;
 b:=strpos(substr(src,a),';');
 if b=0 or strpos(substr(src,a,b),'shadrop_internal.invites')=0 then raise exception 'unexpected referral branch';end if;
 execute left(src,a-1)||$branch$return shadrop_internal.referral_page(tid,(cmd->>'offset')::integer)$branch$||substr(src,a+b-1);
end $migration$;
