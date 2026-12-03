-- ==========================================
-- Function: accounting_void_asset(asset_code, reason, created_by?, reversal_date?)
-- Correct a registration mistake (wrong cost, dates, method, missing opening figures): reverses the asset's
-- purchase entry (if it posted one; intent 'cancel', dated like the purchase unless a date is given) and
-- marks the asset 'void'. The row is kept (no hard deletes); register it again under a new code.
-- Allowed only while the asset has NO counting depreciation (no active run included it): reverse those runs
-- first. A disposed asset cannot be voided. Idempotent: an already-void asset returns status 'existing'.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_void_asset(
    p_asset_code TEXT,
    p_reason TEXT,
    p_created_by TEXT DEFAULT NULL,
    p_reversal_date DATE DEFAULT NULL
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_a accounting_assets%ROWTYPE;
    v_runs TEXT;
    v_rev JSON;
    v_rev_entry BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    IF p_reason IS NULL OR btrim(p_reason) = '' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: a reason is required to void an asset' USING ERRCODE = 'BK006';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:depreciation', 0));
    SELECT * INTO v_a FROM accounting_assets WHERE asset_code = btrim(p_asset_code) FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: no asset %', p_asset_code USING ERRCODE = 'BK006';
    END IF;
    IF v_a.status = 'void' THEN
        RETURN json_build_object('status', 'existing', 'asset_code', v_a.asset_code, 'void_entry_id', v_a.void_entry_id);
    END IF;
    IF v_a.status <> 'active' THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: asset % is %; it cannot be voided', v_a.asset_code, v_a.status USING ERRCODE = 'BK009';
    END IF;
    SELECT string_agg(r.fy_label, ', ' ORDER BY r.fy_start) INTO v_runs
      FROM accounting_asset_depreciation d JOIN accounting_depreciation_runs r ON r.id = d.run_id
     WHERE d.asset_id = v_a.id AND r.reversed_at IS NULL;
    IF v_runs IS NOT NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: asset % is in the depreciation run(s) %; reverse them first', v_a.asset_code, v_runs
            USING ERRCODE = 'BK009';
    END IF;

    IF v_a.purchase_entry_id IS NOT NULL THEN
        v_rev := accounting__reverse_entry(v_a.purchase_entry_id, p_reversal_date, 'Void asset ' || v_a.asset_code || ': ' || p_reason,
                                      p_created_by, 'cancel');
        v_rev_entry := (v_rev->>'entry_id')::BIGINT;
    END IF;
    UPDATE accounting_assets
       SET status = 'void', voided_at = now(), void_reason = p_reason, void_entry_id = v_rev_entry, updated_by = p_created_by
     WHERE id = v_a.id;
    RETURN json_build_object('status', 'voided', 'asset_code', v_a.asset_code, 'void_entry_id', v_rev_entry);
END;
$$;
