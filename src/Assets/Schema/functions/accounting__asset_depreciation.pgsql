-- ==========================================
-- Function: accounting__asset_depreciation(method, rate, life, cost, residual, opening_book_value, from, to, fy_start, fy_end)
-- (internal) Book depreciation of one asset for the days [from, to] of one financial year.
--   WDV : opening_book_value x rate% x days_used / days_in_fy
--   SLM : (cost - residual) / useful_life x days_used / days_in_fy
-- Pro rata by days follows Companies Act 2013 Schedule II, Part C, Note 2 (pro rata from the date of
-- addition / up to the date of sale). Rounded to paise; never takes the book value below the residual
-- value. NONE -> 0.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__asset_depreciation(
    p_method TEXT,
    p_wdv_rate_pct NUMERIC,
    p_useful_life_years NUMERIC,
    p_cost NUMERIC,
    p_residual_value NUMERIC,
    p_opening_book_value NUMERIC,
    p_from DATE,
    p_to DATE,
    p_fy_start DATE,
    p_fy_end DATE
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_days_used INTEGER := p_to - p_from + 1;
    v_days_fy INTEGER := p_fy_end - p_fy_start + 1;
    v_dep NUMERIC;
BEGIN
    IF p_method = 'NONE' OR v_days_used <= 0 OR p_opening_book_value <= p_residual_value THEN
        RETURN 0;
    END IF;
    IF p_method = 'WDV' THEN
        v_dep := round(p_opening_book_value * p_wdv_rate_pct / 100 * v_days_used / v_days_fy, 2);
    ELSIF p_method = 'SLM' THEN
        v_dep := round((p_cost - p_residual_value) / p_useful_life_years * v_days_used / v_days_fy, 2);
    ELSE
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: unknown depreciation method %', p_method USING ERRCODE = 'BK006';
    END IF;
    RETURN least(v_dep, p_opening_book_value - p_residual_value);
END;
$$;
