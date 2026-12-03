-- ==========================================
-- Function: accounting_ensure_setup()
-- Idempotent tenant setup: settings row, default chart of accounts, default asset categories.
-- Every public accounting_* function calls it first, so an existing tenant gets its books on first use (the
-- gateway runs seeders only when a database is registered, never on migrate). Apps may also call it from
-- tenant provisioning. Cheap when already done (one indexed read).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_ensure_setup()
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    c_version CONSTANT INTEGER := 1;
    v_version INTEGER;
    v_accounts INTEGER := 0;
    v_categories INTEGER := 0;
BEGIN
    SELECT setup_version INTO v_version FROM accounting_settings WHERE id = 1;
    IF v_version IS NOT NULL AND v_version >= c_version THEN
        RETURN json_build_object('status', 'ready', 'setup_version', v_version);
    END IF;

    -- one setup at a time per database
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:setup', 0));
    INSERT INTO accounting_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
    SELECT setup_version INTO v_version FROM accounting_settings WHERE id = 1;
    IF v_version >= c_version THEN
        RETURN json_build_object('status', 'ready', 'setup_version', v_version);
    END IF;

    v_accounts := accounting__seed_accounts();
    v_categories := accounting__seed_asset_categories();
    UPDATE accounting_settings SET setup_version = c_version, updated_at = now() WHERE id = 1;

    RETURN json_build_object('status', 'set_up', 'setup_version', c_version,
                             'accounts_added', v_accounts, 'asset_categories_added', v_categories);
END;
$$;
