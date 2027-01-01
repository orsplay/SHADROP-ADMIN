begin;
set local lock_timeout='3s';

-- Match LIVE WINS names and report the settled balance credit, excluding returned gifts.
do $migration$
declare
 src text:=pg_get_functiondef('shadrop_internal.rocket_request(bigint,jsonb)'::regprocedure);
 handle text:=$expr$'@'||nullif(trim(p.username),''),$expr$;
 stake_column text:='z.stake,z.player=pid as me,';
begin
 if array_length(string_to_array(src,handle),1) is distinct from 2 or
    array_length(string_to_array(src,stake_column),1) is distinct from 2 then
  raise exception 'Unexpected Rocket player list';
 end if;
 src:=replace(src,handle,'');
 execute replace(src,stake_column,'z.stake,z.credit,z.player=pid as me,');
end $migration$;

commit;
