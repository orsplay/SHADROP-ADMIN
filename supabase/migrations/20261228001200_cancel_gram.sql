-- Use the authenticated player id in the existing player request dispatcher.
do $migration$
declare
 src text:=pg_get_functiondef('public.shadrop_player_request'::regproc);
 anchor text:='if op=''wallet'' then';
 branch text:=$branch$if op='gram_cancel' then
  if p.blocked or cfg.maintenance then raise exception 'closed';end if;
  declare w public.shadrop_withdrawals;
  begin
   -- Lock in the same order as manual approval. The payout worker skips locked rows.
   select * into w from public.shadrop_withdrawals
    where id=(cmd->>'id')::bigint and telegram_id=tid and method='GRAM' for update;
   if not found then return '{"cancelled":false}'::jsonb;end if;
   if w.status<>'pending' then return jsonb_build_object('cancelled',w.status='cancelled');end if;
   update shadrop_internal.gram_payouts set approved=false,finished=now()
    where id=w.id and started is null and finished is null and tx_hash is null and not automated;
   if not found then return '{"cancelled":false}'::jsonb;end if;
   update public.shadrop_withdrawals set status='cancelled' where id=w.id;
   update public.shadrop_players set balance_thirds=balance_thirds+w.amount_thirds where telegram_id=tid;
   if not found then raise exception 'closed';end if;
   return '{"cancelled":true}'::jsonb;
  end;
 end if;
 $branch$;
begin
 if position(anchor in src)=0 or position('gram_cancel' in src)>0 then raise exception 'Unexpected player dispatcher';end if;
 execute replace(src,anchor,branch||anchor);
end $migration$;
