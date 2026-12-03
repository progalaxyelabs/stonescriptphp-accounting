-- ==========================================
-- Table: accounting_asset_categories  (stonescriptphp-accounting, fixed-asset register)
-- Database: Tenant Database
-- Description: asset categories with their default depreciation rate / useful life.
--   it_wdv_rate_pct   : Income-tax WDV block rate (Income-tax Rules, 2026, Appendix I, see rule 25).
--   useful_life_years : Companies Act, 2013 Schedule II Part C useful life.
-- The default rows (is_system) are inserted by accounting_ensure_setup(); their values and sources are in
-- accounting__seed_asset_categories (each row carries its source reference in source_note). An admin may add
-- categories or change any rate / life with accounting_upsert_asset_category (no hard deletes).
-- ==========================================

CREATE TABLE accounting_asset_categories (
    id BIGSERIAL PRIMARY KEY,
    code VARCHAR(40) NOT NULL UNIQUE,
    name VARCHAR(200) NOT NULL,
    is_depreciable BOOLEAN NOT NULL DEFAULT true,
    it_wdv_rate_pct NUMERIC(5, 2) CHECK (it_wdv_rate_pct > 0 AND it_wdv_rate_pct <= 100),
    useful_life_years NUMERIC(5, 2) CHECK (useful_life_years > 0),
    source_note TEXT,
    is_system BOOLEAN NOT NULL DEFAULT false,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
