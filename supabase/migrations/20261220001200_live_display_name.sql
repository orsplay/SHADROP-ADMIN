begin;
create or replace function shadrop_internal.live_win(tid bigint,stamp timestamptz,code text,amount bigint)
returns void language sql security definer set search_path='' as $$
 insert into public.shadrop_live_wins(won_at,player_name,avatar,image,amount_thirds)
 select stamp,left(coalesce(nullif(trim(p.first_name),''),'Игрок'),32),
 case when p.photo_url ~ '^https://(t\.me|cdn[0-9]*\.(telegram\.org|telesco\.pe))/' then p.photo_url end,
 c.image,case when code is null then amount end
 from public.shadrop_players p left join shadrop_internal.upgrade_catalog c on c.code=live_win.code
 where p.telegram_id=tid
$$;
revoke all on function shadrop_internal.live_win(bigint,timestamptz,text,bigint) from public,anon,authenticated;

update public.shadrop_live_wins w
set player_name=coalesce((
 select left(coalesce(nullif(trim(p.first_name),''),'Игрок'),32)
 from shadrop_internal.rounds r join public.shadrop_players p on p.telegram_id=r.player
 where r.created_at=w.won_at and r.won and r.announced
 order by r.player limit 1
),'Игрок');
commit;
