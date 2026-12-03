-- ==========================================
-- Function: accounting_trial_balance(from?, to?)
-- One row per account with an opening balance, the period's debits and credits, and the closing balance
-- (all signed debit - credit; closing_side 'Dr' / 'Cr'). Income and expense accounts start each financial
-- year at zero: their result for earlier years is carried in the retained_earnings row's opening balance
-- (no closing entries are needed). sum(closing_balance) over all rows is always 0.
-- Defaults: to = today, from = start of that financial year.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_trial_balance(
    p_from DATE DEFAULT NULL,
    p_to DATE DEFAULT NULL
)
RETURNS TABLE (
    account_id BIGINT,
    account_code VARCHAR,
    account_name VARCHAR,
    account_type VARCHAR,
    account_group VARCHAR,
    opening_balance NUMERIC,
    period_debit NUMERIC,
    period_credit NUMERIC,
    closing_balance NUMERIC,
    closing_side TEXT
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_p RECORD;
    v_fy_start DATE;
    v_prior_result NUMERIC;   -- debit - credit of income/expense before the FY start (negative = profit)
    v_re_id BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    SELECT * INTO v_p FROM accounting__period(p_from, p_to);
    SELECT b.fy_start INTO v_fy_start FROM accounting_fy_bounds(v_p.period_from) b;
    v_re_id := accounting__account_id('retained_earnings', false);

    SELECT COALESCE(sum(l.debit - l.credit), 0) INTO v_prior_result
      FROM accounting_journal_lines l
      JOIN accounting_journal_entries e ON e.id = l.entry_id
      JOIN accounting_accounts a ON a.id = l.account_id
     WHERE a.account_type IN ('income', 'expense') AND e.entry_date < v_fy_start;

    RETURN QUERY
    WITH mv AS (
        SELECT l.account_id AS aid,
               sum(CASE WHEN e.entry_date < v_p.period_from
                         AND (a.account_type NOT IN ('income', 'expense') OR e.entry_date >= v_fy_start)
                        THEN l.debit - l.credit ELSE 0 END) AS opening,
               sum(CASE WHEN e.entry_date BETWEEN v_p.period_from AND v_p.period_to THEN l.debit ELSE 0 END) AS pdr,
               sum(CASE WHEN e.entry_date BETWEEN v_p.period_from AND v_p.period_to THEN l.credit ELSE 0 END) AS pcr
          FROM accounting_journal_lines l
          JOIN accounting_journal_entries e ON e.id = l.entry_id
          JOIN accounting_accounts a ON a.id = l.account_id
         WHERE e.entry_date <= v_p.period_to
         GROUP BY l.account_id
    ), rows AS (
        SELECT a.id, a.code, a.name, a.account_type, a.account_group,
               COALESCE(mv.opening, 0) + CASE WHEN a.id = v_re_id THEN v_prior_result ELSE 0 END AS opening,
               COALESCE(mv.pdr, 0) AS pdr, COALESCE(mv.pcr, 0) AS pcr
          FROM accounting_accounts a LEFT JOIN mv ON mv.aid = a.id
    )
    SELECT r.id, r.code, r.name, r.account_type, r.account_group, r.opening, r.pdr, r.pcr,
           r.opening + r.pdr - r.pcr,
           CASE WHEN r.opening + r.pdr - r.pcr < 0 THEN 'Cr' ELSE 'Dr' END
      FROM rows r
     WHERE r.opening <> 0 OR r.pdr <> 0 OR r.pcr <> 0
     ORDER BY r.code;
END;
$$;
