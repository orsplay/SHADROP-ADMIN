begin;
set local lock_timeout='3s';

-- Media is stored once per post. Outbox rows contain only a reference.
create table shadrop_internal.broadcasts(
 id uuid primary key default gen_random_uuid(),
 author uuid not null,
 created timestamptz not null default now(),
 sender bigint,
 post jsonb,
 recipients bigint[],
 sent timestamptz
);
alter table shadrop_internal.broadcasts enable row level security;
revoke all on shadrop_internal.broadcasts from public,anon,authenticated,service_role;

create function public.shadrop_bot_draft(code uuid,chat bigint,content jsonb default null)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if chat is null or chat<=0 then return false; end if;
 if content is null then
  update shadrop_internal.broadcasts set sender=chat
   where id=code and post is null and sender is null and created>now()-interval '10 minutes';
 else
  update shadrop_internal.broadcasts set post=content
   where id=code and post is null and sender=chat and created>now()-interval '10 minutes';
 end if;
 return found;
end $$;

create function public.shadrop_broadcast_media(code uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select post from shadrop_internal.broadcasts where id=code and sent is not null
$$;
revoke all on function public.shadrop_bot_draft(uuid,bigint,jsonb),public.shadrop_broadcast_media(uuid)
 from public,anon,authenticated;
grant execute on function public.shadrop_bot_draft(uuid,bigint,jsonb),public.shadrop_broadcast_media(uuid)
 to service_role;

create function public.shadrop_owner_broadcast(op text,args jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 owner_id uuid:=auth.uid();
 item shadrop_internal.broadcasts;
 content jsonb;
 caption text;
 image text;
 label text;
 color text;
 target text;
 audience bigint[];
 response jsonb;
begin
 if not exists(select from public.shadrop_staff s where s.user_id=owner_id and s.active
    and s.role='owner' and shadrop_internal.session_ok(s.valid_after)) then
  raise exception 'denied';
 end if;
 if op='history' then
  with latest as (
   select id,sent,post->>'kind' kind,left(post->>'text',80) title,cardinality(recipients) total
   from shadrop_internal.broadcasts where sent is not null order by sent desc limit 20
  ), counts as (
   select l.id,count(*) filter(where n.result='sent') delivered,
    count(*) filter(where n.result is not null and n.result not in ('sent','unknown')) failed,
    count(*) filter(where n.result='unknown') uncertain
   from latest l join shadrop_internal.notices n on n.body->>'broadcast'=l.id::text
   group by l.id
  )
  select coalesce(jsonb_agg(to_jsonb(l)||jsonb_build_object('delivered',coalesce(c.delivered,0),
    'failed',coalesce(c.failed,0),'uncertain',coalesce(c.uncertain,0)) order by l.sent desc),'[]')
    into response from latest l left join counts c using(id);
  return jsonb_build_object('items',response,'total',(select count(*) from public.shadrop_players
    where telegram_id>0 and blocked is false));
 elsif op='link' then
  delete from shadrop_internal.broadcasts where sent is null and created<now()-interval '1 hour';
  insert into shadrop_internal.broadcasts(author) values(owner_id) returning * into item;
  return jsonb_build_object('id',item.id);
 elsif op='import' then
  select * into item from shadrop_internal.broadcasts where id=(args->>'id')::uuid and author=owner_id
   and sent is null and created>now()-interval '10 minutes';
  if not found then raise exception 'expired'; end if;
  return item.post-'file';
 elsif op='prepare' then
  delete from shadrop_internal.broadcasts where sent is null and created<now()-interval '1 hour';
  if args->>'source' is not null then
   select post into content from shadrop_internal.broadcasts where id=(args->>'source')::uuid
    and author=owner_id and sender is not null and sent is null and created>now()-interval '1 hour';
   if content is null then raise exception 'invalid_source'; end if;
  else
   caption:=btrim(coalesce(args->>'text',''));
   image:=nullif(args->>'image','');
   if (caption='' and image is null) or length(caption)>(case when image is null then 4096 else 1024 end)
    or length(image)>1800000 or image not like '/9j/%' or image~'[^A-Za-z0-9+/=]' then
    raise exception 'invalid_message';
   end if;
   content:=jsonb_build_object('kind',case when image is null then 'text' else 'photo' end,
    'text',caption,'image',image);
  end if;
  label:=btrim(coalesce(args->>'button',''));
  color:=coalesce(args->>'style','');
  target:=coalesce(args->>'target','');
  if label<>'' then
   if length(label)>64 or color not in ('','primary','success','danger') or
    (target<>'' and target!~'^https://t[.]me/[a-zA-Z0-9_]+([/?][^[:space:]]*)?$') then
    raise exception 'invalid_button';
   end if;
   content:=content||jsonb_build_object('button',label,'style',color,'target',target);
  end if;
  select array_agg(telegram_id order by telegram_id) into audience from public.shadrop_players
    where telegram_id>0 and blocked is false;
  if audience is null then raise exception 'empty_audience'; end if;
  insert into shadrop_internal.broadcasts(author,post,recipients)
   values(owner_id,content,audience) returning * into item;
  return jsonb_build_object('id',item.id,'total',cardinality(audience));
 elsif op='send' then
  select * into item from shadrop_internal.broadcasts where id=(args->>'id')::uuid and author=owner_id
   and recipients is not null for update;
  if not found then raise exception 'invalid_draft'; end if;
  if item.sent is not null then return 'true'::jsonb; end if;
  if item.created<=now()-interval '5 minutes' then raise exception 'expired'; end if;
  -- Leave capacity for payment notices. The dispatcher rechecks player eligibility.
  insert into shadrop_internal.notices(event,player,body,due)
   select 'broadcast:'||item.id||':'||pid,pid,jsonb_build_object('kind','broadcast','broadcast',item.id),
     now()+((ord-1)/10)*interval '10 seconds'
   from unnest(item.recipients) with ordinality as people(pid,ord);
  update shadrop_internal.broadcasts set sent=now() where id=item.id;
  return 'true'::jsonb;
 end if;
 raise exception 'invalid_operation';
end $$;
revoke all on function public.shadrop_owner_broadcast(text,jsonb) from public,anon,authenticated;
grant execute on function public.shadrop_owner_broadcast(text,jsonb) to authenticated;
commit;
