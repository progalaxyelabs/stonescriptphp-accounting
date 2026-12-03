-- ==========================================
-- Function: accounting_fy_bounds(date or NULL, label or NULL)
-- First and last day of a financial year, by a date inside it OR by its label ('2026-27').
-- Uses the tenant's accounting_settings.fy_start_month (4 = April when not set up yet).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_fy_bounds(
    p_date DATE DEFAULT NULL,
    p_fy_label TEXT DEFAULT NULL
)
RETURNS TABLE (fy_label VARCHAR, fy_start DATE, fy_end DATE)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_m INTEGER;
    v_y INTEGER;
    v_start DATE;
BEGIN
    SELECT s.fy_start_month INTO v_m FROM accounting_settings s WHERE s.id = 1;
    v_m := COALESCE(v_m, 4);

    IF p_fy_label IS NOT NULL THEN
        IF p_fy_label !~ '^[0-9]{4}(-[0-9]{2})?$' THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: financial year label % is not like 2026-27', p_fy_label USING ERRCODE = 'BK006';
        END IF;
        v_y := left(p_fy_label, 4)::INTEGER;
        v_start := make_date(v_y, v_m, 1);
        IF accounting_fy_label(v_start, v_m) <> p_fy_label THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % is not a financial-year label for a year starting in month %', p_fy_label, v_m
                USING ERRCODE = 'BK006';
        END IF;
    ELSE
        v_start := COALESCE(p_date, accounting__today());
        v_y := extract(year FROM v_start)::INTEGER;
        IF extract(month FROM v_start)::INTEGER < v_m THEN
            v_y := v_y - 1;
        END IF;
        v_start := make_date(v_y, v_m, 1);
    END IF;

    fy_label := accounting_fy_label(v_start, v_m);
    fy_start := v_start;
    fy_end := (v_start + interval '1 year')::DATE - 1;
    RETURN NEXT;
END;
$$;
