begin;
create function shadrop_internal.wallet_page(pid bigint, params jsonb)
returns jsonb language sql stable security definer set search_path='' as $$
with events as (
 select 't'||id ref,created_at,type kind,
 case when type in ('deposit','credit','gram_in','stars_in','gift_in','nft_in','usdt_in','rub_in') then 'in'
 when type in ('withdraw','withdrawal','gram_out','stars_out','gift_out','nft_out','usdt_out','rub_out') then 'out' else 'other' end category,
 amount::numeric*case currency when 'THIRD' then 1 when 'USDT' then 2 else 3 end thirds,
 null::bigint cost,null::text title,'paid' status
 from public.shadrop_transactions where telegram_id=pid and type not in ('stake','win')
 union all
 select 'w'||id,created_at,'withdrawal','out',-amount_thirds,null,method,status
 from public.shadrop_withdrawals where telegram_id=pid
 union all
 select 'r'||r.request,r.created_at,'upgrade','games',case when r.won then r.target else 0 end,r.stake,c.name,
 case when r.won then 'won' else 'lost' end
 from shadrop_internal.rounds r left join shadrop_internal.upgrade_catalog c on c.code=r.gift where r.player=pid
 union all
 select 'c'||o.request,o.created_at,o.slug,'games',g.total,o.cost,g.names,'opened'
 from shadrop_internal.case_orders o cross join lateral (
 select sum(c.price*3) total,string_agg(c.name,', ') names from jsonb_array_elements(o.prizes) j
 join shadrop_internal.upgrade_catalog c on c.code=j->>'code'
 ) g where o.player=pid
), page as (
 select * from events where (params->>'filter'='all' or category=params->>'filter')
 and (params->>'before' is null or (created_at,ref)<((params->>'before')::timestamptz,params->>'ref'))
 order by created_at desc,ref desc limit 21
)
select jsonb_build_object('entries',coalesce(jsonb_agg(page order by created_at desc,ref desc),'[]')) from page
$$;
revoke all on function shadrop_internal.wallet_page(bigint,jsonb) from public,anon,authenticated;
grant execute on function shadrop_internal.wallet_page(bigint,jsonb) to service_role;
do $$
declare src text:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
begin
 if position('if op=''read'' then' in src)=0 then raise exception 'missing hook';end if;
 execute replace(src,'if op=''read'' then',$hook$
 if op='wallet' then
  if p.blocked or cfg.maintenance then return result;end if;
  return shadrop_internal.wallet_page(tid,cmd);
 end if;
 if op='read' then$hook$);
end $$;
commit;
