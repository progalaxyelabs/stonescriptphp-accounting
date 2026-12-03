-- ==========================================
-- Function: accounting_fy_label(date [, start_month])
-- Financial-year label of a date. Start month 4 (default, Indian FY April - March): 2026-05-10 -> '2026-27',
-- 2027-03-31 -> '2026-27'. Start month 1 (calendar year): '2026'. NULL start month = the tenant's setting
-- (accounting_settings.fy_start_month, 4 when not set up yet).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_fy_label(
    p_date DATE,
    p_start_month INTEGER DEFAULT NULL
)
RETURNS VARCHAR
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_m INTEGER := p_start_month;
    v_y INTEGER;
BEGIN
    IF p_date IS NULL THEN
        RETURN NULL;
    END IF;
    IF v_m IS NULL THEN
        SELECT fy_start_month INTO v_m FROM accounting_settings WHERE id = 1;
        v_m := COALESCE(v_m, 4);
    END IF;
    v_y := extract(year FROM p_date)::INTEGER;
    IF extract(month FROM p_date)::INTEGER < v_m THEN
        v_y := v_y - 1;
    END IF;
    IF v_m = 1 THEN
        RETURN v_y::TEXT;
    END IF;
    RETURN v_y::TEXT || '-' || lpad(((v_y + 1) % 100)::TEXT, 2, '0');
END;
$$;
