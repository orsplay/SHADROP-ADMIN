begin;
create table shadrop_internal.case_prizes (
 slug text, cost int not null check(cost>0), slot int, code text not null references shadrop_internal.upgrade_catalog(code),
 worth int not null, weight int not null check(weight>0), primary key(slug,slot)
);
create table shadrop_internal.case_orders (
 player bigint references public.shadrop_players, request uuid, slug text not null, quantity int not null,
 cost int not null, prizes jsonb not null, created_at timestamptz default now(), primary key(player,request)
);
revoke all on shadrop_internal.case_prizes, shadrop_internal.case_orders from public,anon,authenticated;
insert into shadrop_internal.case_prizes values
('anime',99,0,'base_5170144170496491616',50,45767),
('anime',99,1,'base_5168043875654172773',100,50922),
('anime',99,2,'nft_5886387158889005864_5244863909818571734',585,3000),
('anime',99,3,'nft_5856973938650776169_5294521741874325183',1306,300),
('anime',99,4,'nft_5836780359634649414_5231436240028461508',8388,10),
('anime',99,5,'nft_5832279504491381684_5355121484153007880',41250,1),
('comics',199,0,'base_5170564780938756245',50,47193),
('comics',199,1,'base_5168043875654172773',100,32752),
('comics',199,2,'nft_5999298447486747746_5323630221298014770',585,18000),
('comics',199,3,'nft_6003643167683903930_5231445405488668971',1306,2000),
('comics',199,4,'nft_5868220813026526561_5289822678285316783',8388,50),
('comics',199,5,'nft_5859442703032386168_5375384190667747835',41250,5),
('girls',299,0,'base_5170314324215857265',50,29236),
('girls',299,1,'base_5170690322832818290',100,36654),
('girls',299,2,'nft_5895544372761461960_5411139587248517537',585,30000),
('girls',299,3,'nft_5915502858152706668_5397726687850944310',1306,4000),
('girls',299,4,'nft_5879737836550226478_5233594937836068831',8388,100),
('girls',299,5,'nft_5868659926187901653_5292214348003959542',41250,10),
('ice',499,0,'base_6028601630662853006',50,12202),
('ice',499,1,'base_5170521118301225164',100,29578),
('ice',499,2,'nft_6023679164349940429_5379806469384335415',585,46000),
('ice',499,3,'nft_5825480571261813595_5429368789957372593',1306,12000),
('ice',499,4,'nft_6014675319464657779_5407034070959946546',8388,200),
('ice',499,5,'nft_5915521180483191380_5407118600211293224',41250,20);
create function shadrop_internal.open_cases(tid bigint,cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 rid uuid:=(cmd->>'request')::uuid; k text:=cmd->>'slug'; n int:=(cmd->>'quantity')::int;
 funds bigint; fee int; prev shadrop_internal.case_orders; prize shadrop_internal.upgrade_catalog;
 roll bigint; prizes jsonb:='[]'; gid text;
begin
 if rid is null or k is null or n is null or n not between 1 and 10 then raise exception 'invalid';end if;
 select balance_thirds into funds from public.shadrop_players where telegram_id=tid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'locked';end if;
 select * into prev from shadrop_internal.case_orders where player=tid and request=rid;
 if found then
  if prev.slug<>k or prev.quantity<>n then raise exception 'invalid';end if;
  return jsonb_build_object('prizes',prev.prizes);
 end if;
 select min(p.cost)*n*3 into fee from shadrop_internal.case_prizes p
 join shadrop_internal.upgrade_catalog c on c.code=p.code and c.price=p.worth
 where p.slug=k having sum(weight)=100000 and min(p.cost)=max(p.cost);
 if fee is null or fee is distinct from (cmd->>'cost')::int then raise exception 'invalid';end if;
 if funds<fee then raise exception 'funds';end if;
 update public.shadrop_players set balance_thirds=funds-fee where telegram_id=tid;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(tid,'case:'||tid||':'||rid,'stake',-fee,'THIRD');
 for i in 1..n loop
  loop
   roll:=('x'||left(replace(gen_random_uuid()::text,'-',''),8))::bit(32)::bigint;
   exit when roll<4294900000;
  end loop;
  select c.* into strict prize from (
   select code,slot,sum(weight) over(order by slot) cap from shadrop_internal.case_prizes where slug=k
  ) t join shadrop_internal.upgrade_catalog c using(code)
  where t.cap>roll%100000 order by t.slot limit 1;
  gid:='case:'||tid||':'||rid||':'||i;
  insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price)
  values(tid,gid,prize.name,prize.collection,prize.image,prize.price);
  prizes:=prizes||jsonb_build_array(jsonb_build_object('code',prize.code,'gift_id',gid));
  perform shadrop_internal.live_win(tid,clock_timestamp(),prize.code,prize.price*3);
 end loop;
 delete from public.shadrop_live_wins where id in (select id from public.shadrop_live_wins order by id desc offset 20);
 insert into shadrop_internal.case_orders(player,request,slug,quantity,cost,prizes) values(tid,rid,k,n,fee,prizes);
 return jsonb_build_object('prizes',prizes);
end $$;
revoke all on function shadrop_internal.open_cases(bigint,jsonb) from public,anon,authenticated;
grant execute on function shadrop_internal.open_cases(bigint,jsonb) to service_role;
do $install$
declare src text; marker text:=' if op=''reveal_win'' then';
begin
 src:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
 if position(marker in src)=0 then raise exception 'unexpected player API';end if;
 execute replace(src,marker,$body$
 if op='case_open' then
  result:=shadrop_internal.open_cases(tid,cmd);
  return result||public.shadrop_player_request(session_hash,'{"action":"state"}'::jsonb);
 end if;
$body$||marker);
end $install$;
commit;