-- The invite PK fixes the host at registration. Track claims per deposit, not per guest.
create table shadrop_internal.referral_claims(
 deposit bigint primary key, host bigint not null, units bigint not null check(units>0),
 claimed_at timestamptz not null default now()
);
create index referral_claim_host on shadrop_internal.referral_claims(host);
create index if not exists referral_host on shadrop_internal.invites(host);
create view shadrop_internal.referral_deposits as
 select i.host,i.guest,t.id deposit,t.amount*300 units,c.deposit is not null claimed
 from shadrop_internal.invites i
 join public.shadrop_players g on g.telegram_id=i.guest
 join public.shadrop_transactions t on t.telegram_id=i.guest
 left join shadrop_internal.referral_claims c on c.deposit=t.id
 where not g.blocked and t.amount>0 and t.currency='XTR'
 and t.type in ('stars_in','gram_in','nft_in','gift_in')
 and (t.type<>'stars_in' or exists(
  select 1 from shadrop_internal.star_orders s where s.player=i.guest and 'stars:'||s.id=t.operation_id
  and s.paid_at is not null and s.refunded_at is null and not coalesce(s.refund_review,false)
 ));
revoke all on shadrop_internal.referral_deposits,shadrop_internal.referral_claims from public,anon,authenticated;

create or replace function shadrop_internal.referral_summary(pid bigint)
returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('total',(select count(*) from shadrop_internal.invites where host=pid),'funded',count(distinct guest),
  'ready',coalesce(sum(units) filter(where not claimed),0),
  'earned',(select coalesce(sum(l.units),0) from shadrop_internal.reward_log l where l.player=pid and l.kind='friends')
 ) from shadrop_internal.referral_deposits where host=pid
$$;

do $migration$
declare src text:=replace(pg_get_functiondef('shadrop_internal.programs'::regproc),chr(13),'');
 a int:=strpos(src,'select coalesce(sum(least(15000,first_pay.');
 b int:=strpos(src,'if act=''rakeback''');
begin
 if a=0 or b<=a or strpos(src,'update shadrop_internal.invites set claimed=true')=0 then raise exception 'unexpected programs';end if;
 if exists(select from shadrop_internal.invites where claimed) then raise exception 'legacy claims require reconciliation';end if;
 src:=left(src,a-1)||$read$
 if act='friends' then
  with collected as (
   insert into shadrop_internal.referral_claims(deposit,host,units)
   select deposit,host,units from shadrop_internal.referral_deposits where host=pid and not claimed
   on conflict(deposit) do nothing returning units
  ) select coalesce(sum(units),0) into friends from collected;
 else
  select coalesce(sum(units),0) into friends from shadrop_internal.referral_deposits where host=pid and not claimed;
 end if;
 $read$||substr(src,b);
 src:=replace(src,'ids bigint[];','');
 src:=replace(src,'update shadrop_internal.invites set claimed=true where guest=any(ids) and host=pid;','');
 if strpos(src,'set claimed=true')>0 then raise exception 'legacy claim';end if;
 execute src;
end $migration$;
