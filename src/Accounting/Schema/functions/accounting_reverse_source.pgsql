-- ==========================================
-- Function: accounting_reverse_source(source_type, source_id, reversal_date?, reason?, created_by?, intent?)
-- Reverse whatever is currently posted for an app document:
--   * document CANCELLED -> intent 'cancel' (default). A later repeat of the original "issued" event then
--     returns status 'cancelled' instead of posting the bill again.
--   * document EDITED    -> intent 'amend', then post the corrected document (revision 2, ...).
-- The reversal is dated like the original entry unless a date is given (see accounting__reverse_entry).
-- Idempotent: when the latest posting is already reversed it returns that reversal (status 'existing').
-- Raises BK008 when nothing was ever posted for the source.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_reverse_source(
    p_source_type TEXT,
    p_source_id TEXT,
    p_reversal_date DATE DEFAULT NULL,
    p_reason TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_intent TEXT DEFAULT 'cancel'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_entry_id BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    PERFORM accounting__assert_app_source_type(p_source_type);
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:' || p_source_type || ':' || p_source_id, 0));
    SELECT id INTO v_entry_id FROM accounting_journal_entries
     WHERE source_type = p_source_type AND source_id = p_source_id
     ORDER BY source_revision DESC LIMIT 1;
    IF v_entry_id IS NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_NOT_REVERSIBLE: nothing is posted for %/%', p_source_type, p_source_id USING ERRCODE = 'BK008';
    END IF;
    RETURN accounting__reverse_entry(v_entry_id, p_reversal_date, p_reason, p_created_by, p_intent);
END;
$$;
