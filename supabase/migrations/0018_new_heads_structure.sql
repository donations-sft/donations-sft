-- Replace the old Main/Sub Head list with the Trust's official head
-- structure (from heads.xlsx), carrying the Sr. No. (A, A.1, C.1.1 ...)
-- against each head so Admin -> Donation Heads can display it.

alter table heads add column if not exists sr_no text;

-- Confirmed test-only data -- safe to clear before swapping the heads
-- that those test receipts point to.
delete from receipts;
update app_settings set value = '1', updated_at = now() where key = 'next_receipt_no';

-- Old top-level heads (children cascade via heads.parent_id FK)
delete from heads where parent_id is null;

do $$
declare
  v_a uuid; v_b uuid; v_c uuid; v_d uuid; v_e uuid;
  v_c1 uuid; v_c2 uuid; v_c3 uuid;
begin
  insert into heads (parent_id, name, sort_order, sr_no) values (null, 'Corpus Donation', 1, 'A') returning id into v_a;
  insert into heads (parent_id, name, sort_order, sr_no) values (null, 'General Donation', 2, 'B') returning id into v_b;
  insert into heads (parent_id, name, sort_order, sr_no) values (null, 'Specific Donation', 3, 'C') returning id into v_c;
  insert into heads (parent_id, name, sort_order, sr_no) values (null, 'FCRA Donation', 4, 'D') returning id into v_d;
  insert into heads (parent_id, name, sort_order, sr_no) values (null, 'Inkind Donation', 5, 'E') returning id into v_e;

  insert into heads (parent_id, name, sort_order, sr_no) values
    (v_a, 'Corpus-One Day Meal', 1, 'A.1'),
    (v_a, 'Corpus-Poor Patient', 2, 'A.2'),
    (v_a, 'Corpus-General', 3, 'A.3');

  insert into heads (parent_id, name, sort_order, sr_no) values
    (v_b, 'General Activity', 1, 'B.1');

  insert into heads (parent_id, name, sort_order, sr_no) values (v_c, 'Health', 1, 'C.1') returning id into v_c1;
  insert into heads (parent_id, name, sort_order, sr_no) values (v_c, 'Education', 2, 'C.2') returning id into v_c2;
  insert into heads (parent_id, name, sort_order, sr_no) values (v_c, 'Relief / Livelihood Funds', 3, 'C.3') returning id into v_c3;

  insert into heads (parent_id, name, sort_order, sr_no) values
    (v_c1, 'Poor Patient Fund', 1, 'C.1.1'),
    (v_c1, 'One Day Meal Fund', 2, 'C.1.2'),
    (v_c1, 'Dialysis Fund', 3, 'C.1.3'),
    (v_c1, 'Medical Equipment Fund-RKPH', 4, 'C.1.4'),
    (v_c1, 'Medical Equipment Fund-SMC', 5, 'C.1.5'),
    (v_c1, 'Instrument Bank Fund', 6, 'C.1.6'),
    (v_c1, 'Hospital Expansion Fund-RKPH', 7, 'C.1.7'),
    (v_c1, 'Hospital Expansion Fund-SMC', 8, 'C.1.8'),
    (v_c1, 'Canteen Equipment Fund', 9, 'C.1.9'),
    (v_c1, 'Geriatric Care Fund', 10, 'C.1.10'),
    (v_c1, 'Health Camp Fund', 11, 'C.1.11'),
    (v_c1, 'Ambulance / Van Fund', 12, 'C.1.12');

  insert into heads (parent_id, name, sort_order, sr_no) values
    (v_c2, 'Skill Training Fund', 1, 'C.2.1'),
    (v_c2, 'Youth Education Fund', 2, 'C.2.2'),
    (v_c2, 'Training Equipment Fund', 3, 'C.2.3'),
    (v_c2, 'Building Maintenance Fund', 4, 'C.2.4');

  insert into heads (parent_id, name, sort_order, sr_no) values
    (v_c3, 'Agri Diversification Fund', 1, 'C.3.1'),
    (v_c3, 'Kamdhenu Funds', 2, 'C.3.2'),
    (v_c3, 'Bio Inputs Funds', 3, 'C.3.3'),
    (v_c3, 'Farm School Fund', 4, 'C.3.4'),
    (v_c3, 'Relief Fund', 5, 'C.3.5');

  insert into heads (parent_id, name, sort_order, sr_no) values
    (v_d, 'General Activity', 1, 'D.1'),
    (v_d, 'Specific Fund', 2, 'D.2');

  insert into heads (parent_id, name, sort_order, sr_no) values
    (v_e, 'Healthcare Support', 1, 'E.1'),
    (v_e, 'Trust Activity', 2, 'E.2');
end $$;
