-- ==========================================
-- Function: accounting_bank_book(account_ref?, from?, to?)
-- Bank book of one bank account (account_ref = its code or 'bank'), or of all accounts in group 'bank'
-- combined when account_ref is NULL. Defaults: to = today, from = start of that financial year.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_bank_book(
    p_account_ref TEXT DEFAULT NULL,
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
    v_ids BIGINT[];
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT * INTO v_p FROM accounting__period(p_from, p_to);
    IF p_account_ref IS NULL THEN
        v_ids := ARRAY(SELECT id FROM accounting_accounts WHERE account_group = 'bank');
    ELSE
        v_ids := ARRAY[accounting__account_id(p_account_ref, false)];
        IF NOT EXISTS (SELECT 1 FROM accounting_accounts WHERE id = v_ids[1] AND account_group = 'bank') THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % is not a bank account', p_account_ref USING ERRCODE = 'BK006';
        END IF;
    END IF;
    RETURN QUERY SELECT * FROM accounting__ledger(v_ids, v_p.period_from, v_p.period_to);
END;
$$;
