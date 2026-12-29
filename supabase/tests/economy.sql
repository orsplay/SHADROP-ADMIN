-- Use a fresh migrated test database with one owner and active quotes. Changes roll back.
begin;
do $test$
declare r jsonb; c jsonb; d jsonb; id bigint; dt date:=(now() at time zone 'UTC')::date;
begin
 begin perform public.shadrop_economy();raise exception 'no owner';exception when raise_exception then if sqlerrm<>'denied' then raise;end if;end;
 perform set_config('request.jwt.claim.sub',(select user_id::text from public.shadrop_staff where active and role='owner' limit 1),true);
 r:=public.shadrop_economy();c:=r->'config';id:=(r->>'revision')::bigint;
 if c->>'ref' is distinct from '10' or shadrop_internal.rake_total(dt,20000)<>15000 or shadrop_internal.week_total(dt,5000)<>60000 then raise exception 'existing';end if;
 begin perform public.shadrop_economy(id,c-'daily');raise exception 'missing field';exception when raise_exception then if sqlerrm<>'invalid' then raise;end if;end;
 d:=c||'{"stake":4,"rake":0.2,"cash":3,"ref":9,"base":110}';
 r:=public.shadrop_economy(id,d);
 if r->'config'<>d then raise exception 'save';end if;
 begin perform public.shadrop_economy(id,c);raise exception 'race';exception when raise_exception then if sqlerrm<>'stale' then raise;end if;end;
 if shadrop_internal.rake_total(dt,1000)<>1000 or shadrop_internal.rake_total(dt+1,1000)<>2000
 or shadrop_internal.week_total(dt+8,1000)<>30000 then raise exception 'periods';end if;
 update shadrop_internal.economy set since=now()-interval '1 second' where revision=(r->>'revision')::bigint;
 if shadrop_internal.reward_terms()->>'stake'<>'4' then raise exception 'current';end if;
end $test$;
insert into public.shadrop_players(telegram_id,first_name,balance_thirds) values(899999999990001,'test',20000);
insert into shadrop_internal.play_days values(899999999990001,(now() at time zone 'UTC')::date,300,300,0);
insert into public.shadrop_sessions(token_hash,telegram_id,expires_at) values(repeat('9',64),899999999990001,now()+interval '1 minute');
set local role service_role;
do $verify$
declare r jsonb;
begin
 r:=public.shadrop_player_request(repeat('9',64),'{"action":"state"}');
 if r#>>'{rules,economy,stake}' is distinct from '4' then raise exception 'state';end if;
 r:=public.shadrop_player_request(repeat('9',64),'{"action":"daily"}');
 if r#>>'{rules,economy,stake}' is distinct from '4' then raise exception 'daily';end if;
 r:=public.shadrop_player_request(repeat('9',64),'{"action":"programs"}');
 if r->>'rakeback' is distinct from '300' or (r#>>'{staking,limit}')::numeric<110 then raise exception 'programs failed';end if;
 r:=public.shadrop_player_request(repeat('9',64),jsonb_build_object('action','stake_start','key',r->>'key','mode','add','source','balance','kopecks',1000,'agreedRate',4,'quote',r#>>'{staking,quote}'));
 if r#>>'{staking,positions,balance,rate}' is distinct from '4' then raise exception 'missing position';end if;
end $verify$;
reset role;
do $verify$
begin
 update shadrop_internal.economy set config=jsonb_set(config,'{stake}','5') where since=now()-interval '1 second';
 update shadrop_internal.stake_lots set due=now() where player=899999999990001;
 perform shadrop_internal.stake_accrue(899999999990001);
 if (select daily_units from shadrop_internal.reward_account where player=899999999990001)<>(select principal*40 from shadrop_internal.stake_lots where player=899999999990001) then raise exception 'locked rate';end if;
end $verify$;
rollback;
