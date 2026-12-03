-- ==========================================
-- Table: accounting_depreciation_runs  (stonescriptphp-accounting, fixed-asset register)
-- Database: Tenant Database
-- Description: one depreciation run per financial year (fy_label, e.g. '2026-27'). It posts ONE journal entry
--              (Dr Depreciation / Cr Accumulated depreciation, dated fy_end). A run is undone only by
--              accounting_reverse_depreciation_run, which posts a reversal entry and stamps reversed_at; the FY may
--              then be run again (revision 2, ...). Only the reversal columns may change (accounting__runs_guard).
-- ==========================================

CREATE TABLE accounting_depreciation_runs (
    id BIGSERIAL PRIMARY KEY,
    fy_label VARCHAR(9) NOT NULL,
    fy_start DATE NOT NULL,
    fy_end DATE NOT NULL,
    revision INTEGER NOT NULL DEFAULT 1 CHECK (revision >= 1),
    entry_id BIGINT REFERENCES accounting_journal_entries(id),
    total_depreciation NUMERIC(14, 2) NOT NULL DEFAULT 0 CHECK (total_depreciation >= 0),
    created_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    reversed_at TIMESTAMPTZ,
    reversed_by TEXT,
    reversal_entry_id BIGINT REFERENCES accounting_journal_entries(id),
    reversal_reason TEXT,
    CONSTRAINT accounting_depreciation_runs_fy_rev_uq UNIQUE (fy_label, revision),
    CONSTRAINT accounting_depreciation_runs_dates_ck CHECK (fy_end > fy_start)
);

CREATE UNIQUE INDEX accounting_depreciation_runs_active_uq ON accounting_depreciation_runs(fy_label) WHERE reversed_at IS NULL;
