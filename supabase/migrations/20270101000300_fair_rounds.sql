-- One unused commitment per player and mode. Never expose the next key in a receipt.
create table if not exists shadrop_internal.game_seeds(
 player bigint not null, mode text not null check(mode in ('upgrade','case','dailybox','friendsbox')),
 secret bytea not null default extensions.gen_random_bytes(32),
 last_id uuid, last_secret bytea, last_scope text,
 primary key(player,mode)
);
revoke all on shadrop_internal.game_seeds from public,anon,authenticated;

create or replace function shadrop_internal.game_commit(pid bigint,m text) returns jsonb
language plpgsql set search_path='' as $$
begin
 if not exists(select 1 from public.shadrop_players where telegram_id=pid and not blocked) then raise exception 'closed';end if;
 insert into shadrop_internal.game_seeds(player,mode) values(pid,m) on conflict do nothing;
 return (select jsonb_build_object('commitment',encode(sha256(secret),'hex'))
 from shadrop_internal.game_seeds where player=pid and mode=m);
end $$;

create or replace function shadrop_internal.game_take(pid bigint,m text,scope_id text,cmd jsonb) returns bytea
language plpgsql set search_path='' as $$
declare key_bytes bytea;
begin
 -- Keep existing clients on the original draw until they send a commitment.
 if not cmd ? 'commitment' then return null;end if;
 if cmd->>'request' is null then raise exception 'invalid';end if;
 update shadrop_internal.game_seeds set last_id=(cmd->>'request')::uuid,last_scope=scope_id,
 last_secret=secret,secret=extensions.gen_random_bytes(32)
 where player=pid and mode=m and encode(sha256(secret),'hex')=cmd->>'commitment'
 returning last_secret into key_bytes;
 if not found then raise exception 'catalog';end if;
 return key_bytes;
end $$;

create or replace function shadrop_internal.game_receipt(pid bigint,m text,scope_id text,rid uuid) returns jsonb
language sql volatile set search_path='' as $$
 select coalesce((select jsonb_build_object('serverSeed',encode(last_secret,'hex'))
 from shadrop_internal.game_seeds where player=pid and mode=m and last_id=rid and last_scope=scope_id),'{}'::jsonb)
$$;

create or replace function shadrop_internal.game_draw(key_bytes bytea,scope_id text,rid uuid,i int,tickets int)
returns bigint language plpgsql immutable strict set search_path='' as $$
declare h text; n bigint; attempt int:=0;
begin
 loop
  h:=encode(extensions.hmac(convert_to(scope_id||':'||rid||':'||i||':'||attempt,'UTF8'),key_bytes,'sha256'),'hex');
  if tickets=0 then return ('x'||left(h,12))::bit(48)::bigint;end if;
  n:=('x'||left(h,8))::bit(32)::bigint;
  if n<(4294967296::bigint/tickets)*tickets then return n;end if;
  attempt:=attempt+1;
 end loop;
end $$;
revoke all on function shadrop_internal.game_commit(bigint,text),shadrop_internal.game_take(bigint,text,text,jsonb),
 shadrop_internal.game_receipt(bigint,text,text,uuid),shadrop_internal.game_draw(bytea,text,uuid,int,int) from public,anon,authenticated;

-- Patch only the draw and response. Abort on unexpected definitions.
do $migration$
declare f regprocedure; src text; a text; b text; patch text[];
begin
 f:='public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure;
 src:=replace(pg_get_functiondef(f),chr(13),'');
 if position('shadrop_internal.game_' in src)=0 then
  foreach patch slice 1 in array array[
   array[$p$if op='free_status' then$p$,$p$if op='game_commit' then return shadrop_internal.game_commit(tid,cmd->>'mode');end if;
 if op='free_status' then$p$]
  ] loop
   a:=patch[1]; b:=patch[2];
   if array_length(string_to_array(src,a),1) is distinct from 2 then raise exception 'Unexpected % at %',f,a;end if;
   src:=replace(src,a,b);
  end loop;
  execute src;
 end if;
 f:='public.shadrop_upgrade(bigint,jsonb)'::regprocedure;
 src:=replace(pg_get_functiondef(f),chr(13),'');
 if position('shadrop_internal.game_' in src)=0 then
  foreach patch slice 1 in array array[
   array[$p$declare$p$,$p$declare
 draw_key bytea;$p$],
   array[$p$-- First 48 random bits of a server-generated UUID. Same 97.5% ratio as preview.$p$,$p$draw_key:=shadrop_internal.game_take(tid,'upgrade','upgrade',cmd);$p$],
   array[$p$('x'||left(replace(gen_random_uuid()::text,'-',''),12))::bit(48)::bigint$p$,$p$coalesce(shadrop_internal.game_draw(draw_key,'upgrade',rid,1,0),('x'||left(replace(gen_random_uuid()::text,'-',''),12))::bit(48)::bigint)$p$],
   array[$p$return jsonb_build_object('won',prev.won$p$,$p$return shadrop_internal.game_receipt(tid,'upgrade','upgrade',rid)||jsonb_build_object('won',prev.won$p$],
   array[$p$return jsonb_build_object('won',win$p$,$p$return shadrop_internal.game_receipt(tid,'upgrade','upgrade',rid)||jsonb_build_object('won',win$p$]
  ] loop
   a:=patch[1]; b:=patch[2];
   if array_length(string_to_array(src,a),1) is distinct from 2 then raise exception 'Unexpected % at %',f,a;end if;
   src:=replace(src,a,b);
  end loop;
  execute src;
 end if;
 f:='shadrop_internal.open_cases(bigint,jsonb)'::regprocedure;
 src:=replace(pg_get_functiondef(f),chr(13),'');
 if position('shadrop_internal.game_' in src)=0 then
  foreach patch slice 1 in array array[
   array[$p$declare$p$,$p$declare
 draw_key bytea;$p$],
   array[$p$for i in 1..n loop$p$,$p$draw_key:=shadrop_internal.game_take(tid,'case',k,cmd);
 for i in 1..n loop$p$],
   array[$p$('x'||left(replace(gen_random_uuid()::text,'-',''),8))::bit(32)::bigint$p$,$p$coalesce(shadrop_internal.game_draw(draw_key,k,rid,i,tickets),('x'||left(replace(gen_random_uuid()::text,'-',''),8))::bit(32)::bigint)$p$],
   array[$p$return jsonb_build_object('prizes',prev.prizes$p$,$p$return shadrop_internal.game_receipt(tid,'case',k,rid)||jsonb_build_object('prizes',prev.prizes$p$],
   array[$p$return jsonb_build_object('prizes',prizes$p$,$p$return shadrop_internal.game_receipt(tid,'case',k,rid)||jsonb_build_object('prizes',prizes$p$]
  ] loop
   a:=patch[1]; b:=patch[2];
   if array_length(string_to_array(src,a),1) is distinct from 2 then raise exception 'Unexpected % at %',f,a;end if;
   src:=replace(src,a,b);
  end loop;
  execute src;
 end if;
 f:='shadrop_internal.free_case(bigint,jsonb)'::regprocedure;
 src:=replace(pg_get_functiondef(f),chr(13),'');
 if position('shadrop_internal.game_' in src)=0 then
  foreach patch slice 1 in array array[
   array[$p$declare$p$,$p$declare
 draw_key bytea;$p$],
   array[$p$if picked is null and (opening or k='friendsbox') then$p$,$p$if picked is null and (opening or (k='friendsbox' and cmd->>'reveal'='true')) then
  draw_key:=shadrop_internal.game_take(pid,k,k,cmd);$p$],
   array[$p$('x'||left(replace(gen_random_uuid()::text,'-',''),8))::bit(32)::bigint$p$,$p$coalesce(shadrop_internal.game_draw(draw_key,k,rid,1,1000000),('x'||left(replace(gen_random_uuid()::text,'-',''),8))::bit(32)::bigint)$p$],
   array[$p$then return info;$p$,$p$then return info||shadrop_internal.game_receipt(pid,k,k,rid);$p$],
   array[$p$return jsonb_build_object('prizes',jsonb_build_array(prev.prize)$p$,$p$return shadrop_internal.game_receipt(pid,k,k,rid)||jsonb_build_object('prizes',jsonb_build_array(prev.prize)$p$],
   array[$p$return jsonb_build_object('prizes',jsonb_build_array(prize)$p$,$p$return shadrop_internal.game_receipt(pid,k,k,rid)||jsonb_build_object('prizes',jsonb_build_array(prize)$p$]
  ] loop
   a:=patch[1]; b:=patch[2];
   if array_length(string_to_array(src,a),1) is distinct from 2 then raise exception 'Unexpected % at %',f,a;end if;
   src:=replace(src,a,b);
  end loop;
  execute src;
 end if;
end $migration$;

alter function shadrop_internal.game_commit(bigint,text) security definer;
grant execute on function shadrop_internal.game_commit(bigint,text) to service_role;
