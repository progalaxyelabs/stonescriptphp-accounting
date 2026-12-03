# Changelog

## 0.1.0 (2026-11-25)

First release. This package was developed under an earlier working name and was never published under it. Everything is named `accounting` (package `progalaxyelabs/stonescriptphp-accounting`, namespace `StoneScriptAccounting`, `accounting_*` tables and functions, `ACCOUNTING_*` error text).

### Accounting

- **Chart of accounts.** Default Indian small-business template of 57 system accounts:
  - cash, bank, debtors, creditors, sales, purchases and common expense heads;
  - Output and Input CGST, SGST, IGST and cess;
  - RCM payable and TDS.

  Tenants can add their own accounts. System accounts are protected.
- **Journal.** Balanced entries only, enforced by a deferred constraint trigger at COMMIT.
  - Entries are immutable: a correction is a reversal entry, with intent `cancel` or `amend`.
  - Each entry keeps its audit trail: source, revision, a required `created_by`, `created_at` and a content fingerprint.
  - A BEFORE INSERT guard forces the transaction id and FY label, and enforces the period lock on every write path.
  - No table allows a hard delete.
- **Posting functions.** All are idempotent on (source_type, source_id), compared by content fingerprint:
  - `accounting_post_sale_invoice`, `accounting_post_sale_credit_note`;
  - `accounting_post_purchase_bill` (with RCM lines), `accounting_post_purchase_return`;
  - `accounting_post_expense`, `accounting_post_receipt`, `accounting_post_payment`, `accounting_post_journal`.

  A cancelled document is never revived by a late retry. Supporting functions:
  - `accounting_reverse_entry` and `accounting_reverse_source`, whose reversals default to the original date;
  - a period lock;
  - a tenant time zone for "today" (default Asia/Kolkata);
  - Indian financial-year handling.
- **Reports:**
  - account ledger (income and expense ledgers reset each financial year), cash book, bank book, day book;
  - trial balance, profit and loss, balance sheet;
  - party balances and the chart of accounts with balances.

### Fixed assets

- **Register.** Assets use WDV or SLM depreciation, pro rata by days (Companies Act 2013, Schedule II, Part C, Note 2), with a tenant default method.
  - An asset can sit in its own ledger account.
  - Opening assets are supported, and must be posted.
  - A registration mistake can be voided.
- **Depreciation runs.** One run per financial year, in year order, and each run is reversible. A reversal is dated the run's own year end.
- **Disposal.** A disposal books part-year depreciation, then the gain or loss, and the GST on the sale.
- **Default categories.** There are 24, with rates from Income-tax Rules 2026 Appendix I and useful lives from Companies Act 2013 Schedule II, read from the official sources on 2026-11-25.

### Tooling

- `bin/accounting-stage-tenant-schema` stages the schema into an app's tenant directory. Its manifest means it never overwrites a file it did not write. It warns when a table changes.
- Tests:
  - a SQL suite: 7 files, 334 assertions;
  - PHPUnit: a stager test and a SQL layout lint, 149 tests;
  - a real-gateway rehearsal (gateway 4.13.0): 38 checks.
- The package had an independent dev-critique review before release. All its blocking and should-fix findings were fixed.
