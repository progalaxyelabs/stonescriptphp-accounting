-- ==========================================
-- Function: accounting_depreciation_schedule(fy_label)
-- Per-asset depreciation of one financial year (the CA's depreciation chart): counting annual rows of the
-- active run plus the part-year rows of assets disposed in that year.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_depreciation_schedule(
    p_fy_label TEXT
)
RETURNS TABLE (
    asset_code VARCHAR,
    name VARCHAR,
    category_code VARCHAR,
    kind VARCHAR,
    method VARCHAR,
    rate_or_life NUMERIC,
    period_from DATE,
    period_to DATE,
    days_used INTEGER,
    days_in_fy INTEGER,
    opening_book_value NUMERIC,
    depreciation NUMERIC,
    closing_book_value NUMERIC
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    PERFORM accounting_ensure_setup();
    RETURN QUERY
    SELECT a.asset_code, a.name, c.code, d.kind, d.method, d.rate_or_life, d.period_from, d.period_to, d.days_used,
           d.days_in_fy, d.opening_book_value, d.depreciation, d.closing_book_value
      FROM accounting_asset_depreciation d
      JOIN accounting_assets a ON a.id = d.asset_id
      JOIN accounting_asset_categories c ON c.id = a.category_id
      LEFT JOIN accounting_depreciation_runs r ON r.id = d.run_id
     WHERE d.fy_label = p_fy_label AND (d.kind = 'disposal' OR r.reversed_at IS NULL)
     ORDER BY a.asset_code;
END;
$$;
