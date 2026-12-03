-- ==========================================
-- Function: accounting_post_journal(...)
-- Manual journal voucher (the accountant's / CA's entry), also used for opening balances
-- (p_voucher_type 'opening', e.g. Dr bank / Cr capital). p_lines: [{"account","debit","credit",
-- "party_type"?,"party_id"?,"party_name"?,"narration"?}]; debits must equal credits.
-- p_source_id is the idempotency key (e.g. the app's form submission id). When NULL a random id is used,
-- so each call posts a new entry - pass a key whenever the call may be retried.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_post_journal(
    p_source_id TEXT,
    p_entry_date DATE,
    p_lines JSONB,
    p_narration TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_voucher_type TEXT DEFAULT 'journal',
    p_source_type TEXT DEFAULT 'manual_journal'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_voucher_type NOT IN ('journal', 'opening') THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: a manual entry is a journal or opening voucher, not %', p_voucher_type
            USING ERRCODE = 'BK006';
    END IF;
    PERFORM accounting__assert_app_source_type(p_source_type);
    RETURN accounting__post_entry(p_voucher_type, p_source_type, COALESCE(NULLIF(p_source_id, ''), gen_random_uuid()::TEXT),
                             p_entry_date, p_narration, p_lines, p_created_by);
END;
$$;
