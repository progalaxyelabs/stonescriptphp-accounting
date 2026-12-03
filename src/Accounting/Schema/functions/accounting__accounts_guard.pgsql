-- ==========================================
-- Function: accounting__accounts_guard  (trigger function + its trigger)
-- BEFORE UPDATE on accounting_accounts:
--   * code, system_key and is_system never change;
--   * a system account cannot be deactivated, retyped or regrouped;
--   * any account that has journal lines cannot change account_type or account_group (it would silently
--     move posted money between P&L and balance sheet).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__accounts_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.code IS DISTINCT FROM OLD.code
       OR NEW.system_key IS DISTINCT FROM OLD.system_key
       OR NEW.is_system IS DISTINCT FROM OLD.is_system
       OR NEW.id IS DISTINCT FROM OLD.id THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_LOCKED: code / system_key / is_system of account % cannot change', OLD.code
            USING ERRCODE = 'BK006';
    END IF;
    IF OLD.is_system AND (NEW.is_active IS DISTINCT FROM OLD.is_active
                          OR NEW.account_type IS DISTINCT FROM OLD.account_type
                          OR NEW.account_group IS DISTINCT FROM OLD.account_group) THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_LOCKED: system account % cannot be deactivated, retyped or regrouped', OLD.code
            USING ERRCODE = 'BK006';
    END IF;
    IF (NEW.account_type IS DISTINCT FROM OLD.account_type OR NEW.account_group IS DISTINCT FROM OLD.account_group)
       AND EXISTS (SELECT 1 FROM accounting_journal_lines WHERE account_id = OLD.id) THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_LOCKED: account % has postings; its type / group cannot change', OLD.code
            USING ERRCODE = 'BK006';
    END IF;
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('accounting_accounts') IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'accounting_accounts_guard' AND tgrelid = 'accounting_accounts'::regclass) THEN
        CREATE TRIGGER accounting_accounts_guard
            BEFORE UPDATE ON accounting_accounts
            FOR EACH ROW EXECUTE FUNCTION accounting__accounts_guard();
    END IF;
END $$;
