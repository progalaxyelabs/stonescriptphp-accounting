-- ==========================================
-- Function: accounting_update_account(ref, name?, is_active?, description?, bank fields?, updated_by?)
-- Rename / describe an account, or deactivate a tenant account (it then refuses new postings; its history
-- stays). System accounts cannot be deactivated (accounting__accounts_guard). Nothing is ever deleted.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_update_account(
    p_ref TEXT,
    p_name TEXT DEFAULT NULL,
    p_is_active BOOLEAN DEFAULT NULL,
    p_description TEXT DEFAULT NULL,
    p_bank_name TEXT DEFAULT NULL,
    p_bank_account_last4 TEXT DEFAULT NULL,
    p_bank_ifsc TEXT DEFAULT NULL,
    p_updated_by TEXT DEFAULT NULL
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_id BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    v_id := accounting__account_id(p_ref, false);
    IF p_bank_account_last4 IS NOT NULL AND p_bank_account_last4 !~ '^[0-9]{4}$' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: store only the last 4 digits of a bank account number' USING ERRCODE = 'BK006';
    END IF;
    UPDATE accounting_accounts
       SET name = COALESCE(NULLIF(btrim(p_name), ''), name),
           is_active = COALESCE(p_is_active, is_active),
           description = COALESCE(p_description, description),
           bank_name = COALESCE(p_bank_name, bank_name),
           bank_account_last4 = COALESCE(p_bank_account_last4, bank_account_last4),
           bank_ifsc = COALESCE(p_bank_ifsc, bank_ifsc),
           updated_by = p_updated_by
     WHERE id = v_id;
    RETURN (SELECT json_build_object('status', 'updated', 'id', id, 'code', code, 'name', name, 'is_active', is_active)
              FROM accounting_accounts WHERE id = v_id);
END;
$$;
