-- ==========================================
-- Function: accounting_post_payment(...)
-- Post money paid out: Dr the account it settles (default sundry_creditors with the supplier as party;
-- 'salary_payable', 'loans_borrowed', 'gst_rcm_payable', ...), Cr the account it was paid from (default
-- 'cash'; a bank code). Idempotent on (p_source_type, p_source_id).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_post_payment(
    p_source_id TEXT,
    p_entry_date DATE,
    p_amount NUMERIC,
    p_paid_from_account TEXT DEFAULT 'cash',
    p_to_account TEXT DEFAULT 'sundry_creditors',
    p_party_name TEXT DEFAULT NULL,
    p_party_id TEXT DEFAULT NULL,
    p_narration TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_source_type TEXT DEFAULT 'payment',
    p_party_type TEXT DEFAULT 'supplier'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM accounting__assert_app_source_type(p_source_type);
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: payment amount must be greater than zero' USING ERRCODE = 'BK006';
    END IF;
    RETURN accounting__post_entry('payment', p_source_type, p_source_id, p_entry_date, p_narration,
        jsonb_build_array(
            jsonb_build_object('account', COALESCE(p_to_account, 'sundry_creditors'), 'debit', p_amount,
                               'party_type', p_party_type, 'party_id', p_party_id, 'party_name', p_party_name),
            jsonb_build_object('account', COALESCE(p_paid_from_account, 'cash'), 'credit', p_amount)),
        p_created_by);
END;
$$;
