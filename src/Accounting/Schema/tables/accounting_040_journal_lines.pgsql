-- ==========================================
-- Table: accounting_journal_lines  (stonescriptphp-accounting)
-- Database: Tenant Database
-- Description: the debit / credit lines of a journal entry. Exactly one of debit / credit is > 0 per line.
--              IMMUTABLE (accounting__journal_immutable). Party columns carry the customer / supplier for the
--              debtors / creditors sub-ledger (accounting_party_balances).
-- ==========================================

CREATE TABLE accounting_journal_lines (
    id BIGSERIAL PRIMARY KEY,
    entry_id BIGINT NOT NULL REFERENCES accounting_journal_entries(id),
    line_no SMALLINT NOT NULL CHECK (line_no >= 1),
    account_id BIGINT NOT NULL REFERENCES accounting_accounts(id),
    debit NUMERIC(14, 2) NOT NULL DEFAULT 0,
    credit NUMERIC(14, 2) NOT NULL DEFAULT 0,
    party_type VARCHAR(30),
    party_id VARCHAR(100),
    party_name VARCHAR(200),
    narration TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT accounting_journal_lines_entry_line_uq UNIQUE (entry_id, line_no),
    CONSTRAINT accounting_journal_lines_amount_ck CHECK (debit >= 0 AND credit >= 0 AND ((debit > 0) <> (credit > 0)))
);

CREATE INDEX idx_accounting_journal_lines_account ON accounting_journal_lines(account_id, entry_id);
CREATE INDEX idx_accounting_journal_lines_party ON accounting_journal_lines(party_type, party_id);
