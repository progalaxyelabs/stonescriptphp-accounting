-- ==========================================
-- Table: accounting_assets  (stonescriptphp-accounting, fixed-asset register)
-- Database: Tenant Database
-- Description: one row per fixed asset. method WDV (written-down value, wdv_rate_pct), SLM (straight line,
--              useful_life_years + residual_value) or NONE (not depreciated, e.g. land).
--   opening_accumulated_depreciation / opening_as_of: an asset that existed before the books started;
--   depreciation is then computed from opening_as_of + 1 day.
-- asset_account_id: the fixed-asset ledger the cost sits in (default the system 'fixed_assets'; a tenant
--   account in group fixed_asset when the purchase was posted there). Disposal credits this account.
-- status: active -> disposed (accounting_dispose_asset) or active -> void (accounting_void_asset: a registration
--   mistake with no depreciation yet; its purchase entry is reversed, the row is kept).
-- Only descriptive fields (name, vendor_name, location, notes) and the one-time disposal / void fields may
-- change after insert (accounting__assets_guard). No hard deletes.
-- ==========================================

CREATE TABLE accounting_assets (
    id BIGSERIAL PRIMARY KEY,
    asset_code VARCHAR(40) NOT NULL UNIQUE,
    name VARCHAR(200) NOT NULL,
    category_id BIGINT NOT NULL REFERENCES accounting_asset_categories(id),
    purchase_date DATE NOT NULL,
    put_to_use_date DATE NOT NULL,
    cost NUMERIC(14, 2) NOT NULL CHECK (cost > 0),
    vendor_name VARCHAR(200),
    location VARCHAR(200),
    notes TEXT,
    method VARCHAR(4) NOT NULL CHECK (method IN ('WDV', 'SLM', 'NONE')),
    wdv_rate_pct NUMERIC(5, 2) CHECK (wdv_rate_pct > 0 AND wdv_rate_pct <= 100),
    useful_life_years NUMERIC(5, 2) CHECK (useful_life_years > 0),
    residual_value NUMERIC(14, 2) NOT NULL DEFAULT 0 CHECK (residual_value >= 0),
    opening_accumulated_depreciation NUMERIC(14, 2) NOT NULL DEFAULT 0 CHECK (opening_accumulated_depreciation >= 0),
    opening_as_of DATE,
    asset_account_id BIGINT NOT NULL REFERENCES accounting_accounts(id),
    status VARCHAR(10) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'disposed', 'void')),
    purchase_entry_id BIGINT REFERENCES accounting_journal_entries(id),
    disposal_date DATE,
    disposal_amount NUMERIC(14, 2) CHECK (disposal_amount >= 0),
    disposal_entry_id BIGINT REFERENCES accounting_journal_entries(id),
    voided_at TIMESTAMPTZ,
    void_reason TEXT,
    void_entry_id BIGINT REFERENCES accounting_journal_entries(id),
    created_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT accounting_assets_dates_ck CHECK (put_to_use_date >= purchase_date),
    CONSTRAINT accounting_assets_method_ck CHECK (
        (method = 'WDV' AND wdv_rate_pct IS NOT NULL)
     OR (method = 'SLM' AND useful_life_years IS NOT NULL)
     OR (method = 'NONE')
    ),
    CONSTRAINT accounting_assets_residual_ck CHECK (residual_value + opening_accumulated_depreciation <= cost),
    CONSTRAINT accounting_assets_opening_ck CHECK (opening_accumulated_depreciation = 0 OR opening_as_of IS NOT NULL),
    CONSTRAINT accounting_assets_disposal_ck CHECK ((status = 'disposed') = (disposal_date IS NOT NULL)),
    CONSTRAINT accounting_assets_void_ck CHECK ((status = 'void') = (voided_at IS NOT NULL))
);

CREATE INDEX idx_accounting_assets_category ON accounting_assets(category_id);
CREATE INDEX idx_accounting_assets_status ON accounting_assets(status);
