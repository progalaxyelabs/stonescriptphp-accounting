-- ==========================================
-- Function: accounting_cash_book(from?, to?)
-- Cash book: every account in group 'cash' (cash in hand + any petty-cash accounts the tenant added),
-- opening, lines with running balance, closing. Defaults: to = today, from = start of that financial year.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_cash_book(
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
    RETURN QUERY SELECT * FROM accounting__ledger(
        ARRAY(SELECT id FROM accounting_accounts WHERE account_group = 'cash'), v_p.period_from, v_p.period_to);
END;
$$;
