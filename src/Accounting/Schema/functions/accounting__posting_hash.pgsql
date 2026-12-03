-- ==========================================
-- Function: accounting__posting_hash(entry_date, voucher_type, lines)  (internal)
-- Fingerprint of what an entry says: date, voucher type and every line's account, debit, credit and party
-- (order-independent). Idempotency compares it, so a repeated post is 'existing' only when it would book
-- exactly the same thing; a same-total edit (CGST/SGST -> IGST, another party, date or account) is refused.
-- p_lines: normalised lines [{"account_id","debit","credit","party_type","party_id"}].
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__posting_hash(
    p_entry_date DATE,
    p_voucher_type TEXT,
    p_lines JSONB
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_body TEXT;
BEGIN
    SELECT string_agg(x.k, ';' ORDER BY x.k) INTO v_body
      FROM (
        -- round(..., 2): 1180, 1180.0 and "1180.00" are the same amount and must hash the same
        SELECT concat_ws('|', l.value->>'account_id', round((l.value->>'debit')::NUMERIC, 2)::TEXT, round((l.value->>'credit')::NUMERIC, 2)::TEXT,
                         COALESCE(l.value->>'party_type', ''), COALESCE(l.value->>'party_id', '')) AS k
          FROM jsonb_array_elements(p_lines) l
      ) x;
    RETURN md5(p_entry_date::TEXT || '#' || p_voucher_type || '#' || COALESCE(v_body, ''));
END;
$$;
