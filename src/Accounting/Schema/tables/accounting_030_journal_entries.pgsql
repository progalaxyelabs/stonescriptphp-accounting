-- ==========================================
-- Table: accounting_journal_entries  (stonescriptphp-accounting)
-- Database: Tenant Database
-- Description: one row per voucher (journal entry). IMMUTABLE once inserted: UPDATE / DELETE / TRUNCATE are
--              refused by triggers (accounting__journal_immutable, accounting__guard_no_delete). A correction is a NEW
--              reversal entry (voucher_type 'reversal', reverses_entry_id = the original), never an edit.
-- Audit trail: source_type + source_id (the app document that caused it) + created_by + created_at.
-- Idempotency: UNIQUE (source_type, source_id, source_revision). A source is posted once (revision 1). A repeat
--              post is 'existing' only when posting_hash (date, voucher type and every line) matches; anything else
--              is refused. After an AMEND reversal the corrected document posts as revision 2, ...; after a
--              CANCEL reversal a repeat post is answered 'cancelled' (a late retry never revives a cancelled bill).
-- Balance: sum(debit) = sum(credit) = total_amount, enforced at COMMIT by a deferred constraint trigger
--          (accounting__check_entry_balanced). Lines may only be added in the transaction that created the entry
--          (created_txid, accounting__journal_line_guard).
-- ==========================================

CREATE TABLE accounting_journal_entries (
    id BIGSERIAL PRIMARY KEY,
    entry_date DATE NOT NULL,
    fy_label VARCHAR(9) NOT NULL,
    voucher_type VARCHAR(20) NOT NULL CHECK (voucher_type IN (
        'sale', 'credit_note', 'receipt', 'purchase', 'debit_note', 'payment', 'expense', 'journal',
        'opening', 'depreciation', 'asset_purchase', 'asset_disposal', 'reversal'
    )),
    narration TEXT,
    source_type VARCHAR(50) NOT NULL,
    source_id VARCHAR(100) NOT NULL,
    source_revision INTEGER NOT NULL DEFAULT 1 CHECK (source_revision >= 1),
    reverses_entry_id BIGINT REFERENCES accounting_journal_entries(id),
    reversal_intent VARCHAR(10) CHECK (reversal_intent IN ('cancel', 'amend')),
    total_amount NUMERIC(14, 2) NOT NULL CHECK (total_amount > 0),
    posting_hash TEXT NOT NULL,
    created_by TEXT NOT NULL CHECK (btrim(created_by) <> ''),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_txid BIGINT NOT NULL DEFAULT txid_current(),
    CONSTRAINT accounting_journal_entries_source_uq UNIQUE (source_type, source_id, source_revision),
    CONSTRAINT accounting_journal_entries_reversal_ck CHECK (
        (voucher_type = 'reversal') = (reverses_entry_id IS NOT NULL)
        AND (voucher_type = 'reversal') = (reversal_intent IS NOT NULL)
        AND (voucher_type = 'reversal') = (source_type = 'reversal')
    )
);

CREATE UNIQUE INDEX accounting_journal_entries_reverses_uq ON accounting_journal_entries(reverses_entry_id) WHERE reverses_entry_id IS NOT NULL;
CREATE INDEX idx_accounting_journal_entries_date ON accounting_journal_entries(entry_date, id);
CREATE INDEX idx_accounting_journal_entries_source ON accounting_journal_entries(source_type, source_id);
