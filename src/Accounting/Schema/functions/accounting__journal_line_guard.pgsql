-- ==========================================
-- Function: accounting__journal_line_guard  (trigger function + its trigger)
-- BEFORE INSERT on accounting_journal_lines:
--   * a line may only be added in the SAME transaction that created its entry (a posted entry is closed);
--   * the account must be active.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__journal_line_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_txid BIGINT;
    v_active BOOLEAN;
BEGIN
    SELECT created_txid INTO v_txid FROM accounting_journal_entries WHERE id = NEW.entry_id;
    IF v_txid IS DISTINCT FROM txid_current() THEN
        RAISE EXCEPTION 'ACCOUNTING_IMMUTABLE: entry % is already posted; lines cannot be added to it', NEW.entry_id
            USING ERRCODE = 'BK002';
    END IF;
    SELECT is_active INTO v_active FROM accounting_accounts WHERE id = NEW.account_id;
    IF v_active IS NOT TRUE THEN
        RAISE EXCEPTION 'ACCOUNTING_ACCOUNT_INACTIVE: account id % is inactive or missing', NEW.account_id
            USING ERRCODE = 'BK004';
    END IF;
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('accounting_journal_lines') IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'accounting_journal_lines_guard' AND tgrelid = 'accounting_journal_lines'::regclass) THEN
        CREATE TRIGGER accounting_journal_lines_guard
            BEFORE INSERT ON accounting_journal_lines
            FOR EACH ROW EXECUTE FUNCTION accounting__journal_line_guard();
    END IF;
END $$;
