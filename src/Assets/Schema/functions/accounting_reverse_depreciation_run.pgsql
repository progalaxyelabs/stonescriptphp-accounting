-- ==========================================
-- Function: accounting_reverse_depreciation_run(fy_label, reason?, reversal_date?, created_by?)
-- Undo a year's depreciation run (e.g. an asset was missed or a rate was wrong): posts the reversal of its
-- journal entry and stamps the run reversed; its per-asset rows stop counting. The year can then be run
-- again (revision 2). Refused (BK010) while a later year's run is active, or when an asset of this run was
-- disposed after the year (its disposal used these figures).
-- Idempotent: with no active run for the year, returns the latest reversed run as status 'existing'.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_reverse_depreciation_run(
    p_fy_label TEXT,
    p_reason TEXT DEFAULT NULL,
    p_reversal_date DATE DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_run accounting_depreciation_runs%ROWTYPE;
    v_later TEXT;
    v_disposed TEXT;
    v_rev JSON;
    v_rev_entry BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:depreciation', 0));
    SELECT * INTO v_run FROM accounting_depreciation_runs WHERE fy_label = p_fy_label AND reversed_at IS NULL;
    IF NOT FOUND THEN
        SELECT * INTO v_run FROM accounting_depreciation_runs WHERE fy_label = p_fy_label ORDER BY revision DESC LIMIT 1;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'ACCOUNTING_NOT_REVERSIBLE: no depreciation run for %', p_fy_label USING ERRCODE = 'BK008';
        END IF;
        RETURN json_build_object('status', 'existing', 'run_id', v_run.id, 'fy_label', v_run.fy_label,
                                 'reversal_entry_id', v_run.reversal_entry_id);
    END IF;

    SELECT string_agg(fy_label, ', ' ORDER BY fy_start) INTO v_later
      FROM accounting_depreciation_runs WHERE reversed_at IS NULL AND fy_start > v_run.fy_start;
    IF v_later IS NOT NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_DEPRECIATION_GAP: reverse the later run(s) first: %', v_later USING ERRCODE = 'BK010';
    END IF;
    SELECT string_agg(a.asset_code, ', ' ORDER BY a.asset_code) INTO v_disposed
      FROM accounting_asset_depreciation d JOIN accounting_assets a ON a.id = d.asset_id
     WHERE d.run_id = v_run.id AND a.status = 'disposed' AND a.disposal_date > v_run.fy_end;
    IF v_disposed IS NOT NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_DEPRECIATION_GAP: assets of this run were disposed later using its figures (%); this run cannot be reversed', v_disposed
            USING ERRCODE = 'BK010';
    END IF;

    IF v_run.entry_id IS NOT NULL THEN
        -- dated the run's own year end by default, so the year's depreciation is simply undone in that year
        v_rev := accounting__reverse_entry(v_run.entry_id, p_reversal_date,
                                      COALESCE(p_reason, 'Reversal of depreciation for ' || v_run.fy_label), p_created_by, 'amend');
        v_rev_entry := (v_rev->>'entry_id')::BIGINT;
    END IF;
    UPDATE accounting_depreciation_runs
       SET reversed_at = now(), reversed_by = p_created_by, reversal_entry_id = v_rev_entry, reversal_reason = p_reason
     WHERE id = v_run.id;
    RETURN json_build_object('status', 'reversed', 'run_id', v_run.id, 'fy_label', v_run.fy_label,
                             'reversal_entry_id', v_rev_entry);
END;
$$;
