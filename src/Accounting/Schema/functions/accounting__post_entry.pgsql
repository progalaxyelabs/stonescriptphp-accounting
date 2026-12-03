-- ==========================================
-- Function: accounting__post_entry(...)  (internal; every posting goes through here)
-- Inserts ONE balanced, immutable journal entry.
--   p_lines: JSON array of {"account": "<system_key or code>" | "account_id": n, "debit": n, "credit": n,
--            "party_type"?, "party_id"?, "party_name"?, "narration"?}. Lines with debit = credit = 0 are
--            skipped; every other line needs exactly one of debit / credit > 0, at most 2 decimals.
--   p_created_by: required (audit trail). When NULL, the session setting accounting.actor is used
--            (SET accounting.actor = '<user>'); when neither is set the post is refused (BK006).
-- Idempotency on (p_source_type, p_source_id), serialised by an advisory lock. The source's latest entry:
--   * not reversed, same posting_hash (date, voucher, every line)  -> status 'existing', nothing inserted;
--   * not reversed, different content                               -> BK011 (reverse with intent 'amend' first);
--   * reversed with intent 'cancel', same content -> status 'cancelled', nothing inserted (a late retry of
--     the original event never revives a cancelled document); different content -> BK012;
--   * reversed with intent 'amend'  -> posts revision n+1 (status 'posted');
--   * none                          -> posts revision 1.
-- Integrity of package entries (so a direct /call of this internal function cannot forge them):
--   * voucher 'reversal' <=> source ('reversal', <reversed entry id>) <=> p_reverses_entry_id <=> an intent,
--     and the lines must be the exact mirror of the reversed entry;
--   * vouchers 'depreciation' / 'asset_purchase' / 'asset_disposal' <=> source types 'depreciation_run' /
--     'asset_purchase' / 'asset_disposal'.
-- Refuses dates on or before accounting_settings.lock_until (BK005). Balance is re-checked at COMMIT by the
-- deferred constraint trigger accounting__check_entry_balanced.
-- Returns {"status","entry_id","source_type","source_id","source_revision","total_amount","entry_date"}.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__post_entry(
    p_voucher_type TEXT,
    p_source_type TEXT,
    p_source_id TEXT,
    p_entry_date DATE,
    p_narration TEXT,
    p_lines JSONB,
    p_created_by TEXT,
    p_reverses_entry_id BIGINT DEFAULT NULL,
    p_reversal_intent TEXT DEFAULT NULL
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_actor TEXT := COALESCE(NULLIF(btrim(p_created_by), ''), NULLIF(btrim(current_setting('accounting.actor', true)), ''));
    v_lock DATE;
    v_latest accounting_journal_entries%ROWTYPE;
    v_reversal accounting_journal_entries%ROWTYPE;
    v_revision INTEGER := 1;
    v_entry_id BIGINT;
    v_line JSONB;
    v_debit NUMERIC;
    v_credit NUMERIC;
    v_dr NUMERIC := 0;
    v_cr NUMERIC := 0;
    v_n INTEGER := 0;
    v_clean JSONB := '[]'::JSONB;
    v_hash TEXT;
    v_mirror JSONB;
    v_label TEXT;
BEGIN
    PERFORM accounting_ensure_setup();

    IF p_source_type IS NULL OR btrim(p_source_type) = '' OR p_source_id IS NULL OR btrim(p_source_id) = '' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: source_type and source_id are required (audit trail)' USING ERRCODE = 'BK006';
    END IF;
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: created_by is required (pass the user, or SET accounting.actor)' USING ERRCODE = 'BK006';
    END IF;
    IF p_entry_date IS NULL THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: entry date is required' USING ERRCODE = 'BK006';
    END IF;
    IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: lines must be a JSON array' USING ERRCODE = 'BK006';
    END IF;

    -- package-entry integrity
    IF (p_voucher_type = 'reversal') IS DISTINCT FROM (p_reverses_entry_id IS NOT NULL)
       OR (p_voucher_type = 'reversal') IS DISTINCT FROM (p_source_type = 'reversal')
       OR (p_voucher_type = 'reversal' AND (p_source_id IS DISTINCT FROM p_reverses_entry_id::TEXT
                                            OR p_reversal_intent IS NULL OR p_reversal_intent NOT IN ('cancel', 'amend')))
       OR (p_voucher_type <> 'reversal' AND p_reversal_intent IS NOT NULL) THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: a reversal is voucher ''reversal'' with source (''reversal'', <entry id>), the reversed entry and an intent'
            USING ERRCODE = 'BK006';
    END IF;
    IF (p_voucher_type = 'depreciation') IS DISTINCT FROM (p_source_type = 'depreciation_run')
       OR (p_voucher_type = 'asset_purchase') IS DISTINCT FROM (p_source_type = 'asset_purchase')
       OR (p_voucher_type = 'asset_disposal') IS DISTINCT FROM (p_source_type = 'asset_disposal') THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: voucher % does not go with source type %', p_voucher_type, p_source_type
            USING ERRCODE = 'BK006';
    END IF;

    -- validate + normalise lines
    FOR v_line IN SELECT value FROM jsonb_array_elements(p_lines) LOOP
        IF jsonb_typeof(v_line) <> 'object' THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: each line must be a JSON object' USING ERRCODE = 'BK006';
        END IF;
        v_label := COALESCE(v_line->>'account', 'account id ' || (v_line->>'account_id'));
        v_debit := accounting__amount(v_line->>'debit', 'debit on ' || v_label);
        v_credit := accounting__amount(v_line->>'credit', 'credit on ' || v_label);
        IF v_debit < 0 OR v_credit < 0 THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: negative amount on account %', v_label USING ERRCODE = 'BK006';
        END IF;
        IF v_debit = 0 AND v_credit = 0 THEN
            CONTINUE;
        END IF;
        IF v_debit > 0 AND v_credit > 0 THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: a line is either a debit or a credit (account %)', v_label USING ERRCODE = 'BK006';
        END IF;
        v_dr := v_dr + v_debit;
        v_cr := v_cr + v_credit;
        v_n := v_n + 1;
        v_clean := v_clean || jsonb_build_array(jsonb_build_object(
            'account_id', CASE WHEN v_line ? 'account_id' THEN accounting__account_id_by_id(accounting__amount(v_line->>'account_id', 'account_id')::BIGINT)
                               ELSE accounting__account_id(v_line->>'account') END,
            'debit', v_debit, 'credit', v_credit,
            'party_type', NULLIF(v_line->>'party_type', ''), 'party_id', NULLIF(v_line->>'party_id', ''),
            'party_name', NULLIF(v_line->>'party_name', ''), 'narration', v_line->>'narration'));
    END LOOP;

    IF v_n < 2 OR v_dr <> v_cr OR v_dr <= 0 THEN
        RAISE EXCEPTION 'ACCOUNTING_UNBALANCED: % line(s), debit %, credit % (source %/%)', v_n, v_dr, v_cr, p_source_type, p_source_id
            USING ERRCODE = 'BK001';
    END IF;
    IF v_dr >= 1000000000000 THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: entry total % exceeds numeric(14,2)', v_dr USING ERRCODE = 'BK006';
    END IF;
    v_hash := accounting__posting_hash(p_entry_date, p_voucher_type, v_clean);

    -- a reversal must be the exact mirror of the entry it reverses, and never reverse a reversal
    IF p_reverses_entry_id IS NOT NULL THEN
        IF EXISTS (SELECT 1 FROM accounting_journal_entries WHERE id = p_reverses_entry_id AND voucher_type = 'reversal') THEN
            RAISE EXCEPTION 'ACCOUNTING_NOT_REVERSIBLE: entry % is itself a reversal', p_reverses_entry_id USING ERRCODE = 'BK008';
        END IF;
        SELECT jsonb_agg(jsonb_build_object('account_id', l.account_id, 'debit', l.credit, 'credit', l.debit,
                                            'party_type', l.party_type, 'party_id', l.party_id))
          INTO v_mirror
          FROM accounting_journal_lines l WHERE l.entry_id = p_reverses_entry_id;
        IF v_mirror IS NULL
           OR accounting__posting_hash('1970-01-01', 'm', v_mirror) <> accounting__posting_hash('1970-01-01', 'm', v_clean) THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: a reversal must mirror every line of entry %', p_reverses_entry_id USING ERRCODE = 'BK006';
        END IF;
    END IF;

    -- idempotency, one poster per source at a time
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:' || p_source_type || ':' || p_source_id, 0));
    SELECT * INTO v_latest FROM accounting_journal_entries
     WHERE source_type = p_source_type AND source_id = p_source_id
     ORDER BY source_revision DESC LIMIT 1;
    IF FOUND THEN
        SELECT * INTO v_reversal FROM accounting_journal_entries r WHERE r.reverses_entry_id = v_latest.id;
        IF NOT FOUND THEN
            IF v_latest.posting_hash <> v_hash THEN
                RAISE EXCEPTION 'ACCOUNTING_SOURCE_CONFLICT: %/% is already posted as entry % with different content (total %, now %); reverse it with intent ''amend'' (accounting_reverse_source) to post the corrected document',
                                p_source_type, p_source_id, v_latest.id, v_latest.total_amount, v_dr
                    USING ERRCODE = 'BK011';
            END IF;
            RETURN json_build_object('status', 'existing', 'entry_id', v_latest.id, 'source_type', p_source_type,
                                     'source_id', p_source_id, 'source_revision', v_latest.source_revision,
                                     'total_amount', v_latest.total_amount, 'entry_date', v_latest.entry_date);
        END IF;
        IF v_reversal.reversal_intent = 'cancel' THEN
            IF v_latest.posting_hash <> v_hash THEN
                -- not a late retry of the cancelled document: a corrected document after a CANCEL is a caller
                -- mistake (it should have reversed with intent 'amend'); never swallow it silently
                RAISE EXCEPTION 'ACCOUNTING_SOURCE_CANCELLED: %/% was cancelled (entry %, reversal %); to post a corrected document reverse with intent ''amend'', or use a new source id',
                                p_source_type, p_source_id, v_latest.id, v_reversal.id
                    USING ERRCODE = 'BK012';
            END IF;
            RETURN json_build_object('status', 'cancelled', 'entry_id', v_latest.id, 'reversal_entry_id', v_reversal.id,
                                     'source_type', p_source_type, 'source_id', p_source_id,
                                     'source_revision', v_latest.source_revision);
        END IF;
        v_revision := v_latest.source_revision + 1;
    END IF;

    SELECT lock_until INTO v_lock FROM accounting_settings WHERE id = 1;
    IF v_lock IS NOT NULL AND p_entry_date <= v_lock THEN
        RAISE EXCEPTION 'ACCOUNTING_PERIOD_LOCKED: the books are locked up to %; entry date % is not allowed', v_lock, p_entry_date
            USING ERRCODE = 'BK005';
    END IF;

    INSERT INTO accounting_journal_entries (entry_date, fy_label, voucher_type, narration, source_type, source_id, source_revision,
                                       reverses_entry_id, reversal_intent, total_amount, posting_hash, created_by)
    VALUES (p_entry_date, accounting_fy_label(p_entry_date), p_voucher_type, p_narration, p_source_type, p_source_id, v_revision,
            p_reverses_entry_id, p_reversal_intent, v_dr, v_hash, v_actor)
    RETURNING id INTO v_entry_id;

    INSERT INTO accounting_journal_lines (entry_id, line_no, account_id, debit, credit, party_type, party_id, party_name, narration)
    SELECT v_entry_id, l.ord::SMALLINT, (l.value->>'account_id')::BIGINT, (l.value->>'debit')::NUMERIC,
           (l.value->>'credit')::NUMERIC, l.value->>'party_type', l.value->>'party_id', l.value->>'party_name', l.value->>'narration'
      FROM jsonb_array_elements(v_clean) WITH ORDINALITY AS l(value, ord);

    RETURN json_build_object('status', 'posted', 'entry_id', v_entry_id, 'source_type', p_source_type,
                             'source_id', p_source_id, 'source_revision', v_revision,
                             'total_amount', v_dr, 'entry_date', p_entry_date);
END;
$$;
