begin;

-- Read existing, committed administrative events. No chat bodies or login data.
create function public.shadrop_owner_journal(
 start_day date default null,end_day date default null,employee uuid default null,
 action_kind text default null,player_search text default '',skip_rows int default 0,page_size int default 10
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 today date:=(now() at time zone 'UTC')::date;
 first_day date:=coalesce(start_day,date '2000-01-01');
 last_day date:=coalesce(end_day,today);
 term text:=lower(ltrim(btrim(coalesce(player_search,'')),'@'));
 result jsonb;
begin
 if not exists(select from public.shadrop_staff s where s.user_id=auth.uid() and s.active
   and s.role='owner' and shadrop_internal.session_ok(s.valid_after))
 then raise exception 'denied'; end if;
 if first_day<date '2000-01-01' or last_day>today or first_day>last_day or
    skip_rows is null or skip_rows<0 or page_size is null or page_size not in (5,10,20) or length(term)>80
 then raise exception 'invalid_filters'; end if;

 with matched as (
  select a.request_id,a.created_at
  from public.shadrop_actions a
  where a.created_at>=first_day::timestamp at time zone 'UTC'
    and a.created_at<(last_day+1)::timestamp at time zone 'UTC'
    and (employee is null or a.actor=employee)
    and (action_kind is null or a.kind=action_kind)
    and (term='' or a.telegram_id::text=term or exists(
      select from public.shadrop_players p where p.telegram_id=a.telegram_id
      and (strpos(lower(p.username),term)>0 or strpos(lower(p.first_name),term)>0)))
 ), page as (
  select * from matched order by created_at desc,request_id desc limit page_size offset skip_rows
 )
 select jsonb_build_object('total',(select count(*) from matched),
  'items',coalesce(jsonb_agg(jsonb_build_object(
   'actor',a.actor,'kind',a.kind,'at',a.created_at,'player',a.telegram_id::text,
   'username',p.username,'name',p.first_name,
   'detail',case when a.kind in ('credit','debit','block','gift','maintenance') then a.detail
     when a.kind in ('reply','status') then substring(a.detail from '^#[0-9]+[ ]*[a-z]*$') end
  ) order by a.created_at desc,a.request_id desc),'[]'::jsonb)) into result
 from page join public.shadrop_actions a using(request_id)
 left join public.shadrop_players p on p.telegram_id=a.telegram_id;
 return result;
end $$;
revoke all on function public.shadrop_owner_journal(date,date,uuid,text,text,int,int) from public,anon,authenticated;
grant execute on function public.shadrop_owner_journal(date,date,uuid,text,text,int,int) to authenticated;
commit;
