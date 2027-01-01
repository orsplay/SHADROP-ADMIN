alter table shadrop_internal.game_history add column if not exists verified boolean not null default false;

create or replace function shadrop_internal.staked_items(pid bigint) returns bigint[]
language sql stable security definer set search_path='' as $$
 select array(select inventory from shadrop_internal.stake_lots where player=pid and inventory is not null)
$$;

create or replace function shadrop_internal.check_game(pid bigint,rid uuid,commitment text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 h shadrop_internal.game_history;
 weights jsonb; total int; i int:=0; ticket bigint; actual text; expected text; win boolean;
begin
 select * into h from shadrop_internal.game_history
 where player=pid and request=rid and encode(sha256(seed),'hex')=commitment;
 if not found then return jsonb_build_object('missing',true);end if;
 if h.scope='upgrade' then
  ticket:=shadrop_internal.game_draw(h.seed,h.scope,h.request,1,0);
  win:=ticket::numeric*200*(h.outcome->>'target')::numeric < 281474976710656::numeric*195*(h.outcome->>'stake')::numeric;
  if win is null or win is distinct from (h.outcome->>'won')::boolean then return jsonb_build_object('verified',false);end if;
 else
  select w.weights into weights from shadrop_internal.game_weights w where w.fingerprint=h.fingerprint;
  select sum((value->>1)::int) into total from jsonb_array_elements(weights);
  if total is null or total not in (100000,1000000,3000000) then return jsonb_build_object('verified',false);end if;
  for expected in select jsonb_array_elements_text(h.outcome->'results') loop
   i:=i+1;
   ticket:=shadrop_internal.game_draw(h.seed,h.scope,h.request,i,total)%total;
   select code into actual from (
    select value->>0 as code,ordinality,sum((value->>1)::int) over(order by ordinality) cap
    from jsonb_array_elements(weights) with ordinality
   ) t where cap>ticket order by ordinality limit 1;
   if actual is null or actual is distinct from expected then return jsonb_build_object('verified',false);end if;
  end loop;
  if i=0 then return jsonb_build_object('verified',false);end if;
 end if;
 update shadrop_internal.game_history set verified=true where id=h.id and player=pid and not verified;
 return jsonb_build_object('verified',true);
end $$;
revoke all on function shadrop_internal.staked_items(bigint),shadrop_internal.check_game(bigint,uuid,text) from public,anon,authenticated;
grant execute on function shadrop_internal.staked_items(bigint),shadrop_internal.check_game(bigint,uuid,text) to service_role;
create index if not exists game_history_request_idx on shadrop_internal.game_history(player,request);

do $migration$
declare patch text[]; f regprocedure; src text;
begin
 foreach patch slice 1 in array array[
  array['public.shadrop_player_request(text,jsonb,jsonb)',$a$to_jsonb(g) order by g.id desc$a$,
   $b$to_jsonb(g)||jsonb_build_object('staked',g.id=any((select shadrop_internal.staked_items(tid))::bigint[])) order by g.id desc$b$],
  array['public.shadrop_player_request(text,jsonb,jsonb)',$a$if op='game_history' then$a$,
   $b$if op='game_check' then return shadrop_internal.check_game(tid,(cmd->>'request')::uuid,cmd->>'commitment');end if;
 if op='game_history' then$b$],
  array['shadrop_internal.read_games(bigint,bigint)',$a$'played',h.played$a$,$b$'verified',h.verified,'played',h.played$b$]
 ] loop
  f:=patch[1]::regprocedure;
  src:=pg_get_functiondef(f);
  if strpos(src,patch[3])>0 then continue;end if;
  if array_length(string_to_array(src,patch[2]),1) is distinct from 2 then raise exception 'Unexpected definition of %',f;end if;
  execute replace(src,patch[2],patch[3]);
 end loop;
end $migration$;
