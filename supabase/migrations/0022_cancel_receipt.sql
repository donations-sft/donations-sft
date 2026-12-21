-- Super-admin-only "Cancel Receipt" (soft delete): the receipt row and its
-- receipt_no are never removed/reused -- it's flagged cancelled and always
-- shows a CANCELLED tag wherever listed, and its amount drops out of every
-- totals/report figure. Reversible via admin_uncancel_receipt. Once
-- cancelled, update_receipt refuses edits for every role (clerk/admin) --
-- a super admin must un-cancel it first before it can be edited again.

alter table receipts add column if not exists cancelled boolean not null default false;
alter table receipts add column if not exists cancelled_at timestamptz;
alter table receipts add column if not exists cancelled_by uuid references profiles(id);

create or replace function admin_cancel_receipt(p_receipt_id uuid)
returns receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row receipts;
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can cancel a receipt';
  end if;

  update receipts
    set cancelled = true, cancelled_at = now(), cancelled_by = auth.uid()
    where id = p_receipt_id and cancelled = false
    returning * into v_row;

  if v_row is null then
    raise exception 'Receipt not found or already cancelled';
  end if;

  return v_row;
end;
$$;

grant execute on function admin_cancel_receipt to authenticated;

create or replace function admin_uncancel_receipt(p_receipt_id uuid)
returns receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row receipts;
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can un-cancel a receipt';
  end if;

  update receipts
    set cancelled = false, cancelled_at = null, cancelled_by = null
    where id = p_receipt_id and cancelled = true
    returning * into v_row;

  if v_row is null then
    raise exception 'Receipt not found or not cancelled';
  end if;

  return v_row;
end;
$$;

grant execute on function admin_uncancel_receipt to authenticated;

create or replace function update_receipt(
  p_receipt_id uuid,
  p_donor_name text,
  p_donor_address text,
  p_donor_city text,
  p_donor_phone text,
  p_donor_pan text,
  p_donor_email text,
  p_amount numeric,
  p_payment_mode text,
  p_cheque_dd_no text,
  p_cheque_date date,
  p_cheque_bank text,
  p_main_head_id uuid,
  p_sub_head_id uuid,
  p_further_head_id uuid,
  p_item_description text,
  p_receipt_date date,
  p_donor_organisation text default null
)
returns receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_created_by uuid;
  v_printed boolean;
  v_cancelled boolean;
  v_row receipts;
begin
  select role into v_role from profiles where id = auth.uid();
  if v_role is null or v_role not in ('clerk', 'admin') then
    raise exception 'not authorized';
  end if;

  select created_by, printed, cancelled into v_created_by, v_printed, v_cancelled from receipts where id = p_receipt_id;
  if v_created_by is null then
    raise exception 'receipt not found';
  end if;

  if v_cancelled then
    raise exception 'This receipt is cancelled. Ask a super admin to un-cancel it before editing.';
  end if;

  if v_role = 'clerk' and (v_printed or v_created_by <> auth.uid()) then
    raise exception 'This receipt is locked (already printed/shared). Only an admin can edit it now.';
  end if;

  update receipts set
    donor_name = p_donor_name,
    donor_address = p_donor_address,
    donor_city = p_donor_city,
    donor_phone = p_donor_phone,
    donor_pan = p_donor_pan,
    donor_email = p_donor_email,
    donor_organisation = p_donor_organisation,
    amount = p_amount,
    payment_mode = p_payment_mode,
    cheque_dd_no = p_cheque_dd_no,
    cheque_date = p_cheque_date,
    cheque_bank = p_cheque_bank,
    main_head_id = p_main_head_id,
    sub_head_id = p_sub_head_id,
    further_head_id = p_further_head_id,
    item_description = p_item_description,
    receipt_date = p_receipt_date
  where id = p_receipt_id
  returning * into v_row;

  return v_row;
end;
$$;

grant execute on function update_receipt to authenticated;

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
    from receipts
    where not cancelled;
end;
$$;

create or replace function get_live_totals()
returns table (head_name text, today_total numeric, cumulative_total numeric)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'admin') then
    raise exception 'not authorized';
  end if;

  return query
    select h.name,
      coalesce(sum(r.amount) filter (where r.receipt_date = current_date), 0),
      coalesce(sum(r.amount), 0)
    from heads h
    left join receipts r on r.main_head_id = h.id and not r.cancelled
    where h.parent_id is null and h.name <> 'Inkind Donation'
    group by h.name, h.sort_order
    order by h.sort_order;
end;
$$;

grant execute on function get_live_totals to authenticated;
