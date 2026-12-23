-- Full edit-history audit log: every create/update/cancel/uncancel/import
-- on a receipt is recorded with who did it, when, and the full before/after
-- row as JSON -- not just "who created it" (which is all the app tracked
-- before). Needed because update_receipt previously overwrote a row with
-- zero trace of who changed it or what it said before.

create table receipt_audit_log (
  id uuid primary key default gen_random_uuid(),
  receipt_id uuid not null references receipts(id) on delete cascade,
  receipt_no int not null,
  action text not null check (action in ('create', 'update', 'cancel', 'uncancel', 'import')),
  actor uuid references profiles(id),
  acted_at timestamptz not null default now(),
  old_values jsonb,
  new_values jsonb
);

create index receipt_audit_log_receipt_id_idx on receipt_audit_log (receipt_id);
create index receipt_audit_log_receipt_no_idx on receipt_audit_log (receipt_no);

alter table receipt_audit_log enable row level security;

-- Admin-only (not clerk/viewer) -- this reveals who-did-what, which is a
-- level more sensitive than the receipts themselves.
create policy receipt_audit_log_select on receipt_audit_log for select
  using (exists (select 1 from profiles where id = auth.uid() and role = 'admin'));

revoke insert, update, delete on receipt_audit_log from authenticated, anon;
grant select on receipt_audit_log to authenticated;

-- ── create_receipt: same signature as 0019, now logs the new row ──────────
create or replace function create_receipt(
  p_donor_name text,
  p_donor_address text,
  p_donor_city text,
  p_donor_phone text,
  p_donor_pan text,
  p_amount numeric,
  p_payment_mode text,
  p_cheque_dd_no text,
  p_cheque_date date,
  p_cheque_bank text,
  p_main_head_id uuid,
  p_sub_head_id uuid,
  p_further_head_id uuid,
  p_item_description text default null,
  p_donor_email text default null,
  p_donor_organisation text default null
)
returns receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_receipt_no int;
  v_row receipts;
begin
  if not exists (select 1 from profiles where id = auth.uid() and role in ('clerk', 'admin')) then
    raise exception 'not authorized';
  end if;

  update app_settings
    set value = (value::int + 1)::text, updated_at = now()
    where key = 'next_receipt_no'
    returning (value::int - 1) into v_receipt_no;

  insert into receipts (
    receipt_no, donor_name, donor_address, donor_city, donor_phone, donor_pan, donor_email, donor_organisation,
    amount, payment_mode, cheque_dd_no, cheque_date, cheque_bank,
    main_head_id, sub_head_id, further_head_id, item_description, created_by
  ) values (
    v_receipt_no, p_donor_name, p_donor_address, p_donor_city, p_donor_phone, p_donor_pan, p_donor_email, p_donor_organisation,
    p_amount, p_payment_mode, p_cheque_dd_no, p_cheque_date, p_cheque_bank,
    p_main_head_id, p_sub_head_id, p_further_head_id, p_item_description, auth.uid()
  ) returning * into v_row;

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, new_values)
  values (v_row.id, v_row.receipt_no, 'create', auth.uid(), to_jsonb(v_row));

  return v_row;
end;
$$;

grant execute on function create_receipt to authenticated;

-- ── update_receipt: same signature as 0023, now logs old vs new row ───────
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
  v_old_row receipts;
  v_row receipts;
begin
  select role into v_role from profiles where id = auth.uid();
  if v_role is null or v_role not in ('clerk', 'admin') then
    raise exception 'not authorized';
  end if;

  select * into v_old_row from receipts where id = p_receipt_id;
  if v_old_row.id is null then
    raise exception 'receipt not found';
  end if;

  if v_old_row.is_historical then
    raise exception 'This is an imported historical receipt and cannot be edited.';
  end if;

  if v_old_row.cancelled then
    raise exception 'This receipt is cancelled. Ask a super admin to un-cancel it before editing.';
  end if;

  if v_role = 'clerk' and (v_old_row.printed or v_old_row.created_by <> auth.uid()) then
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

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, old_values, new_values)
  values (v_row.id, v_row.receipt_no, 'update', auth.uid(), to_jsonb(v_old_row), to_jsonb(v_row));

  return v_row;
end;
$$;

grant execute on function update_receipt to authenticated;

-- ── admin_cancel_receipt / admin_uncancel_receipt: same signatures as 0022,
-- now log the action too ──────────────────────────────────────────────────
create or replace function admin_cancel_receipt(p_receipt_id uuid)
returns receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old_row receipts;
  v_row receipts;
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can cancel a receipt';
  end if;

  select * into v_old_row from receipts where id = p_receipt_id;
  if v_old_row.id is null or v_old_row.cancelled then
    raise exception 'Receipt not found or already cancelled';
  end if;

  update receipts
    set cancelled = true, cancelled_at = now(), cancelled_by = auth.uid()
    where id = p_receipt_id
    returning * into v_row;

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, old_values, new_values)
  values (v_row.id, v_row.receipt_no, 'cancel', auth.uid(), to_jsonb(v_old_row), to_jsonb(v_row));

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
  v_old_row receipts;
  v_row receipts;
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can un-cancel a receipt';
  end if;

  select * into v_old_row from receipts where id = p_receipt_id;
  if v_old_row.id is null or not v_old_row.cancelled then
    raise exception 'Receipt not found or not cancelled';
  end if;

  update receipts
    set cancelled = false, cancelled_at = null, cancelled_by = null
    where id = p_receipt_id
    returning * into v_row;

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, old_values, new_values)
  values (v_row.id, v_row.receipt_no, 'uncancel', auth.uid(), to_jsonb(v_old_row), to_jsonb(v_row));

  return v_row;
end;
$$;

grant execute on function admin_uncancel_receipt to authenticated;

-- ── admin_import_receipt: same signature as 0023, now logs the import ─────
create or replace function admin_import_receipt(
  p_receipt_no int,
  p_receipt_date date,
  p_donor_name text,
  p_donor_address text,
  p_donor_city text,
  p_donor_phone text,
  p_donor_pan text,
  p_donor_email text,
  p_donor_organisation text,
  p_amount numeric,
  p_payment_mode text,
  p_cheque_dd_no text,
  p_cheque_date date,
  p_cheque_bank text,
  p_main_head_id uuid,
  p_sub_head_id uuid,
  p_further_head_id uuid,
  p_item_description text
)
returns receipts
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row receipts;
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can import historical receipts';
  end if;

  if exists (select 1 from receipts where receipt_no = p_receipt_no) then
    raise exception 'Receipt No. % already exists', p_receipt_no;
  end if;

  insert into receipts (
    receipt_no, receipt_date, donor_name, donor_address, donor_city, donor_phone, donor_pan, donor_email, donor_organisation,
    amount, payment_mode, cheque_dd_no, cheque_date, cheque_bank,
    main_head_id, sub_head_id, further_head_id, item_description,
    created_by, printed, is_historical
  ) values (
    p_receipt_no, p_receipt_date, p_donor_name, p_donor_address, p_donor_city, p_donor_phone, p_donor_pan, p_donor_email, p_donor_organisation,
    p_amount, p_payment_mode, p_cheque_dd_no, p_cheque_date, p_cheque_bank,
    p_main_head_id, p_sub_head_id, p_further_head_id, p_item_description,
    auth.uid(), true, true
  ) returning * into v_row;

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, new_values)
  values (v_row.id, v_row.receipt_no, 'import', auth.uid(), to_jsonb(v_row));

  return v_row;
end;
$$;

grant execute on function admin_import_receipt to authenticated;

-- ── Lookup: audit trail for one receipt, with the actor's name/email ──────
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
  if not exists (select 1 from profiles where id = auth.uid() and role = 'admin') then
    raise exception 'not authorized';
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
