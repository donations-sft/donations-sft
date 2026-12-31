-- The 86 historical voided numbers (0028) were given a long, auto-generated
-- reason. The admin UI now displays them merged into one "Cancelled" list
-- alongside real reversed donations, and wants a short tag for this legacy
-- batch specifically, distinct from any reason an admin types in going
-- forward -- so relabel just that batch.
update voided_receipt_numbers
  set reason = 'Old Cancelled'
  where reason = 'Physically cancelled in paper receipt book before any donation was recorded (paper-book audit 2026-12-31)';
