-- ==========================================
-- Function: accounting_post_sale_credit_note(...)
-- Post a credit note / sales return against a customer: Dr sales_returns (or each line's "account"),
-- Dr output CGST/SGST/IGST/cess, Cr receivable (default sundry_debtors; 'cash' / a bank code for a cash refund).
-- Idempotent on (p_source_type, p_source_id). Note: a CANCELLED bill that was posted by mistake is better
-- undone with accounting_reverse_source (it removes the sale); a credit note records a return / allowance.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_post_sale_credit_note(
    p_source_id TEXT,
    p_entry_date DATE,
    p_lines JSONB,
    p_party_name TEXT DEFAULT NULL,
    p_party_id TEXT DEFAULT NULL,
    p_receivable_account TEXT DEFAULT 'sundry_debtors',
    p_round_off NUMERIC DEFAULT 0,
    p_expected_total NUMERIC DEFAULT NULL,
    p_narration TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_source_type TEXT DEFAULT 'sale_credit_note',
    p_party_type TEXT DEFAULT 'customer'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN accounting__post_document('credit_note', p_source_type, p_source_id, p_entry_date, p_lines, p_receivable_account,
                                p_party_type, p_party_id, p_party_name, p_round_off, p_expected_total, p_narration, p_created_by);
END;
$$;
