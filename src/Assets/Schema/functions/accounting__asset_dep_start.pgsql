-- ==========================================
-- Function: accounting__asset_dep_start(put_to_use_date, opening_as_of)  (internal)
-- First day the package depreciates an asset: the put-to-use date, or the day after the opening balance
-- date for an asset brought in with opening accumulated depreciation.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__asset_dep_start(
    p_put_to_use_date DATE,
    p_opening_as_of DATE
)
RETURNS DATE
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    RETURN greatest(p_put_to_use_date, COALESCE(p_opening_as_of + 1, p_put_to_use_date));
END;
$$;
