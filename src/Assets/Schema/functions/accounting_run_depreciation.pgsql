-- ==========================================
-- Function: accounting_run_depreciation(fy_label, created_by?)
-- Year-end depreciation for one financial year ('2026-27'): computes every active depreciable asset's book
-- depreciation for the days it was in use in that year (accounting__asset_depreciation: WDV or SLM, pro rata by
-- days), stores the per-asset detail and posts ONE entry dated the year end:
--   Dr depreciation / Cr accumulated_depreciation  (source 'depreciation_run', '<fy>#<revision>').
-- Rules:
--   * idempotent: an active run for the year is returned as status 'existing';
--   * the year must have ended (fy_end <= today) and must not be locked (BK005);
--   * no active run may exist for a LATER year (BK010) - years are run in order;
--   * every asset already depreciated before this year needs its previous year's run (BK010, no gaps);
--   * assets disposed on or before the year end are skipped (their part year is in the disposal).
-- Returns {"status","run_id","fy_label","revision","entry_id","total_depreciation","assets"}.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_run_depreciation(
    p_fy_label TEXT,
    p_created_by TEXT DEFAULT NULL
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_fy RECORD;
    v_run accounting_depreciation_runs%ROWTYPE;
    v_revision INTEGER;
    v_later TEXT;
    v_ids BIGINT[];
    v_total NUMERIC := 0;
    v_entry_id BIGINT;
    v_run_id BIGINT;
    v_post JSON;
    v_count INTEGER;
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT * INTO v_fy FROM accounting_fy_bounds(NULL, p_fy_label);
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:depreciation', 0));

    SELECT * INTO v_run FROM accounting_depreciation_runs WHERE fy_label = v_fy.fy_label AND reversed_at IS NULL;
    IF FOUND THEN
        RETURN json_build_object('status', 'existing', 'run_id', v_run.id, 'fy_label', v_run.fy_label, 'revision', v_run.revision,
                                 'entry_id', v_run.entry_id, 'total_depreciation', v_run.total_depreciation,
                                 'assets', (SELECT count(*) FROM accounting_asset_depreciation WHERE run_id = v_run.id));
    END IF;
    IF v_fy.fy_end > accounting__today() THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: financial year % ends on %; run its depreciation after the year end', v_fy.fy_label, v_fy.fy_end
            USING ERRCODE = 'BK006';
    END IF;
    SELECT string_agg(fy_label, ', ' ORDER BY fy_start) INTO v_later
      FROM accounting_depreciation_runs WHERE reversed_at IS NULL AND fy_start > v_fy.fy_start;
    IF v_later IS NOT NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_DEPRECIATION_GAP: depreciation is already run for a later year (%); reverse it first', v_later
            USING ERRCODE = 'BK010';
    END IF;

    -- assets in use during this year and not disposed by its end
    v_ids := ARRAY(
        SELECT a.id FROM accounting_assets a
         WHERE a.method <> 'NONE'
           AND a.status <> 'void'
           AND accounting__asset_dep_start(a.put_to_use_date, a.opening_as_of) <= v_fy.fy_end
           AND (a.disposal_date IS NULL OR a.disposal_date > v_fy.fy_end));
    PERFORM accounting__asset_assert_continuity(v_fy.fy_start, v_ids);

    SELECT COALESCE(sum(c.depreciation), 0), count(*) INTO v_total, v_count
      FROM accounting__depreciation_calc(v_fy.fy_start, v_fy.fy_end, v_ids) c;

    v_revision := COALESCE((SELECT max(revision) FROM accounting_depreciation_runs WHERE fy_label = v_fy.fy_label), 0) + 1;
    IF v_total > 0 THEN
        v_post := accounting__post_entry('depreciation', 'depreciation_run', v_fy.fy_label || '#' || v_revision, v_fy.fy_end,
            'Depreciation for financial year ' || v_fy.fy_label,
            jsonb_build_array(jsonb_build_object('account', 'depreciation', 'debit', v_total),
                              jsonb_build_object('account', 'accumulated_depreciation', 'credit', v_total)),
            p_created_by);
        v_entry_id := (v_post->>'entry_id')::BIGINT;
    ELSE
        -- nothing to post, but the lock date still applies to the year being closed
        IF EXISTS (SELECT 1 FROM accounting_settings WHERE id = 1 AND lock_until >= v_fy.fy_end) THEN
            RAISE EXCEPTION 'ACCOUNTING_PERIOD_LOCKED: the books are locked up to %', (SELECT lock_until FROM accounting_settings WHERE id = 1)
                USING ERRCODE = 'BK005';
        END IF;
    END IF;

    INSERT INTO accounting_depreciation_runs (fy_label, fy_start, fy_end, revision, entry_id, total_depreciation, created_by)
    VALUES (v_fy.fy_label, v_fy.fy_start, v_fy.fy_end, v_revision, v_entry_id, v_total, p_created_by)
    RETURNING id INTO v_run_id;

    INSERT INTO accounting_asset_depreciation (asset_id, run_id, kind, fy_label, period_from, period_to, days_used, days_in_fy,
                                          method, rate_or_life, opening_book_value, depreciation, closing_book_value)
    SELECT c.asset_id, v_run_id, 'annual', v_fy.fy_label, c.period_from, c.period_to, c.days_used, c.days_in_fy,
           c.method, c.rate_or_life, c.opening_book_value, c.depreciation, c.opening_book_value - c.depreciation
      FROM accounting__depreciation_calc(v_fy.fy_start, v_fy.fy_end, v_ids) c;

    RETURN json_build_object('status', 'posted', 'run_id', v_run_id, 'fy_label', v_fy.fy_label, 'revision', v_revision,
                             'entry_id', v_entry_id, 'total_depreciation', v_total, 'assets', v_count);
END;
$$;
