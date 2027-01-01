begin;
set local lock_timeout='3s';

create index rocket_player_rounds on shadrop_internal.rocket_bets(player,rid desc)
 where result is distinct from 'cancel';

-- Keep the public multiplier strip. Only identify participation for the authenticated player.
do $migration$
declare src text:=pg_get_functiondef('shadrop_internal.rocket_request(bigint,jsonb)'::regprocedure);
 enter_round text:=' r:=shadrop_internal.rocket_current();';
 strip text:='select id,seed,commitment,stop_x as x,capped from shadrop_internal.rocket_rounds where id<=r.id';
begin
 if array_length(string_to_array(src,enter_round),1) is distinct from 2 or
    array_length(string_to_array(src,strip),1) is distinct from 2 then
  raise exception 'Unexpected Rocket request handler';
 end if;
 -- Read-only pagination independent of the last 24 public flights. Never expose a live seed.
 src:=replace(src,enter_round,$history$ if op='history' then
  return (select jsonb_build_object('history',coalesce(jsonb_agg(a order by a.id desc),'[]'::jsonb)) from (
   select h.id,h.seed,h.commitment,h.stop_x as x,h.capped,true as mine
   from shadrop_internal.rocket_bets z join shadrop_internal.rocket_rounds h on h.id=z.rid
   where z.player=pid and z.result is distinct from 'cancel'
    and h.stop_at<=statement_timestamp() and z.rid<coalesce((cmd->>'before')::bigint,9223372036854775807)
   order by z.rid desc limit 25
  ) a);
 end if;
$history$||enter_round);
 execute replace(src,strip,$strip$select id,seed,commitment,stop_x as x,capped,
   exists(select 1 from shadrop_internal.rocket_bets z where z.rid=rocket_rounds.id
          and z.player=pid and z.result is distinct from 'cancel') as mine
  from shadrop_internal.rocket_rounds where id<=r.id$strip$);
end $migration$;

commit;
