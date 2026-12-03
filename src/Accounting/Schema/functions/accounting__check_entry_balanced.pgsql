-- ==========================================
-- Function: accounting__check_entry_balanced  (constraint trigger function + its DEFERRED constraint triggers)
-- THE balance guarantee, enforced in SQL whatever the caller does: at COMMIT every journal entry must have
-- at least two lines, sum(debit) = sum(credit), and that sum = total_amount. A violation aborts the whole
-- transaction (SQLSTATE BK001). The posting functions validate first and raise the same code early.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__check_entry_balanced()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_entry_id BIGINT;
    v_total NUMERIC(14, 2);
    v_dr NUMERIC;
    v_cr NUMERIC;
    v_n INTEGER;
BEGIN
    IF TG_TABLE_NAME = 'accounting_journal_entries' THEN
        v_entry_id := NEW.id;
    ELSE
        v_entry_id := NEW.entry_id;
    END IF;

    SELECT total_amount INTO v_total FROM accounting_journal_entries WHERE id = v_entry_id;
    SELECT count(*), COALESCE(sum(debit), 0), COALESCE(sum(credit), 0)
      INTO v_n, v_dr, v_cr
      FROM accounting_journal_lines WHERE entry_id = v_entry_id;

    IF v_n < 2 OR v_dr <> v_cr OR v_dr <> v_total THEN
        RAISE EXCEPTION 'ACCOUNTING_UNBALANCED: entry % has % line(s), debit % , credit %, total_amount %',
                        v_entry_id, v_n, v_dr, v_cr, v_total
            USING ERRCODE = 'BK001';
    END IF;
    RETURN NULL;
END;
$$;

DO $$
BEGIN
    IF to_regclass('accounting_journal_lines') IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'accounting_journal_lines_balanced' AND tgrelid = 'accounting_journal_lines'::regclass) THEN
        CREATE CONSTRAINT TRIGGER accounting_journal_lines_balanced
            AFTER INSERT ON accounting_journal_lines
            DEFERRABLE INITIALLY DEFERRED
            FOR EACH ROW EXECUTE FUNCTION accounting__check_entry_balanced();
    END IF;
    IF to_regclass('accounting_journal_entries') IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'accounting_journal_entries_balanced' AND tgrelid = 'accounting_journal_entries'::regclass) THEN
        CREATE CONSTRAINT TRIGGER accounting_journal_entries_balanced
            AFTER INSERT ON accounting_journal_entries
            DEFERRABLE INITIALLY DEFERRED
            FOR EACH ROW EXECUTE FUNCTION accounting__check_entry_balanced();
    END IF;
END $$;
