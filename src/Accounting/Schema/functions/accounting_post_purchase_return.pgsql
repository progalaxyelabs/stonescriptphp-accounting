-- ==========================================
-- Function: accounting_post_purchase_return(...)
-- Post a purchase return / debit note to a supplier: Dr payable (default sundry_creditors), Cr purchase_returns
-- (or each line's "account"), Cr input CGST/SGST/IGST/cess. Idempotent on (p_source_type, p_source_id).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_post_purchase_return(
    p_source_id TEXT,
    p_entry_date DATE,
    p_lines JSONB,
    p_party_name TEXT DEFAULT NULL,
    p_party_id TEXT DEFAULT NULL,
    p_payable_account TEXT DEFAULT 'sundry_creditors',
    p_round_off NUMERIC DEFAULT 0,
    p_expected_total NUMERIC DEFAULT NULL,
    p_narration TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_source_type TEXT DEFAULT 'purchase_return',
    p_party_type TEXT DEFAULT 'supplier'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN accounting__post_document('debit_note', p_source_type, p_source_id, p_entry_date, p_lines, p_payable_account,
                                p_party_type, p_party_id, p_party_name, p_round_off, p_expected_total, p_narration, p_created_by);
END;
$$;
