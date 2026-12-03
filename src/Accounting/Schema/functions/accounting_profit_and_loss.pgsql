-- ==========================================
-- Function: accounting_profit_and_loss(from?, to?)
-- Profit and loss for any period. Rows:
--   section 'income'  : each income account, amount = credit - debit (sales returns show negative)
--   section 'expense' : each expense account, amount = debit - credit
--   section 'summary' : account_code 'gross_profit' (direct income - direct expense) and
--                       'net_profit' (all income - all expense; negative = loss)
-- Defaults: to = today, from = start of that financial year.
-- Inventory note: purchases are expensed when posted. To show cost of goods sold correctly, post the
-- opening / closing stock adjustment as a manual journal (Dr stock_in_hand / Cr purchases or the reverse).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_profit_and_loss(
    p_from DATE DEFAULT NULL,
    p_to DATE DEFAULT NULL
)
RETURNS TABLE (
    section TEXT,
    account_group VARCHAR,
    account_code VARCHAR,
    account_name VARCHAR,
    amount NUMERIC
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_p RECORD;
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT * INTO v_p FROM accounting__period(p_from, p_to);

    RETURN QUERY
    WITH acc AS (
        SELECT a.account_type::TEXT AS sec, a.account_group AS grp, a.code, a.name,
               CASE WHEN a.account_type = 'income' THEN sum(l.credit - l.debit) ELSE sum(l.debit - l.credit) END AS amt
          FROM accounting_journal_lines l
          JOIN accounting_journal_entries e ON e.id = l.entry_id
          JOIN accounting_accounts a ON a.id = l.account_id
         WHERE a.account_type IN ('income', 'expense') AND e.entry_date BETWEEN v_p.period_from AND v_p.period_to
         GROUP BY a.account_type, a.account_group, a.code, a.name
    ), tot AS (
        SELECT COALESCE(sum(amt) FILTER (WHERE sec = 'income' AND grp = 'direct_income'), 0)
             - COALESCE(sum(amt) FILTER (WHERE sec = 'expense' AND grp = 'direct_expense'), 0) AS gross,
               COALESCE(sum(amt) FILTER (WHERE sec = 'income'), 0)
             - COALESCE(sum(amt) FILTER (WHERE sec = 'expense'), 0) AS net
          FROM acc
    )
    SELECT x.sec, x.grp, x.code, x.name, x.amt
      FROM (
        SELECT acc.sec, acc.grp, acc.code, acc.name, acc.amt, CASE acc.sec WHEN 'income' THEN 1 ELSE 2 END AS ord FROM acc
        UNION ALL
        SELECT 'summary', NULL::VARCHAR, 'gross_profit'::VARCHAR, 'Gross profit'::VARCHAR, tot.gross, 3 FROM tot
        UNION ALL
        SELECT 'summary', NULL::VARCHAR, 'net_profit'::VARCHAR, 'Net profit'::VARCHAR, tot.net, 4 FROM tot
      ) x
     ORDER BY x.ord, x.code;
END;
$$;
