begin;
set local lock_timeout='3s';
grant execute on function shadrop_internal.free_case(bigint,jsonb) to service_role;

-- Preserve the collection of any existing offers when replacing duplicate models.
lock table shadrop_internal.friend_offers in share row exclusive mode;
update shadrop_internal.friend_offers o set code=b.code
from shadrop_internal.free_rewards a join shadrop_internal.free_rewards b
 on b.slug=a.slug and b.slot=a.slot-1
where a.slug='friendsbox' and a.slot in (1,4) and o.code=a.code;

update shadrop_internal.free_rewards set worth=414,code=case slot
 when 1 then 'nft_5900177027566142759_5195050617126550326'
 when 4 then 'nft_6005564615793050414_5273816108267240608' end
where slug='friendsbox' and slot in (1,4);

do $$
begin
 if (select count(distinct c.collection) from shadrop_internal.free_rewards r
     join shadrop_internal.upgrade_catalog c using(code)
     where r.slug='friendsbox' and r.worth=c.price and r.weight=200000)<>5
 then raise exception 'Unexpected reward catalog';end if;
end $$;
commit;
