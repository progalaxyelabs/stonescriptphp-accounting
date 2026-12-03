-- ==========================================
-- Table: accounting_asset_depreciation  (stonescriptphp-accounting, fixed-asset register)
-- Database: Tenant Database
-- Description: per-asset depreciation detail. kind 'annual' rows belong to a depreciation run (they count
--              only while the run is not reversed); kind 'disposal' rows carry the part-year depreciation
--              up to the disposal date (Companies Act 2013 Schedule II, Part C, Note 2: pro rata up to the
--              date of sale). IMMUTABLE: no update, no delete.
-- ==========================================

CREATE TABLE accounting_asset_depreciation (
    id BIGSERIAL PRIMARY KEY,
    asset_id BIGINT NOT NULL REFERENCES accounting_assets(id),
    run_id BIGINT REFERENCES accounting_depreciation_runs(id),
    kind VARCHAR(10) NOT NULL CHECK (kind IN ('annual', 'disposal')),
    fy_label VARCHAR(9) NOT NULL,
    period_from DATE NOT NULL,
    period_to DATE NOT NULL,
    days_used INTEGER NOT NULL CHECK (days_used >= 0),
    days_in_fy INTEGER NOT NULL CHECK (days_in_fy > 0),
    method VARCHAR(4) NOT NULL,
    rate_or_life NUMERIC(5, 2),
    opening_book_value NUMERIC(14, 2) NOT NULL,
    depreciation NUMERIC(14, 2) NOT NULL CHECK (depreciation >= 0),
    closing_book_value NUMERIC(14, 2) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT accounting_asset_depreciation_kind_ck CHECK ((kind = 'annual') = (run_id IS NOT NULL)),
    CONSTRAINT accounting_asset_depreciation_run_asset_uq UNIQUE (run_id, asset_id)
);

CREATE INDEX idx_accounting_asset_depreciation_asset ON accounting_asset_depreciation(asset_id, period_to);
