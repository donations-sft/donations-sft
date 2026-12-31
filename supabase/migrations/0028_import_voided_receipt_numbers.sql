-- One-time bulk import of receipt-book numbers that were physically
-- cancelled/spoiled before any donation was ever written against them,
-- identified from a paper-book audit on 2026-12-31 (Cancel Receipt_31.12.26
-- .xlsx -- never shared with Claude, only the bare receipt numbers were
-- used here). Three numbers originally flagged in that file turned out to
-- be transcription slips against real, already-imported donations and were
-- corrected before this insert: 2019 -> 2119, 2870 -> 2869; 3752 was
-- confirmed as a genuine real donation and is not voided at all.
insert into voided_receipt_numbers (receipt_no, reason, voided_by, voided_at)
select n, 'Physically cancelled in paper receipt book before any donation was recorded (paper-book audit 2026-12-31)',
  '2cbba711-0118-424e-b1d5-57fbe9c0485c', now()
from unnest(array[
  2032,2047,2051,2055,2072,2082,2112,2114,2119,2124,2126,2709,2716,2756,2812,2865,2869,
  2900,2901,2903,2910,2912,2923,2928,2936,2945,2960,2980,2988,3044,3064,3950,3051,3069,
  3070,3071,3005,3016,3019,3092,3093,3094,3102,3104,3106,3108,3110,3726,3737,3739,3749,
  3759,3760,3761,3762,3763,3807,3815,3825,3827,3829,3837,3858,3877,3882,3886,3893,3894,
  3895,3910,3915,3924,3925,3926,3927,3928,4106,4115,4116,4123,4130,4131,4133,4156,4186,4192
]) as n
on conflict (receipt_no) do nothing;
