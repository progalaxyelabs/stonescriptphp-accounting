-- ==========================================
-- Function: accounting__account_id(ref [, require_active])
-- Resolves an account reference: a system_key ('cash', 'sales', 'output_cgst', ...) first, else an account
-- code ('1200', or a tenant code such as 'HDFC-01'). Raises BK004 when missing, or inactive while
-- require_active (posting). Reports pass require_active = false.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__account_id(
    p_ref TEXT,
    p_require_active BOOLEAN DEFAULT true
)
RETURNS BIGINT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_id BIGINT;
    v_active BOOLEAN;
BEGIN
    IF p_ref IS NULL OR btrim(p_ref) = '' THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_NOT_FOUND: empty account reference' USING ERRCODE = 'BK004';
    END IF;
    SELECT id, is_active INTO v_id, v_active FROM accounting_accounts WHERE system_key = p_ref;
    IF v_id IS NULL THEN
        SELECT id, is_active INTO v_id, v_active FROM accounting_accounts WHERE code = p_ref;
    END IF;
    IF v_id IS NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_NOT_FOUND: no account with system key or code %', p_ref USING ERRCODE = 'BK004';
    END IF;
    IF p_require_active AND NOT v_active THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_INACTIVE: account % is inactive', p_ref USING ERRCODE = 'BK004';
    END IF;
    RETURN v_id;
END;
$$;
