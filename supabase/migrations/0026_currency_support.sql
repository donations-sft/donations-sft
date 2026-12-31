-- Multi-currency support: a receipt can now be tagged with a currency code
-- (INR/USD/GBP/EUR). No conversion is performed anywhere in the app -- the
-- amount is stored and shown exactly as entered in its own currency, and
-- Reports/CSV carry a separate Currency column so a real INR conversion can
-- be added later if the Trust wants one.
--
-- To support an additional currency later: widen the CHECK constraint below
-- AND add a matching entry to CURRENCIES in currency.js (symbol/word/locale).
alter table receipts add column currency text not null default 'INR'
  check (currency in ('INR', 'USD', 'GBP', 'EUR'));

-- ── create_receipt: same as 0024 + trailing p_currency ─────────────────────
drop function if exists create_receipt(text,text,text,text,text,numeric,text,text,date,text,uuid,uuid,uuid,text,text,text);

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
  p_donor_organisation text default null,
  p_currency text default 'INR'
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
    amount, currency, payment_mode, cheque_dd_no, cheque_date, cheque_bank,
    main_head_id, sub_head_id, further_head_id, item_description, created_by
  ) values (
    v_receipt_no, p_donor_name, p_donor_address, p_donor_city, p_donor_phone, p_donor_pan, p_donor_email, p_donor_organisation,
    p_amount, coalesce(p_currency, 'INR'), p_payment_mode, p_cheque_dd_no, p_cheque_date, p_cheque_bank,
    p_main_head_id, p_sub_head_id, p_further_head_id, p_item_description, auth.uid()
  ) returning * into v_row;

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, new_values)
  values (v_row.id, v_row.receipt_no, 'create', auth.uid(), to_jsonb(v_row));

  return v_row;
end;
$$;

grant execute on function create_receipt to authenticated;

-- ── update_receipt: same as 0024 + trailing p_currency ──────────────────────
drop function if exists update_receipt(uuid,text,text,text,text,text,text,numeric,text,text,date,text,uuid,uuid,uuid,text,date,text);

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
  p_donor_organisation text default null,
  p_currency text default 'INR'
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
    currency = coalesce(p_currency, 'INR'),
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

-- ── admin_import_receipt: same as 0024 + trailing p_currency (defaults to
-- INR, so the existing bulk-import tool keeps working unchanged) ───────────
drop function if exists admin_import_receipt(int,date,text,text,text,text,text,text,text,numeric,text,text,date,text,uuid,uuid,uuid,text);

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
  p_item_description text,
  p_currency text default 'INR'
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
    amount, currency, payment_mode, cheque_dd_no, cheque_date, cheque_bank,
    main_head_id, sub_head_id, further_head_id, item_description,
    created_by, printed, is_historical
  ) values (
    p_receipt_no, p_receipt_date, p_donor_name, p_donor_address, p_donor_city, p_donor_phone, p_donor_pan, p_donor_email, p_donor_organisation,
    p_amount, coalesce(p_currency, 'INR'), p_payment_mode, p_cheque_dd_no, p_cheque_date, p_cheque_bank,
    p_main_head_id, p_sub_head_id, p_further_head_id, p_item_description,
    auth.uid(), true, true
  ) returning * into v_row;

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, new_values)
  values (v_row.id, v_row.receipt_no, 'import', auth.uid(), to_jsonb(v_row));

  return v_row;
end;
$$;

grant execute on function admin_import_receipt to authenticated;

-- ── Dashboard / Live Totals: restrict amount sums to INR so a non-rupee
-- receipt never silently inflates figures explicitly labelled "(₹)" ────────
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
      coalesce(sum(amount) filter (where receipt_date = current_date and currency = 'INR'), 0),
      coalesce(sum(amount) filter (where currency = 'INR'), 0)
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
      coalesce(sum(r.amount) filter (where r.receipt_date = current_date and r.currency = 'INR'), 0),
      coalesce(sum(r.amount) filter (where r.currency = 'INR'), 0)
    from heads h
    left join receipts r on r.main_head_id = h.id and not r.cancelled
    where h.parent_id is null and h.name <> 'Inkind Donation'
    group by h.name, h.sort_order
    order by h.sort_order;
end;
$$;

grant execute on function get_live_totals to authenticated;
