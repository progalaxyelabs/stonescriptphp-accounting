-- ==========================================
-- Function: accounting__period(from?, to?)  (internal)
-- Report period defaults: to = today, from = first day of the financial year that contains "to".
-- Raises BK006 when from > to.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__period(
    p_from DATE,
    p_to DATE
)
RETURNS TABLE (period_from DATE, period_to DATE)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    period_to := COALESCE(p_to, accounting__today());
    period_from := COALESCE(p_from, (SELECT b.fy_start FROM accounting_fy_bounds(period_to) b));
    IF period_from > period_to THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: period from % is after to %', period_from, period_to USING ERRCODE = 'BK006';
    END IF;
    RETURN NEXT;
END;
$$;
