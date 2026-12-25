begin;
create function public.shadrop_stars_report(actor uuid, order_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select from public.shadrop_staff where user_id=actor and active and role='owner') then
  raise exception 'forbidden';
 end if;
 if order_id is not null then
  return (select jsonb_build_object('charge',charge,'stars',stars,'paid',paid_at,'refunded',refunded_at,'review',refund_review)
    from shadrop_internal.star_orders where id=order_id and paid_at is not null);
 end if;
 return (select jsonb_build_object(
   'today',coalesce(sum(stars) filter(where paid_at>=date_trunc('day',now(),'UTC')),0),
   'recent',coalesce(sum(stars) filter(where paid_at>now()-interval '21 days'),0),
   'total',coalesce(sum(stars),0))
   from shadrop_internal.star_orders where paid_at is not null and refunded_at is null);
end $$;
revoke all on function public.shadrop_stars_report(uuid,uuid) from public,anon,authenticated;
grant execute on function public.shadrop_stars_report(uuid,uuid) to service_role;
commit;
