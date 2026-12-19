begin;
alter table shadrop_internal.rounds add column spent_item jsonb, add column spin_position double precision;
create or replace function public.shadrop_upgrade(tid bigint,cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 rid uuid:=(cmd->>'request')::uuid; cost bigint:=(cmd->>'stake')::bigint; prize bigint:=(cmd->>'target')::bigint;
 code_id text:=cmd->>'gift'; item shadrop_internal.upgrade_catalog; prev shadrop_internal.rounds;
 source_id bigint:=(cmd->>'inventory')::bigint; spent public.shadrop_inventory;
 spin double precision; debit bigint;
 funds bigint; win boolean; roll bigint;
begin
 select balance_thirds into funds from public.shadrop_players where telegram_id=tid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'locked';end if;
 select * into prev from shadrop_internal.rounds where player=tid and request=rid;
 if found then
  if (cost,prize,code_id,source_id) is distinct from (prev.stake,prev.target,prev.gift,(prev.spent_item->>'id')::bigint) then raise exception 'invalid';end if;
  return jsonb_build_object('won',prev.won,'position',prev.spin_position);
 end if;
 if rid is null or cost is null or prize is null or cost<1 or prize<=cost or prize>9007199254740991 then raise exception 'invalid';end if;
 if source_id is null then
  debit:=cost;
  if cost>funds then raise exception 'funds';end if;
 else
  debit:=0;
  select * into spent from public.shadrop_inventory where telegram_id=tid and id=source_id for update;
  if not found or spent.price::numeric*3<>cost then raise exception 'inventory';end if;
 end if;
 if code_id is not null then
  select * into item from shadrop_internal.upgrade_catalog where code=code_id;
  if not found or item.price*3<>prize then raise exception 'catalog';end if;
 elsif funds-debit+prize>9007199254740991 then raise exception 'invalid';end if;
 -- First 48 random bits of a server-generated UUID. Same 98% ratio as preview.
 roll:=('x'||left(replace(gen_random_uuid()::text,'-',''),12))::bit(48)::bigint;
 win:=roll::numeric*100*prize < 281474976710656::numeric*98*cost;
 spin:=roll::double precision/281474976710656 - 0.49*cost/prize;
 if spin<0 then spin:=spin+1;end if;
 insert into shadrop_internal.rounds(player,request,stake,target,gift,won,spent_item,spin_position)
 values(tid,rid,cost,prize,code_id,win,case when source_id is not null then to_jsonb(spent) end,spin);
 update public.shadrop_players set balance_thirds=funds-debit+case when win and code_id is null then prize else 0 end where telegram_id=tid;
 if source_id is null then
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(tid,'stake:'||tid||':'||rid,'stake',-cost,'THIRD');
 else
  delete from public.shadrop_inventory where id=source_id and telegram_id=tid;
  if not found then raise exception 'inventory';end if;
 end if;
 if win and code_id is null then
  insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
  values(tid,'win:'||tid||':'||rid,'win',prize,'THIRD');
 elsif win then
  insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price)
  values(tid,'upgrade:'||tid||':'||rid,item.name,item.collection,item.image,item.price);
 end if;
 return jsonb_build_object('won',win,'position',spin);
end $$;
revoke all on function public.shadrop_upgrade(bigint,jsonb) from public,anon,authenticated;
grant execute on function public.shadrop_upgrade(bigint,jsonb) to service_role;
commit;
