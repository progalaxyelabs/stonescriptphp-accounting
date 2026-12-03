-- ==========================================
-- Function: accounting_post_expense(...)
-- Post an expense: Dr the expense account (each line's "account", e.g. 'rent', 'electricity', 'salaries';
-- default general_expenses), Dr input GST when claimable, Cr the account it was paid from (default 'cash';
-- a bank code, or 'sundry_creditors' when it is still unpaid). Idempotent on (p_source_type, p_source_id).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_post_expense(
    p_source_id TEXT,
    p_entry_date DATE,
    p_lines JSONB,
    p_paid_from_account TEXT DEFAULT 'cash',
    p_party_name TEXT DEFAULT NULL,
    p_party_id TEXT DEFAULT NULL,
    p_round_off NUMERIC DEFAULT 0,
    p_expected_total NUMERIC DEFAULT NULL,
    p_narration TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_source_type TEXT DEFAULT 'expense',
    p_party_type TEXT DEFAULT 'supplier'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN accounting__post_document('expense', p_source_type, p_source_id, p_entry_date, p_lines, p_paid_from_account,
                                p_party_type, p_party_id, p_party_name, p_round_off, p_expected_total, p_narration, p_created_by);
END;
$$;
