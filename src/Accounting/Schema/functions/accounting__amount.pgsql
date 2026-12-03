-- ==========================================
-- Function: accounting__amount(text, label)
-- Parses an amount from a caller's JSON value: NULL / '' -> 0; anything that is not a finite decimal with at
-- most 2 decimals (e.g. 'abc', 'NaN', 'Infinity', '1e3x', 10.005) raises BK006 naming the field, instead of a
-- raw cast error. Negative values are returned as-is; callers decide whether they are allowed.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__amount(
    p_value TEXT,
    p_label TEXT
)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v NUMERIC;
BEGIN
    IF p_value IS NULL OR btrim(p_value) = '' THEN
        RETURN 0;
    END IF;
    IF btrim(p_value) !~ '^-?[0-9]+(\.[0-9]+)?$' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % is not an amount: %', p_label, left(p_value, 40) USING ERRCODE = 'BK006';
    END IF;
    v := btrim(p_value)::NUMERIC;
    IF v <> round(v, 2) THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % carries more than 2 decimals: %', p_label, v USING ERRCODE = 'BK006';
    END IF;
    IF abs(v) >= 1000000000000 THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % is too large for numeric(14,2): %', p_label, v USING ERRCODE = 'BK006';
    END IF;
    RETURN v;
END;
$$;
