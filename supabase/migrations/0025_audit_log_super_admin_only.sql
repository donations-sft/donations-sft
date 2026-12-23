-- Restrict the Audit Log to Super Admin only (0024 had it open to any
-- Admin by default -- tightening per explicit decision: Cancel/Un-cancel
-- was already Super-Admin-only, Audit Log should match that, while normal
-- receipt editing stays open to Admin/Clerk as before -- unchanged).

drop policy if exists receipt_audit_log_select on receipt_audit_log;
create policy receipt_audit_log_select on receipt_audit_log for select
  using (is_super_admin());

create or replace function get_receipt_audit_log(p_receipt_no int)
returns table (
  action text,
  actor_name text,
  actor_email text,
  acted_at timestamptz,
  old_values jsonb,
  new_values jsonb
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can view the audit log';
  end if;

  return query
    select l.action, p.full_name, p.email, l.acted_at, l.old_values, l.new_values
    from receipt_audit_log l
    left join profiles p on p.id = l.actor
    where l.receipt_no = p_receipt_no
    order by l.acted_at asc;
end;
$$;

grant execute on function get_receipt_audit_log to authenticated;
