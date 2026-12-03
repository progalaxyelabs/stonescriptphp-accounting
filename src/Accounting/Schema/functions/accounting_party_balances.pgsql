-- ==========================================
-- Function: accounting_party_balances(account_ref?, as_of?)
-- Outstanding per customer / supplier on a party account (default sundry_debtors; pass 'sundry_creditors'
-- for suppliers): debit, credit and balance (debit - credit; positive = the party owes us on debtors).
-- Lines without a party are grouped under party_name NULL.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_party_balances(
    p_account_ref TEXT DEFAULT 'sundry_debtors',
    p_as_of DATE DEFAULT NULL
)
RETURNS TABLE (
    party_type VARCHAR,
    party_id VARCHAR,
    party_name VARCHAR,
    debit NUMERIC,
    credit NUMERIC,
    balance NUMERIC
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_account BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    v_account := accounting__account_id(COALESCE(p_account_ref, 'sundry_debtors'), false);
    RETURN QUERY
    -- a party without an id is identified by its name (two unnamed-id parties are not merged)
    SELECT l.party_type, max(l.party_id)::VARCHAR, max(l.party_name)::VARCHAR, sum(l.debit), sum(l.credit), sum(l.debit - l.credit)
      FROM accounting_journal_lines l
      JOIN accounting_journal_entries e ON e.id = l.entry_id
     WHERE l.account_id = v_account AND e.entry_date <= COALESCE(p_as_of, accounting__today())
     GROUP BY l.party_type, COALESCE(l.party_id, '#name:' || l.party_name)
     ORDER BY max(l.party_name), max(l.party_id);
END;
$$;
