-- ==========================================
-- Function: accounting__depreciation_calc(fy_start, fy_end, asset_ids[], period_to?)  (internal)
-- Per-asset depreciation for [greatest(fy_start, first depreciation day), period_to] of one financial year.
-- period_to defaults to fy_end (annual run); a disposal passes its disposal date. Deterministic, so the
-- run can compute the total and then store exactly the same rows.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__depreciation_calc(
    p_fy_start DATE,
    p_fy_end DATE,
    p_asset_ids BIGINT[],
    p_period_to DATE DEFAULT NULL
)
RETURNS TABLE (
    asset_id BIGINT,
    method VARCHAR,
    rate_or_life NUMERIC,
    period_from DATE,
    period_to DATE,
    days_used INTEGER,
    days_in_fy INTEGER,
    opening_book_value NUMERIC,
    depreciation NUMERIC
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT x.id, x.method, x.rol, x.pfrom, x.pto, greatest(x.pto - x.pfrom + 1, 0), p_fy_end - p_fy_start + 1, x.obv,
           CASE WHEN x.pto < x.pfrom THEN 0
                ELSE accounting__asset_depreciation(x.method, x.wdv_rate_pct, x.useful_life_years, x.cost, x.residual_value,
                                               x.obv, x.pfrom, x.pto, p_fy_start, p_fy_end) END
      FROM (
        SELECT a.id, a.method, CASE a.method WHEN 'WDV' THEN a.wdv_rate_pct ELSE a.useful_life_years END AS rol,
               greatest(p_fy_start, accounting__asset_dep_start(a.put_to_use_date, a.opening_as_of)) AS pfrom,
               COALESCE(p_period_to, p_fy_end) AS pto,
               accounting__asset_book_value(a.id, p_fy_start) AS obv,
               a.wdv_rate_pct, a.useful_life_years, a.cost, a.residual_value
          FROM accounting_assets a
         WHERE a.id = ANY (p_asset_ids)
      ) x
     ORDER BY x.id;
END;
$$;
