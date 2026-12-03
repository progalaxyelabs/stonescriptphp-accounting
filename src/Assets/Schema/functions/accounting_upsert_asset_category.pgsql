-- ==========================================
-- Function: accounting_upsert_asset_category(code, name, ...)
-- Admin entry for the rates table: add a category, or change a category's name / rate / life / activity
-- (system categories included - e.g. when the Income-tax Rules change a rate). A change applies to assets
-- registered AFTER it; each asset keeps the rate / life copied at registration.
-- p_source_note: say where the new value comes from (rule, notification, date).
-- On update a NULL rate / life keeps the stored value; pass p_clear_rate / p_clear_life to remove one.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_upsert_asset_category(
    p_code TEXT,
    p_name TEXT,
    p_is_depreciable BOOLEAN DEFAULT true,
    p_it_wdv_rate_pct NUMERIC DEFAULT NULL,
    p_useful_life_years NUMERIC DEFAULT NULL,
    p_source_note TEXT DEFAULT NULL,
    p_is_active BOOLEAN DEFAULT true,
    p_updated_by TEXT DEFAULT NULL,
    p_clear_rate BOOLEAN DEFAULT false,
    p_clear_life BOOLEAN DEFAULT false
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_id BIGINT;
    v_status TEXT;
BEGIN
    PERFORM accounting_ensure_setup();
    IF p_code IS NULL OR btrim(p_code) = '' OR p_name IS NULL OR btrim(p_name) = '' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: category code and name are required' USING ERRCODE = 'BK006';
    END IF;
    IF p_it_wdv_rate_pct IS NOT NULL AND (p_it_wdv_rate_pct <= 0 OR p_it_wdv_rate_pct > 100) THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: WDV rate must be above 0 and at most 100 percent' USING ERRCODE = 'BK006';
    END IF;
    IF p_useful_life_years IS NOT NULL AND p_useful_life_years <= 0 THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: useful life must be above 0 years' USING ERRCODE = 'BK006';
    END IF;

    SELECT id INTO v_id FROM accounting_asset_categories WHERE code = btrim(p_code);
    IF v_id IS NULL THEN
        INSERT INTO accounting_asset_categories (code, name, is_depreciable, it_wdv_rate_pct, useful_life_years, source_note,
                                            is_active, created_by, updated_by)
        VALUES (btrim(p_code), btrim(p_name), COALESCE(p_is_depreciable, true), p_it_wdv_rate_pct, p_useful_life_years,
                p_source_note, COALESCE(p_is_active, true), p_updated_by, p_updated_by)
        RETURNING id INTO v_id;
        v_status := 'created';
    ELSE
        UPDATE accounting_asset_categories
           SET name = btrim(p_name), is_depreciable = COALESCE(p_is_depreciable, is_depreciable),
               it_wdv_rate_pct = CASE WHEN p_clear_rate THEN NULL ELSE COALESCE(p_it_wdv_rate_pct, it_wdv_rate_pct) END,
               useful_life_years = CASE WHEN p_clear_life THEN NULL ELSE COALESCE(p_useful_life_years, useful_life_years) END,
               source_note = COALESCE(p_source_note, source_note), is_active = COALESCE(p_is_active, is_active),
               updated_by = p_updated_by, updated_at = now()
         WHERE id = v_id;
        v_status := 'updated';
    END IF;
    RETURN json_build_object('status', v_status, 'id', v_id, 'code', btrim(p_code));
END;
$$;
