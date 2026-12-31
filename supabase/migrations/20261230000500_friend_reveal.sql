begin;
alter table shadrop_internal.friend_offers add column revealed boolean not null default false;
do $migration$
declare
 src text:=pg_get_functiondef('shadrop_internal.free_case(bigint,jsonb)'::regprocedure);
 marker text:='if not opening or (k=''friendsbox'' and progress<5) then return info;end if;';
begin
 if strpos(src,marker)=0 then raise exception 'Unexpected free_case status'; end if;
 execute replace(src,marker,$body$if k='friendsbox' then
  if cmd->>'reveal'='true' or opening then
   update shadrop_internal.friend_offers set revealed=true where player=pid and not revealed;
  end if;
  info:=info||jsonb_build_object('revealed',(select revealed from shadrop_internal.friend_offers where player=pid));
 end if;
 if not opening or (k='friendsbox' and progress<5) then return info;end if;$body$);
end
$migration$;
commit;
