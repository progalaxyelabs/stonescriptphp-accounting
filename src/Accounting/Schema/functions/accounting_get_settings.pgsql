-- ==========================================
-- Function: accounting_get_settings()
-- The tenant's book-keeping settings plus the current financial year.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_get_settings()
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_s accounting_settings%ROWTYPE;
    v_fy RECORD;
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT * INTO v_s FROM accounting_settings WHERE id = 1;
    SELECT * INTO v_fy FROM accounting_fy_bounds(accounting__today());
    RETURN json_build_object('fy_start_month', v_s.fy_start_month, 'lock_until', v_s.lock_until,
                             'currency', v_s.currency, 'setup_version', v_s.setup_version,
                             'timezone', v_s.timezone, 'default_depreciation_method', v_s.default_depreciation_method,
                             'today', accounting__today(),
                             'current_fy_label', v_fy.fy_label, 'current_fy_start', v_fy.fy_start,
                             'current_fy_end', v_fy.fy_end);
END;
$$;
