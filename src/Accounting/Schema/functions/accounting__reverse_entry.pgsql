-- ==========================================
-- Function: accounting__reverse_entry(entry_id, reversal_date, reason, created_by, intent)  (internal)
-- Posts the mirror image of an entry (every debit becomes a credit and vice versa, same accounts and
-- parties) as voucher 'reversal', source ('reversal', <entry id>).
--   intent 'cancel': the document is void; a later repeat post of its source returns status 'cancelled'.
--   intent 'amend' : the document will be re-posted corrected (revision n+1).
-- The reversal date defaults to the ORIGINAL entry's date, so the reversal and a corrected re-post land in
-- the same period as the original (the period's figures are then simply correct). If that date is locked
-- (accounting_settings.lock_until) the call is refused (BK005): pass an explicit date after the lock instead.
-- It cannot be before the original's date. Idempotent: reversing twice returns the first reversal.
-- Locks the reversed entry's source first, so a concurrent re-post of that source cannot interleave.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__reverse_entry(
    p_entry_id BIGINT,
    p_reversal_date DATE,
    p_reason TEXT,
    p_created_by TEXT,
    p_intent TEXT DEFAULT 'cancel'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_entry accounting_journal_entries%ROWTYPE;
    v_date DATE;
    v_lines JSONB;
    v_result JSON;
BEGIN
    IF p_intent IS NULL OR p_intent NOT IN ('cancel', 'amend') THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: reversal intent is ''cancel'' or ''amend''' USING ERRCODE = 'BK006';
    END IF;
    SELECT * INTO v_entry FROM accounting_journal_entries WHERE id = p_entry_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ACCOUNTING_NOT_REVERSIBLE: entry % does not exist', p_entry_id USING ERRCODE = 'BK008';
    END IF;
    IF v_entry.voucher_type = 'reversal' THEN
        RAISE EXCEPTION 'ACCOUNTING_NOT_REVERSIBLE: entry % is itself a reversal; post the corrected document instead', p_entry_id
            USING ERRCODE = 'BK008';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:' || v_entry.source_type || ':' || v_entry.source_id, 0));

    -- already reversed: return that reversal, whatever date / intent this call asked for
    SELECT json_build_object('status', 'existing', 'entry_id', r.id, 'source_type', 'reversal', 'source_id', r.source_id,
                             'source_revision', r.source_revision, 'total_amount', r.total_amount, 'entry_date', r.entry_date,
                             'reversed_entry_id', p_entry_id, 'intent', r.reversal_intent)
      INTO v_result
      FROM accounting_journal_entries r WHERE r.reverses_entry_id = p_entry_id;
    IF v_result IS NOT NULL THEN
        RETURN v_result;
    END IF;

    v_date := COALESCE(p_reversal_date, v_entry.entry_date);
    IF v_date < v_entry.entry_date THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: reversal date % is before the entry date %', v_date, v_entry.entry_date
            USING ERRCODE = 'BK006';
    END IF;

    SELECT jsonb_agg(jsonb_build_object(
               'account_id', l.account_id, 'debit', l.credit, 'credit', l.debit,
               'party_type', l.party_type, 'party_id', l.party_id, 'party_name', l.party_name,
               'narration', l.narration) ORDER BY l.line_no)
      INTO v_lines
      FROM accounting_journal_lines l
     WHERE l.entry_id = p_entry_id;

    -- NOTE: an entry that touches a since-deactivated account cannot be reversed until the account is
    -- reactivated (accounting_update_account); posting to inactive accounts is refused everywhere (BK004).
    v_result := accounting__post_entry('reversal', 'reversal', p_entry_id::TEXT, v_date,
                                  COALESCE(p_reason, 'Reversal of entry ' || p_entry_id), v_lines, p_created_by,
                                  p_entry_id, p_intent);
    RETURN (v_result::JSONB || jsonb_build_object('reversed_entry_id', p_entry_id, 'intent', p_intent))::JSON;
END;
$$;
