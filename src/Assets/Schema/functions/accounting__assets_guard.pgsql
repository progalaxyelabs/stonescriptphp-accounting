-- ==========================================
-- Function: accounting__assets_guard  (trigger function + its trigger)
-- BEFORE UPDATE on accounting_assets. The money / date / method fields are fixed once the asset is registered
-- (they drive posted depreciation). Allowed changes:
--   * descriptive: name, vendor_name, location, notes, updated_by, updated_at;
--   * the one-time disposal: status active -> disposed with disposal_date, disposal_amount, disposal_entry_id;
--   * the one-time void (registration mistake): status active -> void with voided_at, void_reason, void_entry_id.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__assets_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.asset_code IS DISTINCT FROM OLD.asset_code
       OR NEW.category_id IS DISTINCT FROM OLD.category_id
       OR NEW.purchase_date IS DISTINCT FROM OLD.purchase_date
       OR NEW.put_to_use_date IS DISTINCT FROM OLD.put_to_use_date
       OR NEW.cost IS DISTINCT FROM OLD.cost
       OR NEW.method IS DISTINCT FROM OLD.method
       OR NEW.wdv_rate_pct IS DISTINCT FROM OLD.wdv_rate_pct
       OR NEW.useful_life_years IS DISTINCT FROM OLD.useful_life_years
       OR NEW.residual_value IS DISTINCT FROM OLD.residual_value
       OR NEW.opening_accumulated_depreciation IS DISTINCT FROM OLD.opening_accumulated_depreciation
       OR NEW.opening_as_of IS DISTINCT FROM OLD.opening_as_of
       OR NEW.purchase_entry_id IS DISTINCT FROM OLD.purchase_entry_id
       OR NEW.asset_account_id IS DISTINCT FROM OLD.asset_account_id
       OR NEW.created_by IS DISTINCT FROM OLD.created_by
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: cost, dates, method and rates of asset % cannot change after registration', OLD.asset_code
            USING ERRCODE = 'BK009';
    END IF;

    IF OLD.status <> 'active' AND (NEW.status IS DISTINCT FROM OLD.status
                                   OR NEW.disposal_date IS DISTINCT FROM OLD.disposal_date
                                   OR NEW.disposal_amount IS DISTINCT FROM OLD.disposal_amount
                                   OR NEW.disposal_entry_id IS DISTINCT FROM OLD.disposal_entry_id
                                   OR NEW.voided_at IS DISTINCT FROM OLD.voided_at
                                   OR NEW.void_reason IS DISTINCT FROM OLD.void_reason
                                   OR NEW.void_entry_id IS DISTINCT FROM OLD.void_entry_id) THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: asset % is already %', OLD.asset_code, OLD.status
            USING ERRCODE = 'BK009';
    END IF;
    IF OLD.status = 'active' AND NEW.status = 'active'
       AND (NEW.disposal_date IS NOT NULL OR NEW.disposal_amount IS NOT NULL OR NEW.disposal_entry_id IS NOT NULL
            OR NEW.voided_at IS NOT NULL OR NEW.void_reason IS NOT NULL OR NEW.void_entry_id IS NOT NULL) THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: disposal / void fields of asset % are set only by accounting_dispose_asset / accounting_void_asset', OLD.asset_code
            USING ERRCODE = 'BK009';
    END IF;
    IF OLD.status = 'active' AND NEW.status = 'disposed'
       AND (NEW.voided_at IS NOT NULL OR NEW.void_reason IS NOT NULL OR NEW.void_entry_id IS NOT NULL) THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: a disposal does not void asset %', OLD.asset_code USING ERRCODE = 'BK009';
    END IF;
    IF OLD.status = 'active' AND NEW.status = 'void'
       AND (NEW.disposal_date IS NOT NULL OR NEW.disposal_amount IS NOT NULL OR NEW.disposal_entry_id IS NOT NULL) THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: a void asset % has no disposal', OLD.asset_code USING ERRCODE = 'BK009';
    END IF;

    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('accounting_assets') IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'accounting_assets_guard' AND tgrelid = 'accounting_assets'::regclass) THEN
        CREATE TRIGGER accounting_assets_guard
            BEFORE UPDATE ON accounting_assets
            FOR EACH ROW EXECUTE FUNCTION accounting__assets_guard();
    END IF;
END $$;
