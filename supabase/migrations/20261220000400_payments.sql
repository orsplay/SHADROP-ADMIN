begin;
-- Only the columns needed for gift history are readable by active staff.
alter table shadrop_internal.rounds enable row level security;
alter table shadrop_internal.upgrade_catalog enable row level security;
create policy team_round_history on shadrop_internal.rounds for select to authenticated using ((select public.shadrop_has_access(false)));
create policy team_catalog_history on shadrop_internal.upgrade_catalog for select to authenticated using ((select public.shadrop_has_access(false)));
grant select(player,request,stake,target,spent_item,won,gift,created_at) on shadrop_internal.rounds to authenticated;
grant select on shadrop_internal.upgrade_catalog to authenticated;
create function public.shadrop_payments(filters jsonb default '{}')
returns jsonb language sql stable security invoker set search_path='' as $$
with ledger as (
 select 'T'||t.id as ref,t.telegram_id,t.created_at,t.type as kind,
 case when t.type in ('withdraw','withdrawal','gram_out','stars_out') then 'out'
 when t.amount>0 then 'in' else 'expense' end as category,
 t.amount::numeric*case t.currency when 'THIRD' then 1 when 'USDT' then 2 else 3 end as amount,
 case when t.type like 'gram_%' then 'GRAM' when t.currency='USDT' then 'USD' else 'XTR' end as unit,
 case when t.type like 'gram_%' then 'GRAM' when t.type='admin_credit' then 'USD' when t.type in ('stake','win','sale','level_reward') then 'SHADROP' else 'STARS' end as method,
 'paid' as status,t.operation_id as hash,null::text as item,null::text as collection,null::text as image,a.detail as note
 from public.shadrop_transactions t left join public.shadrop_actions a on a.request_id::text=t.operation_id and a.telegram_id=t.telegram_id
 union all
 select 'W'||w.id,w.telegram_id,w.created_at,'withdrawal','out',-w.amount_thirds,
 case when upper(w.method) in ('USD','USDT') then 'USD' when upper(w.method) in ('GRAM','RUB') then upper(w.method) else 'XTR' end,
 w.method,w.status,null,null,null,null,null from public.shadrop_withdrawals w
 union all
 select 'G'||a.request_id,a.telegram_id,a.created_at,'gift','gift',3*coalesce(i.price,c.price),'NFT','NFT','paid',a.request_id::text,
 coalesce(i.name,c.name,split_part(a.detail,' · ',1)),i.collection,coalesce(i.image,'catalog_export/Gift_'||c.code||'/base.webp'),a.detail
 from public.shadrop_actions a left join public.shadrop_inventory i on i.gift_id=a.request_id::text
 left join public.shadrop_gift_catalog c on c.name=split_part(a.detail,' · ',1) where a.kind='gift'
 union all
 select 'N'||r.request,r.player,r.created_at,'gift_win','gift',r.target,'NFT','NFT','paid',r.request::text,c.name,c.collection,c.image,null
 from shadrop_internal.rounds r join shadrop_internal.upgrade_catalog c on c.code=r.gift where r.won
 union all
 select 'S'||r.request,r.player,r.created_at,'gift_stake','gift',-r.stake,'NFT','NFT','paid',r.request::text,
 r.spent_item->>'name',r.spent_item->>'collection',r.spent_item->>'image',null
 from shadrop_internal.rounds r where r.spent_item is not null
), rows as materialized (
 select l.*,p.first_name,p.username,p.photo_url from ledger l join public.shadrop_players p using(telegram_id)
 where (coalesce(filters->>'tab','')='' or category=filters->>'tab')
 and (coalesce(filters->>'kind','')='' or kind=filters->>'kind')
 and (coalesce(filters->>'method','')='' or method=filters->>'method')
 and (coalesce(filters->>'unit','')='' or unit=filters->>'unit')
 and (coalesce(filters->>'ref','')='' or ref=filters->>'ref')
 and (coalesce(filters->>'days','')='' or l.created_at>=date_trunc('day',now(),'UTC')-(nullif(filters->>'days','')::int-1)*interval '1 day')
 and (coalesce(filters->>'q','')='' or strpos(lower(concat_ws(' ',ref,substring(ref from 2),l.telegram_id,p.username,p.first_name,hash,item)),lower(left(filters->>'q',100)))>0)
)
select jsonb_build_object('total',count(*),'credits',count(*) filter(where category='in'),
 'payouts',count(*) filter(where category='out'),
 'volume',coalesce(sum(abs(amount)) filter(where status='paid' and category<>'gift'),0),
 'methods',(select jsonb_agg(distinct method) from ledger),
 'items',coalesce((select jsonb_agg(to_jsonb(page)) from (
 select * from rows order by created_at desc,ref desc limit 20 offset greatest(0,coalesce((filters->>'offset')::int,0))) page),'[]'::jsonb))
from rows having (select public.shadrop_has_access(false))
$$;
revoke all on function public.shadrop_payments(jsonb) from public,anon;
grant execute on function public.shadrop_payments(jsonb) to authenticated;
commit;
