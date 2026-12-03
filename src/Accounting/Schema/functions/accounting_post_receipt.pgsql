-- ==========================================
-- Function: accounting_post_receipt(...)
-- Post money received: Dr the account it went into (default 'cash'; a bank code for UPI / card / bank),
-- Cr the account it settles (default sundry_debtors with the customer as party; 'customer_advances' for an
-- advance; an income account such as 'service_income' for money received without an invoice).
-- Idempotent on (p_source_type, p_source_id).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_post_receipt(
    p_source_id TEXT,
    p_entry_date DATE,
    p_amount NUMERIC,
    p_deposit_account TEXT DEFAULT 'cash',
    p_from_account TEXT DEFAULT 'sundry_debtors',
    p_party_name TEXT DEFAULT NULL,
    p_party_id TEXT DEFAULT NULL,
    p_narration TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_source_type TEXT DEFAULT 'receipt',
    p_party_type TEXT DEFAULT 'customer'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM accounting__assert_app_source_type(p_source_type);
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: receipt amount must be greater than zero' USING ERRCODE = 'BK006';
    END IF;
    RETURN accounting__post_entry('receipt', p_source_type, p_source_id, p_entry_date, p_narration,
        jsonb_build_array(
            jsonb_build_object('account', COALESCE(p_deposit_account, 'cash'), 'debit', p_amount),
            jsonb_build_object('account', COALESCE(p_from_account, 'sundry_debtors'), 'credit', p_amount,
                               'party_type', p_party_type, 'party_id', p_party_id, 'party_name', p_party_name)),
        p_created_by);
END;
$$;
