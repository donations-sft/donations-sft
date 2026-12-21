-- Adds a read-only "viewer" role: can see receipts/heads/dashboard stats
-- (Dashboard, Receipt Register, Reports) but cannot create or edit receipts
-- -- create_receipt/update_receipt/mark_printed already gate on role in
-- ('clerk','admin') so a viewer is blocked there with no change needed.

drop policy if exists receipts_select on receipts;
create policy receipts_select on receipts for select
  using (exists (select 1 from profiles where id = auth.uid() and role in ('clerk', 'admin', 'viewer')));

drop policy if exists heads_select on heads;
create policy heads_select on heads for select
  using (exists (select 1 from profiles where id = auth.uid() and role in ('clerk', 'admin', 'viewer')));

create or replace function admin_set_user_role(p_user_id uuid, p_role text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'admin') then
    raise exception 'not authorized';
  end if;
  if p_role not in ('clerk', 'admin', 'viewer') then
    raise exception 'invalid role';
  end if;
  if p_role = 'admin' and not is_super_admin() then
    raise exception 'Only the super admin can approve someone as admin';
  end if;
  update profiles set role = p_role where id = p_user_id;
end;
$$;

create or replace function get_dashboard_stats()
returns table (
  receipts_today bigint,
  receipts_cumulative bigint,
  donations_today numeric,
  donations_cumulative numeric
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
    select
      count(*) filter (where receipt_date = current_date),
      count(*),
      coalesce(sum(amount) filter (where receipt_date = current_date), 0),
      coalesce(sum(amount), 0)
    from receipts;
end;
$$;
