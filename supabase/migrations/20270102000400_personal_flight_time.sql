-- Keep personal flights sortable alongside cases and upgrades.
do $install$
declare
  src text:=pg_get_functiondef('shadrop_internal.rocket_request(bigint,jsonb)'::regprocedure);
  anchor text:='h.stop_x as x,h.capped,true as mine';
begin
  if position(anchor||',h.stop_at as played' in src)>0 then return; end if;
  if array_length(string_to_array(src,anchor),1)<>2 then
    raise exception 'Unexpected personal rocket history';
  end if;
  execute replace(src,anchor,anchor||',h.stop_at as played');
end $install$;
