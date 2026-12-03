-- ==========================================
-- Function: accounting_update_settings(lock_until?, clear_lock?, fy_start_month?, updated_by?)
--   p_lock_until     : close the books up to this date (no entry dated on/before it can be posted).
--   p_clear_lock     : true to reopen all periods (lock_until = NULL).
--   p_fy_start_month : only while no journal entry exists (stored fy labels would otherwise be wrong).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_update_settings(
    p_lock_until DATE DEFAULT NULL,
    p_clear_lock BOOLEAN DEFAULT false,
    p_fy_start_month INTEGER DEFAULT NULL,
    p_updated_by TEXT DEFAULT NULL,
    p_default_depreciation_method TEXT DEFAULT NULL,
    p_timezone TEXT DEFAULT NULL
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM accounting_ensure_setup();
    IF p_default_depreciation_method IS NOT NULL THEN
        IF upper(p_default_depreciation_method) NOT IN ('WDV', 'SLM') THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: default depreciation method is WDV or SLM' USING ERRCODE = 'BK006';
        END IF;
        UPDATE accounting_settings SET default_depreciation_method = upper(p_default_depreciation_method) WHERE id = 1;
    END IF;
    IF p_timezone IS NOT NULL THEN
        IF NOT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name = p_timezone) THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: unknown time zone %', p_timezone USING ERRCODE = 'BK006';
        END IF;
        UPDATE accounting_settings SET timezone = p_timezone WHERE id = 1;
    END IF;
    IF p_fy_start_month IS NOT NULL THEN
        IF p_fy_start_month NOT BETWEEN 1 AND 12 THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: fy_start_month must be 1-12' USING ERRCODE = 'BK006';
        END IF;
        IF EXISTS (SELECT 1 FROM accounting_journal_entries)
           AND p_fy_start_month <> (SELECT fy_start_month FROM accounting_settings WHERE id = 1) THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: the financial-year start month cannot change once entries are posted' USING ERRCODE = 'BK006';
        END IF;
        UPDATE accounting_settings SET fy_start_month = p_fy_start_month WHERE id = 1;
    END IF;
    IF p_clear_lock THEN
        UPDATE accounting_settings SET lock_until = NULL WHERE id = 1;
    ELSIF p_lock_until IS NOT NULL THEN
        UPDATE accounting_settings SET lock_until = p_lock_until WHERE id = 1;
    END IF;
    UPDATE accounting_settings SET updated_by = p_updated_by, updated_at = now() WHERE id = 1;
    RETURN accounting_get_settings();
END;
$$;
