-- The gap-finder returned one row per missing number (3,407 of them in
-- practice, since large stretches of the receipt-number range were never
-- digitized at all, not just a handful of individually spoiled pages).
-- Collapsing consecutive runs into ranges (e.g. "3100-3467") makes the list
-- actually readable -- change the return shape from one row per number to
-- one row per consecutive run.
drop function if exists admin_find_missing_receipts();

create or replace function admin_find_missing_receipts()
returns table (range_start int, range_end int, range_count int)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_max int;
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can view the missing receipts list';
  end if;

  select (value::int - 1) into v_max from app_settings where key = 'next_receipt_no';

  return query
    with missing as (
      select gs.n
      from generate_series(1, coalesce(v_max, 0)) as gs(n)
      where not exists (select 1 from receipts r where r.receipt_no = gs.n)
        and not exists (select 1 from voided_receipt_numbers v where v.receipt_no = gs.n)
    ),
    grouped as (
      select n, n - row_number() over (order by n) as grp
      from missing
    )
    select min(n)::int, max(n)::int, count(*)::int
    from grouped
    group by grp
    order by min(n);
end;
$$;

grant execute on function admin_find_missing_receipts to authenticated;
