do $migration$
declare
 src text:=pg_get_functiondef('shadrop_internal.free_case(bigint,jsonb)'::regprocedure);
 old_row text:=$old$case when k='friendsbox' and c.collection='Vice Cream' then 'Любая модель' else c.name end,
    c.collection,c.image,c.price$old$;
begin
 if strpos(src,old_row)=0 then raise exception 'Unexpected free_case inventory insert'; end if;
 execute replace(src,old_row,$new$case when k='friendsbox' then 'Любая модель' else c.name end,
    c.collection,case when k='friendsbox' then split_part(c.image,'/models/',1)||'/base.webp' else c.image end,c.price$new$);
end
$migration$;
