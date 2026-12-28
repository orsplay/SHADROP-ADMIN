CREATE OR REPLACE FUNCTION shadrop_internal.credit_gram(tx jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare m jsonb:=tx->'in_msg'; d jsonb:=tx->'description';
 memo text:=m#>>'{message_content,hash}'; o shadrop_internal.gram_orders;
begin
 if (memo is not null and tx->>'hash' ~ '^[A-Za-z0-9+/]{43}=$'
  and (tx->>'mc_block_seqno')::bigint>0
  and ((tx->>'end_status'='active' and d @> '{"aborted":false,"compute_ph":{"success":true}}')
   -- A non-bounceable transfer can fund an undeployed wallet. Match the private invoice receiver below, independent of payouts.
   or (tx->>'end_status'='uninit' and m @> '{"bounce":false}'
    and d @> '{"type":"ord","destroyed":false,"compute_ph":{"skipped":true,"reason":"no_state"}}'
    and (d#>>'{credit_ph,credit}')::numeric=(m->>'value')::numeric
    and (m->>'value')::numeric>0
    and tx->'out_msgs'='[]'::jsonb))
  and (d->'action' is null or d->'action'='null' or d->'action' @> '{"success":true}')
  and m @> '{"bounced":false}'
 ) is not true then return false; end if;
 update shadrop_internal.gram_orders set tx_hash=tx->>'hash',paid_at=to_timestamp((tx->>'now')::bigint)
 where body_hash=memo and tx_hash is null
  and receiver=lower(tx->>'account') and receiver=lower(m->>'destination')
  and sender=lower(m->>'source') and nano::text=m->>'value'
  and to_timestamp((tx->>'now')::bigint) between created_at-interval '30 seconds' and created_at+interval '15 minutes'
 returning * into o;
 if not found then return false; end if;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(o.uid,'gram:'||o.id,'gram_in',o.stars,'XTR');
 update public.shadrop_players set balance_thirds=balance_thirds+o.stars::bigint*3 where telegram_id=o.uid;
 return true;
end $function$;
