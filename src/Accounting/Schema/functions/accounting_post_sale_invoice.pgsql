-- ==========================================
-- Function: accounting_post_sale_invoice(...)
-- Post a sale invoice / bill: Dr receivable (default sundry_debtors; pass 'cash' or a bank account code
-- for a counter sale paid on the spot), Cr sales (or each line's "account"), Cr output CGST/SGST/IGST/cess.
-- Idempotent on (p_source_type, p_source_id): call it from the app's "invoice issued" event; a retry
-- returns status 'existing'. See accounting__post_document for the p_lines format and checks.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_post_sale_invoice(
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
    p_source_type TEXT DEFAULT 'sale_invoice',
    p_party_type TEXT DEFAULT 'customer'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN accounting__post_document('sale', p_source_type, p_source_id, p_entry_date, p_lines, p_receivable_account,
                                p_party_type, p_party_id, p_party_name, p_round_off, p_expected_total, p_narration, p_created_by);
END;
$$;
