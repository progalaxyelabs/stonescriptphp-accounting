-- ==========================================
-- Function: accounting_list_accounts(include_inactive?, as_of?)
-- Chart of accounts with each account's balance as on a date (debit - credit, all time up to as_of).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_list_accounts(
    p_include_inactive BOOLEAN DEFAULT false,
    p_as_of DATE DEFAULT NULL
)
RETURNS TABLE (
    id BIGINT,
    code VARCHAR,
    name VARCHAR,
    account_type VARCHAR,
    account_group VARCHAR,
    system_key VARCHAR,
    is_system BOOLEAN,
    is_active BOOLEAN,
    parent_id BIGINT,
    bank_name VARCHAR,
    bank_account_last4 VARCHAR,
    balance NUMERIC,
    balance_side TEXT
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    PERFORM accounting_ensure_setup();
    RETURN QUERY
    SELECT a.id, a.code, a.name, a.account_type, a.account_group, a.system_key, a.is_system, a.is_active, a.parent_id,
           a.bank_name, a.bank_account_last4, COALESCE(b.bal, 0),
           CASE WHEN COALESCE(b.bal, 0) < 0 THEN 'Cr' ELSE 'Dr' END
      FROM accounting_accounts a
      LEFT JOIN (
          SELECT l.account_id, sum(l.debit - l.credit) AS bal
            FROM accounting_journal_lines l JOIN accounting_journal_entries e ON e.id = l.entry_id
           WHERE e.entry_date <= COALESCE(p_as_of, accounting__today())
           GROUP BY l.account_id
      ) b ON b.account_id = a.id
     WHERE p_include_inactive OR a.is_active
     ORDER BY a.code;
END;
$$;
