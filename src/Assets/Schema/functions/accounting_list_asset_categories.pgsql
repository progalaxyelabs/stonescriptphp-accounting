-- ==========================================
-- Function: accounting_list_asset_categories(include_inactive?)
-- The rates table: each category's Income-tax WDV rate, Companies Act useful life and source reference.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_list_asset_categories(
    p_include_inactive BOOLEAN DEFAULT false
)
RETURNS TABLE (
    id BIGINT,
    code VARCHAR,
    name VARCHAR,
    is_depreciable BOOLEAN,
    it_wdv_rate_pct NUMERIC,
    useful_life_years NUMERIC,
    source_note TEXT,
    is_system BOOLEAN,
    is_active BOOLEAN
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    PERFORM accounting_ensure_setup();
    RETURN QUERY
    SELECT c.id, c.code, c.name, c.is_depreciable, c.it_wdv_rate_pct, c.useful_life_years, c.source_note, c.is_system, c.is_active
      FROM accounting_asset_categories c
     WHERE p_include_inactive OR c.is_active
     ORDER BY c.name;
END;
$$;
