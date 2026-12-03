-- ==========================================
-- Function: accounting_create_account(code, name, account_type, account_group, ...)
-- Add a tenant account (another bank account, a specific expense head, a named loan, ...).
-- Idempotent on code: the same code with the same type and group returns the existing account
-- (status 'existing'); a clash with a different type/group raises BK006.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_create_account(
    p_code TEXT,
    p_name TEXT,
    p_account_type TEXT,
    p_account_group TEXT,
    p_parent_ref TEXT DEFAULT NULL,
    p_bank_name TEXT DEFAULT NULL,
    p_bank_account_last4 TEXT DEFAULT NULL,
    p_bank_ifsc TEXT DEFAULT NULL,
    p_description TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_existing accounting_accounts%ROWTYPE;
    v_parent BIGINT;
    v_id BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    IF p_code IS NULL OR btrim(p_code) = '' OR p_name IS NULL OR btrim(p_name) = '' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: account code and name are required' USING ERRCODE = 'BK006';
    END IF;
    IF EXISTS (SELECT 1 FROM accounting_accounts WHERE system_key = btrim(p_code)) THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % is a system account key; choose another code', p_code USING ERRCODE = 'BK006';
    END IF;
    IF p_bank_account_last4 IS NOT NULL AND p_bank_account_last4 !~ '^[0-9]{4}$' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: store only the last 4 digits of a bank account number' USING ERRCODE = 'BK006';
    END IF;

    SELECT * INTO v_existing FROM accounting_accounts WHERE code = btrim(p_code);
    IF FOUND THEN
        IF v_existing.account_type = p_account_type AND v_existing.account_group = p_account_group THEN
            RETURN json_build_object('status', 'existing', 'id', v_existing.id, 'code', v_existing.code);
        END IF;
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: account code % already exists as %/%', p_code, v_existing.account_type, v_existing.account_group
            USING ERRCODE = 'BK006';
    END IF;

    IF p_parent_ref IS NOT NULL THEN
        v_parent := accounting__account_id(p_parent_ref, false);
    END IF;

    BEGIN
        INSERT INTO accounting_accounts (code, name, account_type, account_group, parent_id, bank_name, bank_account_last4,
                                    bank_ifsc, description, created_by, updated_by)
        VALUES (btrim(p_code), btrim(p_name), p_account_type, p_account_group, v_parent, p_bank_name, p_bank_account_last4,
                p_bank_ifsc, p_description, p_created_by, p_created_by)
        RETURNING id INTO v_id;
    EXCEPTION WHEN check_violation THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % / % is not a valid account type / group pair', p_account_type, p_account_group
            USING ERRCODE = 'BK006';
    END;
    RETURN json_build_object('status', 'created', 'id', v_id, 'code', btrim(p_code));
END;
$$;
