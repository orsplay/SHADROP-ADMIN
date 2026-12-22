insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('player-avatars','player-avatars',true,1048576,array['image/jpeg'])
on conflict do nothing;
