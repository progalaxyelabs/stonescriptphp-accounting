-- ==========================================
-- Function: accounting__asset_book_value(asset_id, before_date)  (internal)
-- Book value of an asset at the START of before_date: cost - opening accumulated depreciation - every
-- counting depreciation row that ends before that date. A row counts when it is a disposal row, or an
-- annual row whose run is not reversed.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__asset_book_value(
    p_asset_id BIGINT,
    p_before DATE
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_value NUMERIC;
BEGIN
    SELECT a.cost - a.opening_accumulated_depreciation
           - COALESCE((SELECT sum(d.depreciation)
                         FROM accounting_asset_depreciation d
                         LEFT JOIN accounting_depreciation_runs r ON r.id = d.run_id
                        WHERE d.asset_id = a.id AND d.period_to < p_before
                          AND (d.kind = 'disposal' OR r.reversed_at IS NULL)), 0)
      INTO v_value
      FROM accounting_assets a WHERE a.id = p_asset_id;
    RETURN v_value;
END;
$$;
