-- Clear out all test receipts so the Trust starts fresh from today's go-live.
-- next_receipt_no is deliberately NOT reset here -- the Trust will supply
-- their actual current running receipt number to continue from.
delete from receipts;
