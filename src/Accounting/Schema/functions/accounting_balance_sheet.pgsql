-- ==========================================
-- Function: accounting_balance_sheet(as_of?)
-- Balance sheet as on a date (default today). Rows:
--   section 'assets'      : each asset account, amount = debit - credit (accumulated depreciation and other
--                           contra balances show negative)
--   section 'liabilities' : each liability account, amount = credit - debit
--   section 'equity'      : each equity account (credit - debit), plus two computed rows:
--                           'profit_prior_years'   = income - expense before the current financial year
--                           'profit_current_year'  = income - expense from the FY start to as_of
--   section 'total'       : 'total_assets' and 'total_liabilities_and_equity' - always equal, because every
--                           entry is balanced.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_balance_sheet(
    p_as_of DATE DEFAULT NULL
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
    v_as_of DATE := COALESCE(p_as_of, accounting__today());
    v_fy_start DATE;
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT b.fy_start INTO v_fy_start FROM accounting_fy_bounds(v_as_of) b;

    RETURN QUERY
    WITH mv AS (
        SELECT a.account_type, a.account_group AS grp, a.code, a.name, e.entry_date, l.debit, l.credit
          FROM accounting_journal_lines l
          JOIN accounting_journal_entries e ON e.id = l.entry_id
          JOIN accounting_accounts a ON a.id = l.account_id
         WHERE e.entry_date <= v_as_of
    ), bal AS (
        SELECT CASE mv.account_type WHEN 'asset' THEN 'assets' WHEN 'liability' THEN 'liabilities' ELSE 'equity' END AS sec,
               mv.grp, mv.code, mv.name,
               CASE WHEN mv.account_type = 'asset' THEN sum(mv.debit - mv.credit) ELSE sum(mv.credit - mv.debit) END AS amt
          FROM mv
         WHERE mv.account_type IN ('asset', 'liability', 'equity')
         GROUP BY mv.account_type, mv.grp, mv.code, mv.name
        HAVING sum(mv.debit - mv.credit) <> 0
        UNION ALL
        SELECT 'equity', 'reserves'::VARCHAR, 'profit_prior_years'::VARCHAR, 'Profit / (loss) of earlier years'::VARCHAR,
               COALESCE(sum(mv.credit - mv.debit) FILTER (WHERE mv.account_type IN ('income', 'expense') AND mv.entry_date < v_fy_start), 0)
          FROM mv
        UNION ALL
        SELECT 'equity', 'reserves'::VARCHAR, 'profit_current_year'::VARCHAR, 'Profit / (loss) of the current year'::VARCHAR,
               COALESCE(sum(mv.credit - mv.debit) FILTER (WHERE mv.account_type IN ('income', 'expense') AND mv.entry_date >= v_fy_start), 0)
          FROM mv
    )
    SELECT x.sec, x.grp, x.code, x.name, x.amt
      FROM (
        SELECT bal.sec, bal.grp, bal.code, bal.name, bal.amt,
               CASE bal.sec WHEN 'assets' THEN 1 WHEN 'liabilities' THEN 2 ELSE 3 END AS ord FROM bal
        UNION ALL
        SELECT 'total', NULL::VARCHAR, 'total_assets'::VARCHAR, 'Total assets'::VARCHAR,
               COALESCE(sum(bal.amt) FILTER (WHERE bal.sec = 'assets'), 0), 4 FROM bal
        UNION ALL
        SELECT 'total', NULL::VARCHAR, 'total_liabilities_and_equity'::VARCHAR, 'Total liabilities and equity'::VARCHAR,
               COALESCE(sum(bal.amt) FILTER (WHERE bal.sec IN ('liabilities', 'equity')), 0), 5 FROM bal
      ) x
     ORDER BY x.ord, x.code;
END;
$$;
