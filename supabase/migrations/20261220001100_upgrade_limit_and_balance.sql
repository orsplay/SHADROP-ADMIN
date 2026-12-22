begin;
create or replace function public.shadrop_upgrade(tid bigint,cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 rid uuid:=(cmd->>'request')::uuid; cost bigint:=(cmd->>'stake')::bigint; prize bigint:=(cmd->>'target')::bigint;
 code_id text:=cmd->>'gift'; item shadrop_internal.upgrade_catalog; prev shadrop_internal.rounds;
 ids bigint[]; spent jsonb; total numeric;
 spin double precision; debit bigint;
 funds bigint; win boolean; roll bigint;
begin
 select balance_thirds into funds from public.shadrop_players where telegram_id=tid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'locked';end if;
 if cmd->>'inventory' is not null then
  if jsonb_typeof(cmd->'inventory')='array' then
   if jsonb_array_length(cmd->'inventory') not between 1 and 100 then raise exception 'inventory';end if;
   select array_agg(v::bigint order by v::bigint) into ids from jsonb_array_elements_text(cmd->'inventory') x(v);
  else ids:=array[(cmd->>'inventory')::bigint];end if;
 end if;
 select * into prev from shadrop_internal.rounds where player=tid and request=rid;
 if found then
  if (cost,prize,code_id,to_jsonb(ids)) is distinct from (prev.stake,prev.target,prev.gift,
    case when prev.spent_item is not null then coalesce(prev.spent_item->'ids',jsonb_build_array(prev.spent_item->'id')) end) then raise exception 'invalid';end if;
  return jsonb_build_object('won',prev.won,'position',prev.spin_position);
 end if;
 if rid is null or cost is null or prize is null or cost<1 or prize>cost::numeric*100 or prize<=cost or prize>9007199254740991 then raise exception 'invalid';end if;
 if ids is null then
  debit:=cost;
  if cost>funds then raise exception 'funds';end if;
 else
  debit:=coalesce((cmd->>'extra')::bigint,0);
  if debit<0 or debit>funds or debit>=cost then raise exception 'funds';end if;
  select jsonb_agg(to_jsonb(g) order by g.id),sum(g.price::numeric) into spent,total
  from (select * from public.shadrop_inventory where telegram_id=tid and id=any(ids) order by id for update) g;
  if spent is null or jsonb_array_length(spent)<>cardinality(ids) or total*3+debit<>cost then raise exception 'inventory';end if;
  if cardinality(ids)=1 then spent:=spent->0;
  else
   if code_id is null then raise exception 'target';end if;
   spent:=jsonb_build_object('ids',ids,'items',spent,'name','Набор × '||cardinality(ids),
    'image',spent->0->>'image','price',total);
  end if;
 end if;
 if code_id is not null then
  select * into item from shadrop_internal.upgrade_catalog where code=code_id;
  if not found or item.price*3<>prize then raise exception 'catalog';end if;
 elsif funds-debit+prize>9007199254740991 then raise exception 'invalid';end if;
 -- First 48 random bits of a server-generated UUID. Same 97.5% ratio as preview.
 roll:=('x'||left(replace(gen_random_uuid()::text,'-',''),12))::bit(48)::bigint;
 win:=roll::numeric*100*prize < 281474976710656::numeric*97.5*cost;
 spin:=roll::double precision/281474976710656 - 0.4875*cost/prize;
 if spin<0 then spin:=spin+1;end if;
 insert into shadrop_internal.rounds(player,request,stake,target,gift,won,spent_item,spin_position)
 values(tid,rid,cost,prize,code_id,win,spent,spin);
 update public.shadrop_players set balance_thirds=funds-debit+case when win and code_id is null then prize else 0 end where telegram_id=tid;
 if debit>0 then
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(tid,'stake:'||tid||':'||rid,'stake',-debit,'THIRD');
 end if;
 if ids is not null then
  delete from public.shadrop_inventory where id=any(ids) and telegram_id=tid;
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
