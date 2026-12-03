-- ==========================================
-- Function: accounting__runs_guard  (trigger function + its trigger)
-- BEFORE UPDATE on accounting_depreciation_runs: only the one-time reversal stamp (reversed_at, reversed_by,
-- reversal_entry_id, reversal_reason: NULL -> value) may be written. Everything else is immutable.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__runs_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.reversed_at IS NOT NULL
       OR NEW.reversed_at IS NULL
       OR NEW.id IS DISTINCT FROM OLD.id
       OR NEW.fy_label IS DISTINCT FROM OLD.fy_label
       OR NEW.fy_start IS DISTINCT FROM OLD.fy_start
       OR NEW.fy_end IS DISTINCT FROM OLD.fy_end
       OR NEW.revision IS DISTINCT FROM OLD.revision
       OR NEW.entry_id IS DISTINCT FROM OLD.entry_id
       OR NEW.total_depreciation IS DISTINCT FROM OLD.total_depreciation
       OR NEW.created_by IS DISTINCT FROM OLD.created_by
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'ACCOUNTING_IMMUTABLE: depreciation run % can only be stamped as reversed, once', OLD.id
            USING ERRCODE = 'BK002';
    END IF;
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('accounting_depreciation_runs') IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'accounting_depreciation_runs_guard' AND tgrelid = 'accounting_depreciation_runs'::regclass) THEN
        CREATE TRIGGER accounting_depreciation_runs_guard
            BEFORE UPDATE ON accounting_depreciation_runs
            FOR EACH ROW EXECUTE FUNCTION accounting__runs_guard();
    END IF;
END $$;
