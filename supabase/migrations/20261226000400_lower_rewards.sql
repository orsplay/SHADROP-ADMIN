-- Keep the existing cooldown, turnover thresholds and last claimed level.
do $$
declare
 player text:=pg_get_functiondef('public.shadrop_player_request(text,jsonb,jsonb)'::regprocedure);
 bonus text:=replace(pg_get_functiondef('shadrop_internal.bonus(bigint,jsonb)'::regprocedure),chr(13),'');
 old_daily text:='(0,25),(2,40),(6,60),(9,80),(19,100),(34,150),(49,200),(74,300),(99,500)';
 old_levels text:='case when k>=99 then 250 when k>=74 then 150 when k>=49 then 100
    when k>=34 then 75 when k>=19 then 50 when k>=9 then 40 when k>=6 then 30 when k>=2 then 20 else 13 end';
begin
 if position(old_daily in player)=0 or position(old_levels in bonus)=0 then
  raise exception 'Unexpected reward schedule';
 end if;
 execute replace(player,old_daily,'(0,1),(2,2),(6,3),(9,4),(19,5),(34,6),(49,7),(74,8),(99,10)');
 execute replace(bonus,old_levels,'case when k>=99 then 5 when k>=49 then 4 when k>=19 then 3 when k>=6 then 2 else 1 end');
end $$;
