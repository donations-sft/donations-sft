-- Lookup for the new Admin "Missing & Cancelled Receipts" page: voided
-- receipt-book numbers with who marked them voided, joined server-side
-- (same pattern as get_receipt_audit_log) since regular clerk/viewer roles
-- can't select arbitrary rows from `profiles` directly.
create or replace function admin_list_voided_receipts()
returns table (
  receipt_no int,
  reason text,
  voided_at timestamptz,
  voided_by_name text,
  voided_by_email text
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role in ('clerk', 'admin', 'viewer')) then
    raise exception 'not authorized';
  end if;

  return query
    select v.receipt_no, v.reason, v.voided_at, p.full_name, p.email
    from voided_receipt_numbers v
    left join profiles p on p.id = v.voided_by
    order by v.receipt_no;
end;
$$;

grant execute on function admin_list_voided_receipts to authenticated;
