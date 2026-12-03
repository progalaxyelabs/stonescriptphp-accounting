-- ==========================================
-- Function: accounting_asset_register(as_of?, include_disposed?)
-- The fixed-asset register as on a date (default today): each asset with cost, method, rate / life,
-- accumulated depreciation (opening + every counting row ending on or before as_of) and book value.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_asset_register(
    p_as_of DATE DEFAULT NULL,
    p_include_disposed BOOLEAN DEFAULT true
)
RETURNS TABLE (
    asset_id BIGINT,
    asset_code VARCHAR,
    name VARCHAR,
    category_code VARCHAR,
    category_name VARCHAR,
    purchase_date DATE,
    put_to_use_date DATE,
    cost NUMERIC,
    method VARCHAR,
    wdv_rate_pct NUMERIC,
    useful_life_years NUMERIC,
    residual_value NUMERIC,
    accumulated_depreciation NUMERIC,
    book_value NUMERIC,
    status VARCHAR,
    disposal_date DATE,
    disposal_amount NUMERIC,
    vendor_name VARCHAR,
    location VARCHAR
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_as_of DATE := COALESCE(p_as_of, accounting__today());
BEGIN
    PERFORM accounting_ensure_setup();
    RETURN QUERY
    SELECT a.id, a.asset_code, a.name, c.code, c.name, a.purchase_date, a.put_to_use_date, a.cost, a.method,
           a.wdv_rate_pct, a.useful_life_years, a.residual_value,
           a.cost - accounting__asset_book_value(a.id, v_as_of + 1),
           CASE WHEN a.disposal_date IS NOT NULL AND a.disposal_date <= v_as_of THEN 0
                ELSE accounting__asset_book_value(a.id, v_as_of + 1) END,
           CASE WHEN a.disposal_date IS NOT NULL AND a.disposal_date <= v_as_of THEN 'disposed' ELSE 'active' END::VARCHAR,
           CASE WHEN a.disposal_date <= v_as_of THEN a.disposal_date END,
           CASE WHEN a.disposal_date <= v_as_of THEN a.disposal_amount END,
           a.vendor_name, a.location
      FROM accounting_assets a JOIN accounting_asset_categories c ON c.id = a.category_id
     WHERE a.purchase_date <= v_as_of
       AND a.status <> 'void'
       AND (p_include_disposed OR a.disposal_date IS NULL OR a.disposal_date > v_as_of)
     ORDER BY a.asset_code;
END;
$$;
