-- ==========================================
-- Function: accounting__guard_no_delete  (trigger function + its triggers)
-- Owner rule: no hard deletes anywhere; every record keeps its audit trail. Refuses DELETE (row trigger) and
-- TRUNCATE (statement trigger) on every accounting_* table. SQLSTATE BK003.
-- The triggers are created here (guarded, idempotent) so a tenant built only from the declared files has them.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__guard_no_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'ACCOUNTING_NO_DELETE: % on % is not allowed; books records are never deleted (use a reversal or deactivate)', TG_OP, TG_TABLE_NAME
        USING ERRCODE = 'BK003';
END;
$$;

DO $$
DECLARE
    v_table TEXT;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'accounting_settings', 'accounting_accounts', 'accounting_journal_entries', 'accounting_journal_lines',
        'accounting_asset_categories', 'accounting_assets', 'accounting_depreciation_runs', 'accounting_asset_depreciation'
    ] LOOP
        IF to_regclass(v_table) IS NULL THEN
            CONTINUE;
        END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = v_table || '_no_delete' AND tgrelid = v_table::regclass) THEN
            EXECUTE format('CREATE TRIGGER %I BEFORE DELETE ON %I FOR EACH ROW EXECUTE FUNCTION accounting__guard_no_delete()',
                           v_table || '_no_delete', v_table);
        END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = v_table || '_no_truncate' AND tgrelid = v_table::regclass) THEN
            EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %I FOR EACH STATEMENT EXECUTE FUNCTION accounting__guard_no_delete()',
                           v_table || '_no_truncate', v_table);
        END IF;
    END LOOP;
END $$;
