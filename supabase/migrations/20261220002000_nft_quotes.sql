begin;
create table shadrop_internal.tg_floors(
 code text primary key, gram numeric, observed timestamptz not null
);
create table shadrop_internal.market_auth(
 scope text primary key, digest text not null, activated timestamptz default now(), seen timestamptz
);
revoke all on shadrop_internal.market_auth,shadrop_internal.tg_floors from public,anon,authenticated;
create function public.shadrop_quotes_upload(secret text, quotes jsonb) returns integer
language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 if not exists(select 1 from shadrop_internal.market_auth where scope='quotes' and digest=encode(sha256(convert_to(secret,'UTF8')),'hex')) then raise exception 'denied'; end if;
 if jsonb_array_length(quotes)>500 then raise exception 'limit';end if;
 insert into shadrop_internal.tg_floors as t
 select q.code,q.gram,now()-make_interval(secs=>q.age)
 from jsonb_to_recordset(quotes) q(code text,gram numeric,age integer)
 join shadrop_internal.upgrade_catalog c on c.code=q.code
 where q.age between 0 and 28800 and (q.gram is null or q.gram between 0.000000001 and 100000000)
 on conflict(code) do update set gram=excluded.gram,observed=excluded.observed where t.observed<excluded.observed;
 get diagnostics n=row_count;
 return n;
end $$;
create index portals_model_idx on shadrop_internal.portals_prices ((regexp_replace(lower(collection),'[^a-z0-9]','','g')),lower(model));
create view shadrop_internal.nft_prices as
select c.code,c.name,c.collection,p.floor_gram as portals,t.gram as telegram,
 ceil(least(p.floor_gram,t.gram)*1.10/0.016)::bigint as stars
from shadrop_internal.upgrade_catalog c
left join shadrop_internal.portals_prices p on regexp_replace(lower(p.collection),'[^a-z0-9]','','g')=regexp_replace(lower(c.collection),'[^a-z0-9]','','g')
 and lower(p.model)=lower(c.name) and p.source_at>now()-interval '2 hours'
left join shadrop_internal.tg_floors t on c.code=t.code and t.observed>now()-interval '8 hours'
where left(c.code,4)='nft_';
create function public.shadrop_market_prices() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_object_agg(collection,items),'{}'::jsonb) from (
 select collection,jsonb_object_agg(name,jsonb_build_object('floor_ton',least(portals,telegram),'stars',stars)) items
 from shadrop_internal.nft_prices where stars>0 group by collection) v;
$$;
grant execute on function public.shadrop_market_prices(),public.shadrop_quotes_upload(text,jsonb) to anon,authenticated;
do $$
declare src text:=pg_get_functiondef('public.shadrop_upgrade(bigint,jsonb)'::regprocedure);
begin
 if strpos(src,'if not found or item.price*3<>prize')=0 then raise exception 'unexpected upgrade';end if;
 execute replace(src,'if not found or item.price*3<>prize',
 $new$if not found then raise exception 'catalog';end if;
  if left(code_id,4)='nft_' then
   select q.stars into item.price from shadrop_internal.nft_prices q where q.code=code_id;
  end if;
  if item.price is null or item.price*3<>prize$new$);
end $$;
commit;
