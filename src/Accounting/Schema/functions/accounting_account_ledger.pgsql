-- ==========================================
-- Function: accounting_account_ledger(account_ref, from?, to?)
-- Ledger statement of one account (system_key or code): opening, every line with running balance, closing.
-- Defaults: to = today, from = start of that financial year. Inactive accounts can still be reported.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_account_ledger(
    p_account_ref TEXT,
    p_from DATE DEFAULT NULL,
    p_to DATE DEFAULT NULL
)
RETURNS TABLE (
    row_kind TEXT, entry_date DATE, entry_id BIGINT, voucher_type VARCHAR, source_type VARCHAR, source_id VARCHAR,
    account_code VARCHAR, account_name VARCHAR, party_name VARCHAR, narration TEXT,
    debit NUMERIC, credit NUMERIC, balance NUMERIC, balance_side TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_p RECORD;
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT * INTO v_p FROM accounting__period(p_from, p_to);
    RETURN QUERY SELECT * FROM accounting__ledger(ARRAY[accounting__account_id(p_account_ref, false)], v_p.period_from, v_p.period_to);
END;
$$;
