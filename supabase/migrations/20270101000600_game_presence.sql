-- Last active game per authenticated player. Never expose player IDs to the client.
create table if not exists shadrop_internal.game_presence(
 player bigint primary key,
 game text not null check(game in ('cases','upgrade')),
 seen timestamptz not null default now()
);
create index if not exists game_presence_recent on shadrop_internal.game_presence(seen) include(game);
revoke all on shadrop_internal.game_presence from public,anon,authenticated,service_role;

create or replace function shadrop_internal.game_online(pid bigint,room text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if room in ('cases','upgrade') then
  insert into shadrop_internal.game_presence as p(player,game) values(pid,room)
  on conflict(player) do update set game=excluded.game,seen=excluded.seen
  where p.seen<=excluded.seen and (p.game<>excluded.game or p.seen<excluded.seen-interval '15 seconds');
 elsif room in ('games','away') then
  delete from shadrop_internal.game_presence where player=pid and seen<=now();
 end if;
 if room='games' then
  return jsonb_build_object('online',(select jsonb_build_object(
   'cases',count(*) filter(where game='cases'),'upgrade',count(*) filter(where game='upgrade'))
   from shadrop_internal.game_presence where seen>now()-interval '2 minutes'));
 end if;
 return '{}'::jsonb;
exception when others then
 raise warning 'Game presence unavailable (%)',sqlstate;
 return '{}'::jsonb;
end $$;
revoke all on function shadrop_internal.game_online(bigint,text) from public,anon,authenticated;
grant execute on function shadrop_internal.game_online(bigint,text) to service_role;

do $migration$
declare f regprocedure:='public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure;
 src text:=pg_get_functiondef(f);
 anchor text:='perform shadrop_internal.record_visit(tid);';
begin
 if strpos(src,'shadrop_internal.game_online(')>0 then return;end if;
 if array_length(string_to_array(src,anchor),1) is distinct from 2 then raise exception 'Unexpected activity branch';end if;
 src:=replace(src,anchor,anchor||$a$
  if cmd ? 'room' then result:=result||shadrop_internal.game_online(tid,cmd->>'room');end if;$a$);
 anchor:=$a$if op='game_check' then$a$;
 if array_length(string_to_array(src,anchor),1) is distinct from 2 then raise exception 'Unexpected game branch';end if;
 execute replace(src,anchor,$b$if op='game_online' then
  if not exists(select 1 from public.shadrop_players where telegram_id=tid and not blocked) then return '{}'::jsonb;end if;
  return shadrop_internal.game_online(tid,cmd->>'room');
 end if;
 $b$||anchor);
end $migration$;
