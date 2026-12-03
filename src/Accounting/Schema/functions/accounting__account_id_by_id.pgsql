-- ==========================================
-- Function: accounting__account_id_by_id(id)
-- Validates an account id for posting (exists and active, else BK004). Used by reversals, which must hit
-- exactly the same ledger as the original line.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__account_id_by_id(p_id BIGINT)
RETURNS BIGINT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_active BOOLEAN;
BEGIN
    SELECT is_active INTO v_active FROM accounting_accounts WHERE id = p_id;
    IF v_active IS NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_NOT_FOUND: no account with id %', p_id USING ERRCODE = 'BK004';
    END IF;
    IF NOT v_active THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_INACTIVE: account id % is inactive', p_id USING ERRCODE = 'BK004';
    END IF;
    RETURN p_id;
END;
$$;
