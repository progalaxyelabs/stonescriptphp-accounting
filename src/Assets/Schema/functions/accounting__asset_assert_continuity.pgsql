-- ==========================================
-- Function: accounting__asset_assert_continuity(fy_start, asset_ids[])  (internal)
-- Depreciation must be computed year after year with no gap: an asset that was already being depreciated
-- before fy_start must have a counting annual row for the financial year that ended the day before.
-- Raises BK010 naming every asset that is missing its previous year.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__asset_assert_continuity(
    p_fy_start DATE,
    p_asset_ids BIGINT[]
)
RETURNS VOID
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_missing TEXT;
BEGIN
    SELECT string_agg(a.asset_code, ', ' ORDER BY a.asset_code) INTO v_missing
      FROM accounting_assets a
     WHERE a.id = ANY (p_asset_ids)
       AND a.method <> 'NONE'
       AND accounting__asset_dep_start(a.put_to_use_date, a.opening_as_of) < p_fy_start
       AND NOT EXISTS (
           SELECT 1 FROM accounting_asset_depreciation d JOIN accounting_depreciation_runs r ON r.id = d.run_id
            WHERE d.asset_id = a.id AND d.kind = 'annual' AND r.reversed_at IS NULL AND d.period_to = p_fy_start - 1);
    IF v_missing IS NOT NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_DEPRECIATION_GAP: run depreciation for the financial year ending % first (assets: %)', p_fy_start - 1, v_missing
            USING ERRCODE = 'BK010';
    END IF;
END;
$$;
