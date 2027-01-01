-- Run only on a fresh migrated test database, before any Rocket rounds exist.
begin;
do $test$
declare pid bigint:=899999999990002; r jsonb; cmd jsonb; inv bigint;
begin
 if exists(select from shadrop_internal.rocket_rounds) then raise exception 'expected empty Rocket tables';end if;
 insert into public.shadrop_players(telegram_id,first_name,balance_thirds) values(pid,'test',60);
 insert into public.shadrop_inventory(telegram_id,gift_id,name,price)
 values(pid,gen_random_uuid()::text,'test',25) returning id into inv;
 r:=shadrop_internal.rocket_request(pid,'{}');
 cmd:=jsonb_build_object('round',r->'rid','mode','bet','thirds',60);
 r:=shadrop_internal.rocket_request(pid,cmd);
 if (r->>'funds')::int is distinct from 0 then raise exception 'initial debit';end if;
 r:=shadrop_internal.rocket_request(pid,cmd||'{"mode":"cancel"}');
 if (r->>'funds')::int is distinct from 60 then raise exception 'refund';end if;
 r:=shadrop_internal.rocket_request(pid,cmd);
 if r->>'error' is distinct from 'stale' then raise exception 'first request replayed';end if;
 r:=shadrop_internal.rocket_request(pid,cmd||jsonb_build_object('attempt',2,'gift',inv,'thirds',75));
 if exists(select from public.shadrop_inventory where id=inv) then raise exception 'gift not reserved';end if;
 r:=shadrop_internal.rocket_request(pid,cmd||'{"mode":"cancel"}');
 if r->>'error' is distinct from 'stale' then raise exception 'old cancellation reused';end if;
 r:=shadrop_internal.rocket_request(pid,cmd||'{"mode":"cancel","attempt":2}');
 if not exists(select from public.shadrop_inventory where id=inv and telegram_id=pid) then raise exception 'missing gift';end if;
 r:=shadrop_internal.rocket_request(pid,cmd||'{"attempt":3,"thirds":15}');
 if (r->>'funds')::int is distinct from 45 or jsonb_array_length(r->'players') is distinct from 1 then raise exception 'rebet';end if;
 r:=shadrop_internal.rocket_request(pid,cmd||'{"attempt":4,"thirds":15}');
 if r->>'error' is distinct from 'already' then raise exception 'duplicate accepted';end if;
 r:=shadrop_internal.rocket_request(pid,cmd||'{"mode":"cancel","attempt":3}');
 if (r->>'funds')::int is distinct from 60 or jsonb_array_length(r->'players') is distinct from 0 then raise exception 'second refund';end if;
end $test$;
rollback;
