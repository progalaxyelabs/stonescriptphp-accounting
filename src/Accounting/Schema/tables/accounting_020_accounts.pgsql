-- ==========================================
-- Table: accounting_accounts  (stonescriptphp-accounting)
-- Database: Tenant Database
-- Description: chart of accounts (ledgers). The default Indian small-business template is inserted by
--              accounting_ensure_setup() (system accounts, system_key NOT NULL). A tenant may add its own
--              accounts (accounting_create_account). System accounts cannot be deleted, deactivated, retyped or
--              re-keyed (accounting__accounts_guard). No account is ever hard-deleted (accounting__guard_no_delete).
-- account_type / account_group pairs:
--   asset     : cash, bank, debtors, current_asset, tax_asset, fixed_asset, investment
--   liability : creditors, current_liability, tax_liability, loan, provision
--   equity    : capital, reserves
--   income    : direct_income, indirect_income
--   expense   : direct_expense, indirect_expense
-- ==========================================

CREATE TABLE accounting_accounts (
    id BIGSERIAL PRIMARY KEY,
    code VARCHAR(20) NOT NULL UNIQUE,
    name VARCHAR(150) NOT NULL,
    account_type VARCHAR(10) NOT NULL CHECK (account_type IN ('asset', 'liability', 'equity', 'income', 'expense')),
    account_group VARCHAR(20) NOT NULL,
    parent_id BIGINT REFERENCES accounting_accounts(id),
    system_key VARCHAR(50) UNIQUE,
    is_system BOOLEAN NOT NULL DEFAULT false,
    is_active BOOLEAN NOT NULL DEFAULT true,
    bank_name VARCHAR(150),
    bank_account_last4 VARCHAR(4),
    bank_ifsc VARCHAR(11),
    description TEXT,
    created_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT accounting_accounts_system_key_ck CHECK (is_system = (system_key IS NOT NULL)),
    CONSTRAINT accounting_accounts_group_ck CHECK (
        (account_type = 'asset'     AND account_group IN ('cash', 'bank', 'debtors', 'current_asset', 'tax_asset', 'fixed_asset', 'investment'))
     OR (account_type = 'liability' AND account_group IN ('creditors', 'current_liability', 'tax_liability', 'loan', 'provision'))
     OR (account_type = 'equity'    AND account_group IN ('capital', 'reserves'))
     OR (account_type = 'income'    AND account_group IN ('direct_income', 'indirect_income'))
     OR (account_type = 'expense'   AND account_group IN ('direct_expense', 'indirect_expense'))
    )
);

CREATE INDEX idx_accounting_accounts_group ON accounting_accounts(account_group);
CREATE INDEX idx_accounting_accounts_parent ON accounting_accounts(parent_id);
