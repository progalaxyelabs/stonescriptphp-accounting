-- ==========================================
-- Function: accounting__ledger(account_ids[], from, to)  (internal; backs the ledger / cash book / bank book)
-- Rows: one 'opening' row (balance before "from"; for income / expense accounts only since the start of the
-- financial year that contains "from"), one 'line' row per journal line in the period in
-- date / entry / line order with a running balance, one 'closing' row.
-- balance = debit - credit (positive = Dr balance); balance_side 'Dr' / 'Cr'.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__ledger(
    p_account_ids BIGINT[],
    p_from DATE,
    p_to DATE
)
RETURNS TABLE (
    row_kind TEXT,
    entry_date DATE,
    entry_id BIGINT,
    voucher_type VARCHAR,
    source_type VARCHAR,
    source_id VARCHAR,
    account_code VARCHAR,
    account_name VARCHAR,
    party_name VARCHAR,
    narration TEXT,
    debit NUMERIC,
    credit NUMERIC,
    balance NUMERIC,
    balance_side TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_opening NUMERIC;
    v_closing NUMERIC;
    v_fy_start DATE;
BEGIN
    -- income / expense accounts start every financial year at zero (as in accounting_trial_balance): their
    -- opening counts only this FY's lines before "from"; balance-sheet accounts carry all history
    SELECT b.fy_start INTO v_fy_start FROM accounting_fy_bounds(p_from) b;
    SELECT COALESCE(sum(l.debit - l.credit), 0) INTO v_opening
      FROM accounting_journal_lines l
      JOIN accounting_journal_entries e ON e.id = l.entry_id
      JOIN accounting_accounts a ON a.id = l.account_id
     WHERE l.account_id = ANY (p_account_ids) AND e.entry_date < p_from
       AND (a.account_type NOT IN ('income', 'expense') OR e.entry_date >= v_fy_start);

    RETURN QUERY SELECT 'opening'::TEXT, p_from, NULL::BIGINT, NULL::VARCHAR, NULL::VARCHAR, NULL::VARCHAR,
                        NULL::VARCHAR, NULL::VARCHAR, NULL::VARCHAR, 'Opening balance'::TEXT,
                        CASE WHEN v_opening > 0 THEN v_opening ELSE 0 END, CASE WHEN v_opening < 0 THEN -v_opening ELSE 0 END,
                        v_opening, CASE WHEN v_opening < 0 THEN 'Cr' ELSE 'Dr' END;

    RETURN QUERY
    SELECT 'line'::TEXT, e.entry_date, e.id, e.voucher_type, e.source_type, e.source_id, a.code, a.name, l.party_name,
           COALESCE(l.narration, e.narration), l.debit, l.credit,
           v_opening + sum(l.debit - l.credit) OVER (ORDER BY e.entry_date, e.id, l.line_no ROWS UNBOUNDED PRECEDING),
           CASE WHEN v_opening + sum(l.debit - l.credit) OVER (ORDER BY e.entry_date, e.id, l.line_no ROWS UNBOUNDED PRECEDING) < 0
                THEN 'Cr' ELSE 'Dr' END
      FROM accounting_journal_lines l
      JOIN accounting_journal_entries e ON e.id = l.entry_id
      JOIN accounting_accounts a ON a.id = l.account_id
     WHERE l.account_id = ANY (p_account_ids) AND e.entry_date BETWEEN p_from AND p_to
     ORDER BY e.entry_date, e.id, l.line_no;

    SELECT v_opening + COALESCE(sum(l.debit - l.credit), 0) INTO v_closing
      FROM accounting_journal_lines l JOIN accounting_journal_entries e ON e.id = l.entry_id
     WHERE l.account_id = ANY (p_account_ids) AND e.entry_date BETWEEN p_from AND p_to;

    RETURN QUERY SELECT 'closing'::TEXT, p_to, NULL::BIGINT, NULL::VARCHAR, NULL::VARCHAR, NULL::VARCHAR,
                        NULL::VARCHAR, NULL::VARCHAR, NULL::VARCHAR, 'Closing balance'::TEXT,
                        CASE WHEN v_closing > 0 THEN v_closing ELSE 0 END, CASE WHEN v_closing < 0 THEN -v_closing ELSE 0 END,
                        v_closing, CASE WHEN v_closing < 0 THEN 'Cr' ELSE 'Dr' END;
END;
$$;
