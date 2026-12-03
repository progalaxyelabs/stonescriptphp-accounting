-- ==========================================
-- Function: accounting_reverse_entry(entry_id, reversal_date?, reason?, created_by?, intent?)
-- The ONLY way to correct a posted entry: posts its mirror image (see accounting__reverse_entry; the date
-- defaults to the original entry's date; intent 'cancel' (default) or 'amend'). Entries that belong to the
-- fixed-asset register (depreciation runs, asset purchase, asset disposal) are refused here because the
-- register would no longer match the books: use accounting_reverse_depreciation_run / accounting_void_asset.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_reverse_entry(
    p_entry_id BIGINT,
    p_reversal_date DATE DEFAULT NULL,
    p_reason TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_intent TEXT DEFAULT 'cancel'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_source_type TEXT;
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT source_type INTO v_source_type FROM accounting_journal_entries WHERE id = p_entry_id;
    IF v_source_type IN ('depreciation_run', 'asset_purchase', 'asset_disposal') THEN
        RAISE EXCEPTION 'ACCOUNTING_NOT_REVERSIBLE: entry % belongs to the fixed-asset register (%); use accounting_reverse_depreciation_run or accounting_void_asset',
                        p_entry_id, v_source_type
            USING ERRCODE = 'BK008';
    END IF;
    RETURN accounting__reverse_entry(p_entry_id, p_reversal_date, p_reason, p_created_by, p_intent);
END;
$$;
