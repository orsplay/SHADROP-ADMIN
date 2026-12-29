-- Outbox: only committed events, no calls to Telegram from money transactions.
create table shadrop_internal.notices(
 id bigint generated always as identity primary key,
 event text unique not null, player bigint not null, body jsonb not null,
 due timestamptz not null default now(), ticket uuid, tries int not null default 0,
 claimed timestamptz, result text, created timestamptz not null default now()
);
revoke all on shadrop_internal.notices from public,anon,authenticated;
create index notices_waiting on shadrop_internal.notices(due,id) where result is null and claimed is null;
create index notices_ticket on shadrop_internal.notices(ticket) where ticket is not null;

create function shadrop_internal.record_notice() returns trigger language plpgsql security definer set search_path='' as $$
declare info jsonb; k text;
begin
 if tg_table_name='shadrop_transactions' then
  k:='tx:'||new.id;
  info:=jsonb_build_object('kind',new.type,'amount',new.amount);
  if new.type='gram_in' then
   info:=info||jsonb_build_object('nano',(select nano from shadrop_internal.gram_orders where uid=new.telegram_id and 'gram:'||id=new.operation_id));
  elsif new.type in ('gift_in','nft_in') then
   info:=info||jsonb_build_object('gift',(select concat_ws(' · ',nullif(collection,''),name) from public.shadrop_inventory where telegram_id=new.telegram_id and gift_id=new.operation_id));
  end if;
 else
  k:='wd:'||new.id||':'||new.status;
  info:=jsonb_build_object('kind',new.method,'wid',new.id,'status',new.status);
 end if;
 insert into shadrop_internal.notices(event,player,body) values(k,new.telegram_id,info) on conflict(event) do nothing;
 return null;
end $$;
create trigger notice_income after insert on public.shadrop_transactions for each row
 when (new.type in ('gram_in','stars_in','gift_in','nft_in','stars_refund')) execute function shadrop_internal.record_notice();
create trigger notice_request after insert on public.shadrop_withdrawals for each row
 when (new.method in ('GRAM','NFT')) execute function shadrop_internal.record_notice();
create trigger notice_outcome after update of status on public.shadrop_withdrawals for each row
 when (new.method in ('GRAM','NFT') and old.status is distinct from new.status and new.status in ('paid','rejected','cancelled'))
 execute function shadrop_internal.record_notice();

create function shadrop_internal.poll_notices() returns void language plpgsql security definer set search_path='' as $$
declare token uuid:=gen_random_uuid();
begin
 -- Do not resend after an ambiguous sendMessage timeout.
 update shadrop_internal.notices set result='unknown',ticket=null where result is null and claimed<now()-interval '2 minutes';
 with batch as (
  select id from shadrop_internal.notices q where result is null and claimed is null and due<=now()
   and not exists(select from shadrop_internal.notices e where e.player=q.player and e.id<q.id and e.result is null)
  order by due,id limit 20 for update skip locked
 )
 update shadrop_internal.notices n set ticket=token,due=now()+interval '60 seconds'
 from batch where batch.id=n.id;
 if found then
  perform net.http_post(url:='https://reofdidwevzyzxnemwuh.supabase.co/functions/v1/shadrop-bot/notices',
   body:=jsonb_build_object('ticket',token),timeout_milliseconds:=25000);
 end if;
end $$;
revoke all on function shadrop_internal.poll_notices from public,anon,authenticated;

create function public.shadrop_notices(token uuid,report jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare output jsonb;
begin
 if report is not null then
  update shadrop_internal.notices n set ticket=null,
   result=case when r.status='retry' and tries<5 then null else r.status end,
   claimed=case when r.status='retry' and tries<5 then null else claimed end,
   due=now()+make_interval(secs=>greatest(10,least(86400,r.delay)))
  from jsonb_to_recordset(report) as r(id bigint,status text,delay int)
  where n.ticket=token and n.id=r.id and n.claimed is not null;
  return '[]';
 end if;
 with jobs as (
  update shadrop_internal.notices set claimed=now(),tries=tries+1
  where ticket=token and claimed is null and result is null and due>now() returning *
 )
 select coalesce(jsonb_agg(j.body||jsonb_strip_nulls(jsonb_build_object(
   'id',j.id,'player',j.player,'nano',p.nano,'address',left(p.friendly,5)||'…'||right(p.friendly,4),
   'gift',nullif(concat_ws(' · ',nullif(g.item->>'collection',''),g.item->>'name'),''),
   'skip',u.blocked or u.telegram_id is null or (j.body->>'status'='pending' and w.status in ('paid','rejected','cancelled'))
     or (j.body->>'kind'='cashback' and (a.last_week=(j.body->>'week')::date or now() at time zone 'UTC'>=(j.body->>'week')::date+7))
 )) order by j.id),'[]') into output
 from jobs j left join public.shadrop_players u on u.telegram_id=j.player
 left join public.shadrop_withdrawals w on w.id=(j.body->>'wid')::bigint and w.telegram_id=j.player
 left join shadrop_internal.gram_payouts p on p.id=w.id
 left join shadrop_internal.nft_payouts g on g.id=w.id
 left join shadrop_internal.reward_account a on a.player=j.player;
 return output;
end $$;
revoke all on function public.shadrop_notices from public,anon,authenticated;
grant execute on function public.shadrop_notices to service_role;
create function shadrop_internal.weekly_notices() returns void language plpgsql security definer set search_path='' as $$
declare wk date:=date_trunc('week',now() at time zone 'UTC')::date;
begin
 delete from shadrop_internal.notices where created<now()-interval '30 days' and result is not null;
 insert into shadrop_internal.notices(event,player,body)
 select 'week:'||wk||':'||player,player,jsonb_build_object('kind','cashback','week',wk,'units',least(60000,sum(net_loss)*20))
 from shadrop_internal.play_days where day>=wk-7 and day<wk group by player having sum(net_loss)>0
 on conflict(event) do nothing;
end $$;
revoke all on function shadrop_internal.weekly_notices from public,anon,authenticated;
select cron.schedule('shadrop-weekly-notices','5 0 * * 1','select shadrop_internal.weekly_notices()');
select cron.schedule('shadrop-notices','10 seconds','select shadrop_internal.poll_notices()');
