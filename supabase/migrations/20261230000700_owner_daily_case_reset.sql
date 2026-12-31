begin;
set local lock_timeout='3s';

-- Keep the claim for replays, referral checks and reporting.
alter table shadrop_internal.free_claims add column reset_at timestamptz;
do $migration$
declare
 src text:=pg_get_functiondef('shadrop_internal.free_case(bigint,jsonb)'::regprocedure);
 marker text:='where player=pid and slug=k;';
begin
 if strpos(src,marker)=0 then raise exception 'Unexpected free_case cooldown';end if;
 execute replace(src,marker,'where player=pid and slug=k and reset_at is null;');
 src:=pg_get_functiondef('public.shadrop_owner_journal(date,date,uuid,text,text,int,int)'::regprocedure);
 marker:='''maintenance'',''permissions'') then a.detail';
 if strpos(src,marker)=0 then raise exception 'Unexpected journal detail filter';end if;
 execute replace(src,marker,'''maintenance'',''permissions'',''daily_reset'') then a.detail');
end
$migration$;

-- A confirmation can only release the exact cooldown displayed to the owner.
create function public.shadrop_owner_daily_case(player_id bigint, expected_claim uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor_id uuid:=auth.uid();
 last_claim shadrop_internal.free_claims;
 ready timestamptz;
begin
 perform 1 from public.shadrop_staff s where s.user_id=actor_id and s.active and s.role='owner'
   and shadrop_internal.session_ok(s.valid_after) for share;
 if not found then raise exception 'denied';end if;
 perform 1 from public.shadrop_players where telegram_id=player_id for update;
 if not found then raise exception 'player_not_found';end if;
 select * into last_claim from shadrop_internal.free_claims
 where player=player_id and slug='dailybox' and reset_at is null
 order by claimed_at desc limit 1;
 ready:=last_claim.claimed_at+interval '24 hours';
 if ready is null or ready<=clock_timestamp() then return '{"available":true}';end if;
 if expected_claim is null then
   return jsonb_build_object('claim',last_claim.request,'nextAt',ready);
 end if;
 if expected_claim<>last_claim.request then raise exception 'claim_changed';end if;
 update shadrop_internal.free_claims set reset_at=clock_timestamp()
 where player=player_id and request=expected_claim and slug='dailybox' and reset_at is null;
 if not found then raise exception 'claim_changed';end if;
 insert into public.shadrop_actions(request_id,actor,telegram_id,kind,detail)
 values(gen_random_uuid(),actor_id,player_id,'daily_reset','Снято ожидание кейса «Подарок дня»');
 return '{"ok":true}';
end $$;
revoke all on function public.shadrop_owner_daily_case(bigint,uuid) from public,anon,authenticated;
grant execute on function public.shadrop_owner_daily_case(bigint,uuid) to authenticated;
commit;
