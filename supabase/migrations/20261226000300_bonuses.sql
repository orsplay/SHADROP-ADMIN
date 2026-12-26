create table shadrop_internal.bonus_state(
 player bigint primary key references public.shadrop_players(telegram_id) on delete cascade,
 claimed_level integer not null default 1 check (claimed_level between 1 and 999),
 last_attempt timestamptz
);
create table shadrop_internal.promo_codes(
 id bigint generated always as identity primary key,
 code text unique not null check(code ~ '^[A-Z0-9_-]{4,32}$'),
 stars integer not null check(stars>0),
 expires_at timestamptz not null,
 uses_left integer not null check(uses_left>=0)
);
revoke all on shadrop_internal.bonus_state,shadrop_internal.promo_codes from public,anon,authenticated;

create function shadrop_internal.bonus(tid bigint,cmd jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
 state shadrop_internal.bonus_state;
 promo shadrop_internal.promo_codes;
 amount_in bigint:=0; turnover numeric; reached integer; kind text; opid text;
begin
 perform 1 from public.shadrop_players where telegram_id=tid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'closed';end if;
 insert into shadrop_internal.bonus_state(player) values(tid) on conflict do nothing;
 select * into strict state from shadrop_internal.bonus_state where player=tid for update;
 if cmd->>'action'='claim_levels' then
  select coalesce(sum(stake),0)/3.0 into turnover from shadrop_internal.rounds where player=tid;
  -- Same level thresholds as the daily payout. Sum each unclaimed level at its own rank.
  select max(k+1),sum(case when k>=99 then 250 when k>=74 then 150 when k>=49 then 100
    when k>=34 then 75 when k>=19 then 50 when k>=9 then 40 when k>=6 then 30 when k>=2 then 20 else 13 end)
  into reached,amount_in from generate_series(state.claimed_level,998) k
  where turnover>=100*k*k+19900::bigint*k*(k-1)/9702;
  if reached is null then return jsonb_build_object('bonusError','claimed');end if;
  update shadrop_internal.bonus_state set claimed_level=reached where player=tid;
  kind:='level_up';opid:='level-up:'||tid||':'||reached;
 elsif cmd->>'action'='promo' then
  if state.last_attempt>clock_timestamp()-interval '3 seconds' then return jsonb_build_object('bonusError','slow');end if;
  update shadrop_internal.bonus_state set last_attempt=clock_timestamp() where player=tid;
  select * into promo from shadrop_internal.promo_codes where code=upper(trim(cmd->>'code')) for update;
  if not found or promo.expires_at<=clock_timestamp() or promo.uses_left=0 then return jsonb_build_object('bonusError','invalid');end if;
  kind:='promo';opid:='promo:'||promo.id||':'||tid;
  if exists(select from public.shadrop_transactions where operation_id=opid) then return jsonb_build_object('bonusError','used');end if;
  update shadrop_internal.promo_codes set uses_left=uses_left-1 where id=promo.id;
  amount_in:=promo.stars;
 else raise exception 'closed';
 end if;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(tid,opid,kind,amount_in,'XTR');
 update public.shadrop_players set balance_thirds=balance_thirds+3*amount_in where telegram_id=tid;
 return jsonb_build_object('bonusStars',amount_in);
end $$;
revoke all on function shadrop_internal.bonus(bigint,jsonb) from public,anon,authenticated;

grant select,insert,update on shadrop_internal.bonus_state to service_role;
grant select,update on shadrop_internal.promo_codes to service_role;
grant execute on function shadrop_internal.bonus(bigint,jsonb) to service_role;

-- Keep the existing session checks, permissions and state serialization.
do $$
declare src text:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
begin
 if position('if op=''case_open'' then' in src)=0 or position('''nextAt'',coalesce' in src)=0
 or position('claim_levels' in src)>0 then raise exception 'Unexpected player handler';end if;
 src:=replace(src,'if op=''case_open'' then',$patch$if op in ('promo','claim_levels') then
  result:=shadrop_internal.bonus(tid,cmd);
  return result||public.shadrop_player_request(session_hash,'{"action":"state"}'::jsonb);
 end if;
 if op='case_open' then$patch$);
 src:=replace(src,'''nextAt'',coalesce',$patch$'claimedLevel',coalesce((select claimed_level from shadrop_internal.bonus_state where player=tid),1),
   'nextAt',coalesce$patch$);
 execute src;
end $$;
