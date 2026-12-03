-- ==========================================
-- Function: accounting__journal_immutable  (trigger function + its triggers)
-- A posted journal entry, its lines and the per-asset depreciation detail never change. Corrections are
-- reversal entries (accounting_reverse_entry / accounting_reverse_source). SQLSTATE BK002.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__journal_immutable()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'ACCOUNTING_IMMUTABLE: rows of % cannot be updated; post a reversal entry instead', TG_TABLE_NAME
        USING ERRCODE = 'BK002';
END;
$$;

DO $$
DECLARE
    v_table TEXT;
BEGIN
    FOREACH v_table IN ARRAY ARRAY['accounting_journal_entries', 'accounting_journal_lines', 'accounting_asset_depreciation'] LOOP
        IF to_regclass(v_table) IS NULL THEN
            CONTINUE;
        END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = v_table || '_immutable' AND tgrelid = v_table::regclass) THEN
            EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION accounting__journal_immutable()',
                           v_table || '_immutable', v_table);
        END IF;
    END LOOP;
END $$;
