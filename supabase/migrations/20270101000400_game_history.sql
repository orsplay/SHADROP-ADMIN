-- Keep only consumed seeds. Deduplicate identical ordered prize tables.
create table if not exists shadrop_internal.game_weights(
 fingerprint bytea primary key, weights jsonb not null
);
create table if not exists shadrop_internal.game_history(
 id bigint generated always as identity primary key,
 player bigint not null, played timestamptz not null default clock_timestamp(),
 scope text not null, request uuid not null, seed bytea not null, outcome jsonb not null,
 fingerprint bytea references shadrop_internal.game_weights,
 unique(player,seed)
);
create index if not exists game_history_player_idx on shadrop_internal.game_history(player,id desc);
revoke all on shadrop_internal.game_weights,shadrop_internal.game_history from public,anon,authenticated,service_role;

create or replace function shadrop_internal.archive_game(pid bigint,k text,rid uuid,used_key bytea,result jsonb,quote jsonb default null)
returns void language plpgsql set search_path='' as $$
declare weights jsonb; digest_key bytea;
begin
 if used_key is null then return;end if;
 if k in ('friendsbox','dailybox') then
  select jsonb_agg(jsonb_build_array(code,weight) order by slot) into weights
  from shadrop_internal.free_rewards where slug=k;
 elsif quote is not null then
  select jsonb_agg(jsonb_build_array(code,(quote->'weights'->>slot)::int) order by slot) into weights
  from shadrop_internal.change_prizes where slug=k;
 elsif k<>'upgrade' then
  select jsonb_agg(jsonb_build_array(code,weight) order by slot) into weights
  from shadrop_internal.case_prizes where slug=k;
 end if;
 if weights is not null then
  digest_key:=sha256(convert_to(weights::text,'UTF8'));
  insert into shadrop_internal.game_weights values(digest_key,weights) on conflict do nothing;
 end if;
 insert into shadrop_internal.game_history(player,scope,request,seed,outcome,fingerprint)
 values(pid,k,rid,used_key,result,digest_key) on conflict(player,seed) do nothing;
end $$;
revoke all on function shadrop_internal.archive_game(bigint,text,uuid,bytea,jsonb,jsonb) from public,anon,authenticated,service_role;

-- The authenticated player ID comes from the existing session dispatcher.
create or replace function shadrop_internal.read_games(pid bigint,cursor_id bigint)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('games',coalesce(jsonb_agg(
  h.outcome||jsonb_build_object('id',h.id::text,'played',h.played,'scope',h.scope,'request',h.request,
  'serverSeed',encode(h.seed,'hex'),'commitment',encode(sha256(h.seed),'hex'),'table',w.weights)
  order by h.id desc),'[]'::jsonb))
 from (select * from shadrop_internal.game_history
  where player=pid and id<coalesce(cursor_id,9223372036854775807)
  order by id desc limit 11) h
 left join shadrop_internal.game_weights w using(fingerprint)
$$;
revoke all on function shadrop_internal.read_games(bigint,bigint) from public,anon,authenticated;
grant execute on function shadrop_internal.read_games(bigint,bigint) to service_role;

-- Old upgrades still have both inputs and an exact result. Do not guess historical case weights.
insert into shadrop_internal.game_history(player,played,scope,request,seed,outcome)
 select s.player,r.created_at,'upgrade',s.last_id,s.last_secret,
 jsonb_build_object('won',r.won,'stake',r.stake,'target',r.target)
 from shadrop_internal.game_seeds s join shadrop_internal.rounds r on r.player=s.player and r.request=s.last_id
 where s.mode='upgrade' and s.last_secret is not null
 on conflict(player,seed) do nothing;

do $migration$
declare patch text[]; f regprocedure; src text;
begin
 foreach patch slice 1 in array array[
  array['public.shadrop_player_request(text,jsonb,jsonb)',$a$if op='game_commit' then$a$,
   $b$if op='game_history' then return shadrop_internal.read_games(tid,(cmd->>'before')::bigint);end if;$b$],
  array['public.shadrop_upgrade(bigint,jsonb)',$a$return shadrop_internal.game_receipt(tid,'upgrade','upgrade',rid)||jsonb_build_object('won',win,$a$,
   $b$perform shadrop_internal.archive_game(tid,'upgrade',rid,draw_key,jsonb_build_object('won',win,'stake',cost,'target',prize));$b$],
  array['shadrop_internal.open_cases(bigint,jsonb)',$a$return shadrop_internal.game_receipt(tid,'case',k,rid)||jsonb_build_object('prizes',prizes);$a$,
   $b$perform shadrop_internal.archive_game(tid,k,rid,draw_key,jsonb_build_object('results',jsonb_path_query_array(prizes,'$[*].code')),quote);$b$],
  array['shadrop_internal.free_case(bigint,jsonb)',$a$if k='friendsbox' then insert into shadrop_internal.friend_offers$a$,
   $b$perform shadrop_internal.archive_game(pid,k,rid,draw_key,jsonb_build_object('results',jsonb_build_array(picked)));$b$]
 ] loop
  f:=patch[1]::regprocedure;
  src:=pg_get_functiondef(f);
  if strpos(src,patch[3])>0 then continue;end if;
  if array_length(string_to_array(src,patch[2]),1) is distinct from 2 then raise exception 'Unexpected definition of %',f;end if;
  execute replace(src,patch[2],patch[3]||chr(10)||' '||patch[2]);
 end loop;
end $migration$;
