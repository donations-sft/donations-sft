-- Bulk-import of historical (pre-app, paper-book) donation data, super-admin
-- only. Imported receipts keep their original paper receipt_no (never
-- auto-assigned/renumbered) and are permanently locked (is_historical) --
-- no edit, no un-printing -- since the physical receipt was already handed
-- to the donor years ago. They DO count in every report/total alongside
-- live receipts, since the whole point is one combined history.

alter table receipts add column if not exists is_historical boolean not null default false;

-- Super-admin-only: insert one historical receipt with an explicit receipt_no.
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

  return v_row;
end;
$$;

grant execute on function admin_import_receipt to authenticated;

-- update_receipt: add the is_historical lock (checked before the existing
-- cancelled/printed checks -- same exact param list as 0022's version, only
-- the body changes).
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
  v_historical boolean;
  v_row receipts;
begin
  select role into v_role from profiles where id = auth.uid();
  if v_role is null or v_role not in ('clerk', 'admin') then
    raise exception 'not authorized';
  end if;

  select created_by, printed, cancelled, is_historical
    into v_created_by, v_printed, v_cancelled, v_historical
    from receipts where id = p_receipt_id;
  if v_created_by is null then
    raise exception 'receipt not found';
  end if;

  if v_historical then
    raise exception 'This is an imported historical receipt and cannot be edited.';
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
