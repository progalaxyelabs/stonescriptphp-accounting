-- ==========================================
-- Table: accounting_settings  (stonescriptphp-accounting)
-- Database: Tenant Database (one row per tenant DB)
-- Description: book-keeping settings. fy_start_month 4 = Indian financial year (April - March).
--              lock_until: entries dated on or before this date are refused (the books are closed for the CA).
--              setup_version: the default chart of accounts / asset categories version applied by accounting_ensure_setup().
--              timezone: "today" for the books (default dates, report periods) is computed in this zone, never in
--                        the database server's zone (a UTC server would date 00:00-05:30 IST work on the wrong day).
--              default_depreciation_method: WDV (Income-tax rate, the simplified method many non-company
--                        businesses use) or SLM (Companies Act Schedule II useful life; companies should choose SLM).
-- No hard deletes: a trigger refuses DELETE and TRUNCATE (accounting__guard_no_delete).
-- ==========================================

CREATE TABLE accounting_settings (
    id SMALLINT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    fy_start_month SMALLINT NOT NULL DEFAULT 4 CHECK (fy_start_month BETWEEN 1 AND 12),
    lock_until DATE,
    currency CHAR(3) NOT NULL DEFAULT 'INR',
    timezone TEXT NOT NULL DEFAULT 'Asia/Kolkata',
    default_depreciation_method VARCHAR(4) NOT NULL DEFAULT 'WDV' CHECK (default_depreciation_method IN ('WDV', 'SLM')),
    setup_version INTEGER NOT NULL DEFAULT 0,
    updated_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
