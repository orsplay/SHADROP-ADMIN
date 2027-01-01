-- Allow balance rewards for bundles. Stake is either inventory or balance.
do $migration$
declare
  src text := pg_get_functiondef('public.shadrop_upgrade(bigint,jsonb)'::regprocedure);
  guard constant text := $g$if code_id is null then raise exception 'target';end if;$g$;
  legacy_debit constant text := $d$debit:=coalesce((cmd->>'extra')::bigint,0);$d$;
  branch constant text := $b$if cardinality(ids)=1 then spent:=spent->0; else spent:=jsonb_build_object('ids',ids,'items',spent,$b$;
begin
  if position(guard in src)=0 and position(branch in regexp_replace(src,'[[:space:]]+',' ','g'))>0 then
    return;
  end if;
  if array_length(string_to_array(src,guard),1)<>2 then
    raise exception 'Unexpected upgrade target guard';
  end if;
  src := replace(src,guard,'');
  if position(branch in regexp_replace(src,'[[:space:]]+',' ','g'))=0 then
    raise exception 'Unexpected upgrade bundle branch';
  end if;
  -- Older installations allowed an extra balance debit alongside inventory.
  execute replace(src,legacy_debit,'debit:=0;');
end
$migration$;
