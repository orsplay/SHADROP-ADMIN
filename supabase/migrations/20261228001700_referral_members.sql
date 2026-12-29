-- Resolve the host from the authenticated session only. No account IDs or payment details in the list.
do $migration$
declare src text:=pg_get_functiondef('public.shadrop_player_request'::regproc);
 anchor text:='return shadrop_internal.referral_summary(tid);';
begin
 if strpos(src,anchor)=0 then raise exception 'unexpected referral dispatcher';end if;
 execute replace(src,anchor,$branch$
  return shadrop_internal.referral_summary(tid) || jsonb_build_object('members',(
   select coalesce(jsonb_agg(jsonb_build_object('name',m.display_name,'joined',m.created_at)
    order by m.created_at desc,m.guest desc),'[]'::jsonb)
   from (
    select i.guest,g.created_at,left(coalesce(nullif(trim(g.first_name),''),'Игрок'),64) display_name
    from shadrop_internal.invites i join public.shadrop_players g on g.telegram_id=i.guest
    where i.host=tid order by g.created_at desc,i.guest desc
    limit 20 offset greatest(0,coalesce((cmd->>'offset')::integer,0))
   ) m
  ));$branch$);
end $migration$;
