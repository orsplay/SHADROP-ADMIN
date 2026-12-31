do $migration$
declare
 src text:=pg_get_functiondef('shadrop_internal.free_case(bigint,jsonb)'::regprocedure);
 old_row text:='values(pid,gid,c.name,c.collection,c.image,c.price)';
begin
 if strpos(src,old_row)=0 then raise exception 'Unexpected free_case inventory insert'; end if;
 execute replace(src,old_row,$row$values(pid,gid,
    case when k='friendsbox' and c.collection='Vice Cream' then 'Любая модель' else c.name end,
    c.collection,c.image,c.price)$row$);
end
$migration$;
