-- ==========================================
-- Function: accounting_day_book(from?, to?)
-- Day book: every journal line of every entry in the period, in date / entry / line order, with the
-- entry's audit trail (source, revision, reversal link, created_by, created_at).
-- Defaults: to = today, from = start of that financial year.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_day_book(
    p_from DATE DEFAULT NULL,
    p_to DATE DEFAULT NULL
)
RETURNS TABLE (
    entry_date DATE,
    entry_id BIGINT,
    voucher_type VARCHAR,
    source_type VARCHAR,
    source_id VARCHAR,
    source_revision INTEGER,
    reverses_entry_id BIGINT,
    entry_narration TEXT,
    line_no SMALLINT,
    account_code VARCHAR,
    account_name VARCHAR,
    party_name VARCHAR,
    debit NUMERIC,
    credit NUMERIC,
    created_by TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_p RECORD;
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT * INTO v_p FROM accounting__period(p_from, p_to);
    RETURN QUERY
    SELECT e.entry_date, e.id, e.voucher_type, e.source_type, e.source_id, e.source_revision, e.reverses_entry_id,
           e.narration, l.line_no, a.code, a.name, l.party_name, l.debit, l.credit, e.created_by, e.created_at
      FROM accounting_journal_entries e
      JOIN accounting_journal_lines l ON l.entry_id = e.id
      JOIN accounting_accounts a ON a.id = l.account_id
     WHERE e.entry_date BETWEEN v_p.period_from AND v_p.period_to
     ORDER BY e.entry_date, e.id, l.line_no;
END;
$$;
