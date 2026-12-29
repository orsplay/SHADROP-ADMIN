-- Run on migrated test database with active quotes. All changes roll back.
begin;
do $test$
declare pid bigint:=899999999990001; r jsonb; cmd jsonb; fx numeric; qty bigint; inv bigint;
begin
 insert into public.shadrop_players(telegram_id,first_name,balance_thirds) values(pid,'test',20000);
 insert into public.shadrop_inventory(telegram_id,gift_id,name,price) values(pid,gen_random_uuid()::text,'test',1) returning id into inv;
 r:=shadrop_internal.programs(pid,'{"action":"programs"}');
 fx:=(r#>>'{staking,quote}')::numeric;
 if not has_function_privilege('service_role','shadrop_internal.programs(bigint,jsonb)','execute')
 or has_function_privilege('service_role','shadrop_internal.base_programs(bigint,jsonb)','execute')
 or has_function_privilege('anon','shadrop_internal.programs(bigint,jsonb)','execute') then raise exception 'permissions';end if;
 if fx is null then raise exception 'rate unavailable';end if;
 if r#>>'{staking,limit}' is distinct from '100' then raise exception 'cap';end if;
 insert into shadrop_internal.play_days values(pid,current_date,ceil(100/fx),0,0);
 if shadrop_internal.stake_cap(pid,now())<>101 or shadrop_internal.stake_cap(pid,now()+interval '168 hours')<>100 then raise exception 'volume';end if;
 begin perform shadrop_internal.programs(pid,jsonb_build_object('action','stake_start','key',r->>'key','mode','add','source','balance','kopecks',11000,'quote',r#>>'{staking,quote}'));raise exception 'over';exception when raise_exception then if sqlerrm<>'limit' then raise;end if;end;
 cmd:=jsonb_build_object('action','stake_start','key',r->>'key','mode','add','source','balance','kopecks',8000,'quote',r#>>'{staking,quote}');
 r:=shadrop_internal.programs(pid,cmd);
 qty:=20000-(r->>'funds')::bigint;
 if qty<>floor(80/fx) then raise exception 'reserve';end if;
 begin perform shadrop_internal.programs(pid,cmd);raise exception 'replayed';exception when raise_exception then if sqlerrm<>'expired' then raise;end if;end;
 cmd:=cmd||jsonb_build_object('key',r->>'key','source','gifts','id',inv,'price',1);
 r:=shadrop_internal.programs(pid,cmd);
 begin delete from public.shadrop_inventory where id=inv;raise exception 'gift deleted';exception when foreign_key_violation then null;end;
 begin perform shadrop_internal.programs(pid,cmd||jsonb_build_object('key',r->>'key','mode','claim'));raise exception 'premature';exception when raise_exception then if sqlerrm<>'minimum' then raise;end if;end;
 update shadrop_internal.stake_lots set due=now()-interval '96 hours' where player=pid;
 r:=shadrop_internal.programs(pid,'{"action":"programs"}');
 if (r#>>'{staking,income}')::numeric<>(qty+3)*150 then raise exception 'accrual';end if;
 r:=shadrop_internal.programs(pid,cmd||jsonb_build_object('key',r->>'key','mode','claim'));
 if (r#>>'{staking,income}')::numeric<>0 then raise exception 'double';end if;
 r:=shadrop_internal.programs(pid,cmd||jsonb_build_object('key',r->>'key','mode','remove'));
 r:=shadrop_internal.programs(pid,cmd||jsonb_build_object('key',r->>'key','mode','remove','source','balance'));
 if (r->>'funds')::bigint<>20000+floor((qty+3)*.15) then raise exception 'return';end if;
end $test$;
rollback;
