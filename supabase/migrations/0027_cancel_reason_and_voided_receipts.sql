-- Two related additions requested after a physical audit of the paper
-- receipt book turned up 88 old receipt numbers that were cancelled in the
-- book before any donation was ever written against them:
--
-- 1. Cancelling a REAL receipt (one with donor/amount data, via Receipt
--    Register's Cancel Receipt button) now requires a mandatory reason,
--    stored on the row itself so it flows into receipt_audit_log's
--    to_jsonb(v_row) snapshot automatically -- "why", not just "who/when".
--
-- 2. A brand-new `voided_receipt_numbers` table for receipt-book numbers
--    that were spoiled/cancelled BEFORE any donation was recorded against
--    them -- these can't live in `receipts` because donor_name/amount/
--    payment_mode/main_head_id are NOT NULL there by design (every row in
--    `receipts` represents an actual donation, even a later-cancelled one).
--    A voided number has no donor data because none was ever written.

alter table receipts add column cancelled_reason text;
alter table receipts add constraint receipts_cancelled_reason_required
  check (not cancelled or (cancelled_reason is not null and length(trim(cancelled_reason)) > 0));

create table voided_receipt_numbers (
  receipt_no int primary key,
  reason text not null check (length(trim(reason)) > 0),
  voided_by uuid references profiles(id),
  voided_at timestamptz not null default now()
);

alter table voided_receipt_numbers enable row level security;

create policy voided_receipt_numbers_select on voided_receipt_numbers for select
  using (exists (select 1 from profiles where id = auth.uid() and role in ('clerk', 'admin', 'viewer')));

revoke insert, update, delete on voided_receipt_numbers from authenticated, anon;
grant select on voided_receipt_numbers to authenticated;

-- ── admin_cancel_receipt: same as 0024 + mandatory p_reason ─────────────────
drop function if exists admin_cancel_receipt(uuid);

create or replace function admin_cancel_receipt(p_receipt_id uuid, p_reason text)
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

  if p_reason is null or length(trim(p_reason)) = 0 then
    raise exception 'A reason is required to cancel a receipt';
  end if;

  select * into v_old_row from receipts where id = p_receipt_id;
  if v_old_row.id is null or v_old_row.cancelled then
    raise exception 'Receipt not found or already cancelled';
  end if;

  update receipts
    set cancelled = true, cancelled_at = now(), cancelled_by = auth.uid(), cancelled_reason = trim(p_reason)
    where id = p_receipt_id
    returning * into v_row;

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, old_values, new_values)
  values (v_row.id, v_row.receipt_no, 'cancel', auth.uid(), to_jsonb(v_old_row), to_jsonb(v_row));

  return v_row;
end;
$$;

grant execute on function admin_cancel_receipt to authenticated;

-- ── admin_uncancel_receipt: same signature as 0024, now also clears the
-- reason so a future re-cancel can't inherit a stale one ───────────────────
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
    set cancelled = false, cancelled_at = null, cancelled_by = null, cancelled_reason = null
    where id = p_receipt_id
    returning * into v_row;

  insert into receipt_audit_log (receipt_id, receipt_no, action, actor, old_values, new_values)
  values (v_row.id, v_row.receipt_no, 'uncancel', auth.uid(), to_jsonb(v_old_row), to_jsonb(v_row));

  return v_row;
end;
$$;

grant execute on function admin_uncancel_receipt to authenticated;

-- ── Bulk-mark a receipt-book number as voided (Super Admin only) ──────────
create or replace function admin_add_voided_receipt(p_receipt_no int, p_reason text)
returns voided_receipt_numbers
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row voided_receipt_numbers;
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can mark a receipt number as voided';
  end if;

  if p_reason is null or length(trim(p_reason)) = 0 then
    raise exception 'A reason is required';
  end if;

  if exists (select 1 from receipts where receipt_no = p_receipt_no) then
    raise exception 'Receipt No. % already exists as a real receipt -- cancel it instead of marking it voided', p_receipt_no;
  end if;

  insert into voided_receipt_numbers (receipt_no, reason, voided_by)
  values (p_receipt_no, trim(p_reason), auth.uid())
  returning * into v_row;

  return v_row;
end;
$$;

grant execute on function admin_add_voided_receipt to authenticated;

-- ── Cancelled receipts with their reason + who cancelled them, for the new
-- Admin "Missing & Cancelled Receipts" page (Super Admin only) ─────────────
create or replace function admin_list_cancelled_receipts()
returns table (
  receipt_no int,
  receipt_date date,
  donor_name text,
  amount numeric,
  currency text,
  cancelled_at timestamptz,
  cancelled_reason text,
  cancelled_by_name text,
  cancelled_by_email text
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not is_super_admin() then
    raise exception 'Only the super admin can view the cancelled receipts list';
  end if;

  return query
    select r.receipt_no, r.receipt_date, r.donor_name, r.amount, r.currency,
           r.cancelled_at, r.cancelled_reason, p.full_name, p.email
    from receipts r
    left join profiles p on p.id = r.cancelled_by
    where r.cancelled
    order by r.receipt_no;
end;
$$;

grant execute on function admin_list_cancelled_receipts to authenticated;

-- ── Gaps in the receipt number sequence not explained by any real receipt
-- (any state) or a voided number -- i.e. genuinely unaccounted for and worth
-- checking against the physical paper book (Super Admin only) ─────────────
create or replace function admin_find_missing_receipts()
returns table (receipt_no int)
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
    select gs.n
    from generate_series(1, coalesce(v_max, 0)) as gs(n)
    where not exists (select 1 from receipts r where r.receipt_no = gs.n)
      and not exists (select 1 from voided_receipt_numbers v where v.receipt_no = gs.n)
    order by gs.n;
end;
$$;

grant execute on function admin_find_missing_receipts to authenticated;
