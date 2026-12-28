-- Owner-only accounting snapshot. Never expose individual transfers or wallet keys.
create function public.shadrop_asset_summary() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if public.shadrop_has_access(true) is not true then raise exception 'denied'; end if;
 return jsonb_build_object(
  'balance',(select balance_nano from shadrop_internal.payout_node where heartbeat>now()-interval '2 minutes'),
  'rate',(select ton_micro from shadrop_internal.fx_quotes where traded_at between now()-interval '5 minutes' and now()),
  'incoming',(select coalesce(sum(nano),0) from shadrop_internal.gram_orders where paid_at is not null and tx_hash is not null),
  'outgoing',(select coalesce(sum(nano),0) from shadrop_internal.gram_payouts where tx_hash is not null),
  'pending',(select coalesce(sum(p.nano),0) from shadrop_internal.gram_payouts p join public.shadrop_withdrawals w using(id) where w.status in ('pending','processing')),
  'nft',(select jsonb_build_object(
    'received',count(*),'review',count(*) filter(where status='review'),
    'credited',count(*) filter(where status='inventory'),
    'stars',coalesce(sum(price) filter(where status='inventory'),0))
    from shadrop_internal.received_nfts)
 );
end $$;
revoke all on function public.shadrop_asset_summary() from public,anon;
grant execute on function public.shadrop_asset_summary() to authenticated;
