begin;
set local lock_timeout='3s';
CREATE OR REPLACE FUNCTION shadrop_internal.wallet_page(pid bigint, params jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with events as not materialized (
 select 't'||id ref,created_at,type kind,
 case when type in ('deposit','credit','gram_in','stars_in','gift_in','nft_in','usdt_in','rub_in') then 'in'
 when type in ('withdraw','withdrawal','gram_out','stars_out','gift_out','nft_out','usdt_out','rub_out') then 'out' else 'other' end category,
 amount::numeric*case currency when 'THIRD' then 1 when 'USDT' then 2 else 3 end thirds,
 null::bigint cost,case when type='gram_in' then (
   select replace(trim_scale(o.nano::numeric / 1000000000)::text,'.',',') || ' GRAM'
   from shadrop_internal.gram_orders o
   where o.uid=pid and o.paid_at is not null and 'gram:'||o.id=t.operation_id
 ) end title,'paid' status,null::text mode,null::jsonb details
 from public.shadrop_transactions t where telegram_id=pid and type not in ('stake','win')
 union all
 select 'w'||w.id,w.created_at,case when n.id is null then 'withdrawal' else 'nft_out' end,'out',-w.amount_thirds,null,
 case when n.id is null then w.method else concat_ws(' · ',nullif(n.item->>'collection',''),n.item->>'name','25 Telegram Stars') end,w.status,null,null
 from public.shadrop_withdrawals w left join shadrop_internal.nft_payouts n using(id) where w.telegram_id=pid
 union all
 select 'r'||r.request,r.created_at,'upgrade','games',case when r.won then r.target else 0 end,r.stake,c.name,
 case when r.won then 'won' else 'lost' end,'upgrade',jsonb_build_object('target',r.target)
 from shadrop_internal.rounds r left join shadrop_internal.upgrade_catalog c on c.code=r.gift where r.player=pid
 union all
 select 'c'||o.request,o.created_at,o.slug,'games',g.total,o.cost,g.names,'opened','cases',jsonb_build_object('quantity',o.quantity)
 from shadrop_internal.case_orders o cross join lateral (
 select sum(coalesce((j->>'stars')::int,c.price)*3) total,string_agg(coalesce(c.name,'На баланс'),', ') names from jsonb_array_elements(o.prizes) j
 left join shadrop_internal.upgrade_catalog c on c.code=j->>'code'
 ) g where o.player=pid and not exists (
   select from shadrop_internal.pending_case_rewards pending where pending.player=pid and pending.request=o.request
 )
 union all
 -- credit is wallet-only. Include the returned gift in the gross value, once.
 select 'rocket:'||b.rid,b.placed,'rocket','games',
   b.credit+case when b.gift is not null and b.paid_x is not null then b.stake else 0 end,
   b.stake,b.gift->>'name',case when b.result='lost' then 'lost' else 'won' end,'rocket',
   jsonb_build_object('round',b.rid,'paid',b.paid_x,'result',b.result,'credit',b.credit)
 from shadrop_internal.rocket_bets b
 where b.player=pid and b.result in ('auto','manual','lost')
), page as (
 select * from events where (params->>'filter'='all' or category=params->>'filter')
 and (params->>'before' is null or (created_at,ref)<((params->>'before')::timestamptz,params->>'ref'))
 order by created_at desc,ref desc limit 21
)
select case when params->>'summary' in ('rocket','upgrade','cases') then
 (select jsonb_build_object('games',count(*),'net',coalesce(sum(thirds-cost),0),
   'wins',count(*) filter(where status='won' or (mode='cases' and thirds>cost)),
   'best',case when params->>'summary'='rocket' then max((details->>'paid')::int)
               else max(thirds) end)
  from events where mode=params->>'summary')
 else (select jsonb_build_object('entries',coalesce(jsonb_agg(page order by created_at desc,ref desc),'[]')) from page)
 end
$function$;
commit;
