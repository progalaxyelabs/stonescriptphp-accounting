-- ==========================================
-- Function: accounting__journal_entry_guard  (trigger function + its trigger)
-- BEFORE INSERT on accounting_journal_entries, so the rules hold even for an INSERT that bypasses the functions:
--   * created_txid is always this transaction (a forged value could reopen a posted entry for new lines);
--   * fy_label always follows entry_date;
--   * no entry dated on or before accounting_settings.lock_until (BK005).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__journal_entry_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_lock DATE;
BEGIN
    NEW.created_txid := txid_current();
    NEW.fy_label := accounting_fy_label(NEW.entry_date);
    SELECT lock_until INTO v_lock FROM accounting_settings WHERE id = 1;
    IF v_lock IS NOT NULL AND NEW.entry_date <= v_lock THEN
        RAISE EXCEPTION 'ACCOUNTING_PERIOD_LOCKED: the books are locked up to %; entry date % is not allowed', v_lock, NEW.entry_date
            USING ERRCODE = 'BK005';
    END IF;
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('accounting_journal_entries') IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'accounting_journal_entries_guard' AND tgrelid = 'accounting_journal_entries'::regclass) THEN
        CREATE TRIGGER accounting_journal_entries_guard
            BEFORE INSERT ON accounting_journal_entries
            FOR EACH ROW EXECUTE FUNCTION accounting__journal_entry_guard();
    END IF;
END $$;
