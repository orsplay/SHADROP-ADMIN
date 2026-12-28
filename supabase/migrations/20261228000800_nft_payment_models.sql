-- Expose only credited model metadata to staff. Amount stays on the original ledger entry.
create view shadrop_internal.payment_nft_models with (security_barrier=true) as
 select 'telegram-nft:'||n.nft as operation_id,n.sender,c.name,c.collection,c.image
 from shadrop_internal.received_nfts n
 join shadrop_internal.upgrade_catalog c on c.code=n.code
 where n.status='inventory' and (select public.shadrop_has_access(false));
revoke all on shadrop_internal.payment_nft_models from public,anon;
grant select on shadrop_internal.payment_nft_models to authenticated;

create or replace function public.shadrop_payments(filters jsonb default '{}')
returns jsonb language sql stable security invoker set search_path='' as $$
with params as (select nullif(filters->>'player','')::bigint pid),
 ledger as (
 select 'T'||t.id as ref,t.telegram_id,t.created_at,t.type as kind,
 case when t.type in ('withdraw','withdrawal','gram_out','stars_out','gift_out','nft_out') then 'out'
 when t.amount>0 then 'in' else 'expense' end as category,
 t.amount::numeric*case t.currency when 'THIRD' then 1 when 'USDT' then 2 else 3 end as amount,
 case when t.type in ('gift_in','gift_out','nft_in','nft_out') then 'NFT' when t.type like 'gram_%' then 'GRAM' when t.currency='USDT' then 'USD' else 'XTR' end as unit,
 case when t.type in ('gift_in','gift_out','nft_in','nft_out') then 'NFT' when t.type like 'gram_%' then 'GRAM' when t.type='admin_credit' then 'USD' when t.type in ('stake','win','sale','level_reward') then 'SHADROP' else 'STARS' end as method,
 'paid' as status,t.operation_id as hash,g.name as item,g.collection as collection,g.image as image,a.detail as note
 from public.shadrop_transactions t
 left join shadrop_internal.payment_nft_models g
  on t.type='nft_in' and g.operation_id=t.operation_id and g.sender=t.telegram_id
 left join public.shadrop_actions a on a.request_id::text=t.operation_id and a.telegram_id=t.telegram_id
 where (t.telegram_id=(select pid from params) or ((select pid from params) is null and t.type in ('deposit','gram_in','stars_in','gift_in','nft_in','withdraw','withdrawal','gram_out','stars_out','gift_out','nft_out')))
 union all
 select 'W'||w.id,w.telegram_id,w.created_at,'withdrawal','out',-w.amount_thirds,
 case when upper(w.method) in ('GIFT','NFT') then 'NFT' when upper(w.method) in ('USD','USDT') then 'USD' when upper(w.method) in ('GRAM','RUB') then upper(w.method) else 'XTR' end,
 w.method,w.status,null,null,null,null,null from public.shadrop_withdrawals w where (select pid from params) is null or w.telegram_id=(select pid from params)
 union all
 select 'G'||a.request_id,a.telegram_id,a.created_at,'gift','gift',3*coalesce(i.price,c.price),'NFT','NFT','paid',a.request_id::text,
 coalesce(i.name,c.name,split_part(a.detail,' · ',1)),i.collection,coalesce(i.image,'catalog_export/Gift_'||c.code||'/base.webp'),a.detail
 from public.shadrop_actions a left join public.shadrop_inventory i on i.gift_id=a.request_id::text
 left join public.shadrop_gift_catalog c on c.name=split_part(a.detail,' · ',1) where a.kind='gift' and a.telegram_id=(select pid from params)
 union all
 select 'N'||r.request,r.player,r.created_at,'gift_win','gift',r.target,'NFT','NFT','paid',r.request::text,c.name,c.collection,c.image,null
 from shadrop_internal.rounds r join shadrop_internal.upgrade_catalog c on c.code=r.gift where r.player=(select pid from params) and r.won
 union all
 select 'S'||r.request,r.player,r.created_at,'gift_stake','gift',-r.stake,'NFT','NFT','paid',r.request::text,
 r.spent_item->>'name',r.spent_item->>'collection',r.spent_item->>'image',null
 from shadrop_internal.rounds r where r.player=(select pid from params) and r.spent_item is not null
), scoped as (
 select *,case when kind in ('deposit','gram_in','stars_in','gift_in','nft_in','withdraw','withdrawal','gram_out','stars_out','gift_out','nft_out') then 'cash'
 when kind in ('stake','win','gift_stake','gift_win') then 'games' else 'internal' end as section from ledger
), rows as materialized (
 select l.*,p.first_name,p.username,p.photo_url from scoped l join public.shadrop_players p using(telegram_id)
 where (coalesce(filters->>'section','')='' or section=filters->>'section')
 and (coalesce(filters->>'tab','')='' or category=filters->>'tab')
 and (coalesce(filters->>'kind','')='' or kind=filters->>'kind')
 and (coalesce(filters->>'method','')='' or method=filters->>'method')
 and (coalesce(filters->>'unit','')='' or unit=filters->>'unit')
 and (coalesce(filters->>'ref','')='' or ref=filters->>'ref')
 and (coalesce(filters->>'days','')='' or l.created_at>=date_trunc('day',now(),'UTC')-(nullif(filters->>'days','')::int-1)*interval '1 day')
 and (coalesce(filters->>'q','')='' or strpos(lower(concat_ws(' ',ref,substring(ref from 2),l.telegram_id,p.username,p.first_name,hash,item)),lower(left(filters->>'q',100)))>0)
)
select jsonb_build_object('total',count(*),'credits',count(*) filter(where category='in'),
 'payouts',count(*) filter(where category='out'),
 'volume',coalesce(sum(abs(amount)) filter(where status='paid' and category<>'gift' and unit<>'NFT'),0),
 'methods',(select jsonb_agg(distinct method) from ledger),
 'stats',case when (select pid from params) is not null then (select jsonb_build_object(
 'inflow',coalesce(sum(amount) filter(where section='cash' and unit<>'NFT' and category='in' and status='paid'),0),
 'outflow',coalesce(sum(abs(amount)) filter(where section='cash' and unit<>'NFT' and category='out' and status='paid'),0),
 'pending',coalesce(sum(abs(amount)) filter(where unit<>'NFT' and status in ('pending','processing')),0),
 'rounds',count(*) filter(where kind in ('stake','gift_stake')),
 'wins',count(*) filter(where kind in ('win','gift_win')),
 'wagered',coalesce(sum(abs(amount)) filter(where kind in ('stake','gift_stake')),0),
 'won',coalesce(sum(amount) filter(where kind in ('win','gift_win')),0),
 'credits',coalesce(sum(amount) filter(where kind='admin_credit'),0),
 'sold',coalesce(sum(amount) filter(where kind='sale'),0),
 'rewards',coalesce(sum(amount) filter(where kind='level_reward'),0),
 'inventory',(select count(*) from public.shadrop_inventory where telegram_id=(select pid from params)),
 'worth',(select coalesce(sum(price)*3,0) from public.shadrop_inventory where telegram_id=(select pid from params))
 ) from scoped) end,
 'items',coalesce((select jsonb_agg(to_jsonb(page)) from (
 select * from rows order by created_at desc,ref desc limit 20 offset greatest(0,coalesce((filters->>'offset')::int,0))) page),'[]'::jsonb))
from rows having (select public.shadrop_has_access(false))
$$;