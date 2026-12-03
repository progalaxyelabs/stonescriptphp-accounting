-- ==========================================
-- Function: accounting_post_purchase_bill(...)
-- Post a supplier's bill / purchase invoice: Dr purchases (or each line's "account", e.g. 'fixed_assets'
-- for a capital purchase), Dr input CGST/SGST/IGST/cess, Cr payable (default sundry_creditors; 'cash' or a
-- bank code when paid on the spot). Lines with "reverse_charge": true book the GST as Dr input / Cr
-- gst_rcm_payable. Idempotent on (p_source_type, p_source_id).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_post_purchase_bill(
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
    p_source_type TEXT DEFAULT 'purchase_bill',
    p_party_type TEXT DEFAULT 'supplier'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN accounting__post_document('purchase', p_source_type, p_source_id, p_entry_date, p_lines, p_payable_account,
                                p_party_type, p_party_id, p_party_name, p_round_off, p_expected_total, p_narration, p_created_by);
END;
$$;
