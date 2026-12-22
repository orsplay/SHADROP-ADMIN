begin;
lock table shadrop_internal.case_prizes in share row exclusive mode;
create temporary table before_cases on commit drop as
 select slug,cost,worth,sum(weight) as total from shadrop_internal.case_prizes group by slug,cost,worth;
insert into shadrop_internal.case_prizes(slug,cost,slot,code,worth,weight) values
('anime',99,2,'nft_5886387158889005864_5244863909818571734',585,1000),
('anime',99,6,'nft_5773725897517433693_5377372928029524251',585,1000),
('anime',99,7,'nft_5821384757304362229_5240000477831128777',585,1000),
('anime',99,3,'nft_5856973938650776169_5294521741874325183',1306,150),
('anime',99,8,'nft_5775966332847654507_5418130376667212682',1306,150),
('comics',199,2,'nft_5999298447486747746_5323630221298014770',585,6000),
('comics',199,7,'nft_5773725897517433693_5391162440224372449',585,6000),
('comics',199,6,'nft_6042113507581755979_5452007768733022758',585,6000),
('comics',199,5,'nft_5859442703032386168_5375384190667747835',41250,3),
('comics',199,8,'nft_5832279504491381684_5355312060441864685',41250,2),
('girls',299,2,'nft_5895544372761461960_5411139587248517537',585,10000),
('girls',299,7,'nft_5999298447486747746_5195115217729656580',585,10000),
('girls',299,6,'nft_6028426950047957932_5235812811703085889',585,10000),
('girls',299,5,'nft_5868659926187901653_5292214348003959542',41250,5),
('girls',299,8,'nft_5933671725160989227_5375543873256842570',41250,5),
('ice',499,2,'nft_6023679164349940429_5379806469384335415',585,11500),
('ice',499,6,'nft_6001538689543439169_5221980981195463531',585,11500),
('ice',499,7,'nft_6003456431095808759_5361909701439160830',585,11500),
('ice',499,8,'nft_5998981470310368313_5291767121649367588',585,11500)
on conflict(slug,slot) do update set weight=excluded.weight where case_prizes.code=excluded.code;
do $$
begin
 if exists(select * from before_cases except select slug,cost,worth,sum(weight) from shadrop_internal.case_prizes group by slug,cost,worth)
 or (select count(*) from shadrop_internal.case_prizes p join shadrop_internal.upgrade_catalog c on p.code=c.code and p.worth=c.price)<>36
 then raise exception 'Case configuration mismatch';end if;
end $$;
commit;
