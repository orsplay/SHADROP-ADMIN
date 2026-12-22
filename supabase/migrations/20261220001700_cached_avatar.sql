alter table public.shadrop_players add column if not exists cached_avatar_url text;
update public.shadrop_players set cached_avatar_url=photo_url
where cached_avatar_url is null and photo_url like 'https://reofdidwevzyzxnemwuh.supabase.co/storage/v1/object/public/player-avatars/%';
