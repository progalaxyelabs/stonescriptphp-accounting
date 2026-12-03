-- ==========================================
-- Function: accounting__post_document(...)  (internal; shared by the sale / credit-note / purchase / debit-note /
-- expense posting functions)
-- p_kind: 'sale' | 'credit_note' | 'purchase' | 'debit_note' | 'expense'
-- p_lines: JSON array of the caller's tax lines, each
--   {"taxable": n, "cgst": n, "sgst": n, "igst": n, "cess": n,
--    "account": "<system_key or code>"?  (default per kind: sales / sales_returns / purchases / purchase_returns / general_expenses),
--    "reverse_charge": true?  (purchase / expense only: the GST is payable by the buyer under RCM),
--    "narration"?}
--   The GST split comes from the caller; this function never computes a rate. cgst/sgst and igst cannot
--   both be on one line (intra-state vs inter-state).
-- Document side (the "line side") and the counter account (party side):
--   sale        : Cr income + Cr output GST       ; Dr counter (default sundry_debtors)
--   credit_note : Dr sales_returns + Dr output GST ; Cr counter (default sundry_debtors)
--   purchase    : Dr purchases + Dr input GST      ; Cr counter (default sundry_creditors)
--   debit_note  : Cr purchase_returns + Cr input GST ; Dr counter (default sundry_creditors)
--   expense     : Dr expense + Dr input GST        ; Cr counter (default cash)
--   RCM lines   : Dr input GST, Cr gst_rcm_payable; the supplier (counter) is owed the taxable value only.
-- p_round_off: amount added to the document total (+0.40 or -0.30). Goes to the 'round_off' account.
-- p_expected_total: the document's grand total as the app stored it; when given it must equal
--   sum(taxable + non-RCM tax) + round_off, else BK007 (catches a wrong GST split before it reaches the books).
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__post_document(
    p_kind TEXT,
    p_source_type TEXT,
    p_source_id TEXT,
    p_entry_date DATE,
    p_lines JSONB,
    p_counter_account TEXT,
    p_party_type TEXT,
    p_party_id TEXT,
    p_party_name TEXT,
    p_round_off NUMERIC,
    p_expected_total NUMERIC,
    p_narration TEXT,
    p_created_by TEXT
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_line_side TEXT;          -- 'debit' or 'credit': side of the item and tax lines
    v_default_account TEXT;
    v_tax_prefix TEXT;         -- 'output_' or 'input_'
    v_voucher TEXT;
    v_line JSONB;
    v_taxable NUMERIC;
    v_cgst NUMERIC;
    v_sgst NUMERIC;
    v_igst NUMERIC;
    v_cess NUMERIC;
    v_rcm BOOLEAN;
    v_round NUMERIC := accounting__amount(p_round_off::TEXT, 'round off');
    v_total NUMERIC := 0;
    v_rcm_total NUMERIC := 0;
    v_raw JSONB := '[]'::JSONB;   -- [{account, amount}] on the line side
    v_out JSONB := '[]'::JSONB;
    v_n INTEGER := 0;
    v_tax TEXT;
    v_amt NUMERIC;
BEGIN
    CASE p_kind
        WHEN 'sale'        THEN v_line_side := 'credit'; v_default_account := 'sales';            v_tax_prefix := 'output_'; v_voucher := 'sale';
        WHEN 'credit_note' THEN v_line_side := 'debit';  v_default_account := 'sales_returns';    v_tax_prefix := 'output_'; v_voucher := 'credit_note';
        WHEN 'purchase'    THEN v_line_side := 'debit';  v_default_account := 'purchases';        v_tax_prefix := 'input_';  v_voucher := 'purchase';
        WHEN 'debit_note'  THEN v_line_side := 'credit'; v_default_account := 'purchase_returns'; v_tax_prefix := 'input_';  v_voucher := 'debit_note';
        WHEN 'expense'     THEN v_line_side := 'debit';  v_default_account := 'general_expenses'; v_tax_prefix := 'input_';  v_voucher := 'expense';
        ELSE RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: unknown document kind %', p_kind USING ERRCODE = 'BK006';
    END CASE;

    PERFORM accounting__assert_app_source_type(p_source_type);
    IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' OR jsonb_array_length(p_lines) = 0 THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % needs at least one line', p_kind USING ERRCODE = 'BK006';
    END IF;
    IF abs(v_round) >= 100 THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: round off % must be under 100', v_round USING ERRCODE = 'BK006';
    END IF;

    FOR v_line IN SELECT value FROM jsonb_array_elements(p_lines) LOOP
        IF jsonb_typeof(v_line) <> 'object' THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: each line must be a JSON object' USING ERRCODE = 'BK006';
        END IF;
        v_taxable := accounting__amount(v_line->>'taxable', 'taxable');
        v_cgst := accounting__amount(v_line->>'cgst', 'cgst');
        v_sgst := accounting__amount(v_line->>'sgst', 'sgst');
        v_igst := accounting__amount(v_line->>'igst', 'igst');
        v_cess := accounting__amount(v_line->>'cess', 'cess');
        IF v_line ? 'reverse_charge' AND jsonb_typeof(v_line->'reverse_charge') NOT IN ('boolean', 'null') THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: reverse_charge must be true or false' USING ERRCODE = 'BK006';
        END IF;
        v_rcm := COALESCE((v_line->>'reverse_charge')::BOOLEAN, false);

        IF least(v_taxable, v_cgst, v_sgst, v_igst, v_cess) < 0 THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: line amounts cannot be negative' USING ERRCODE = 'BK006';
        END IF;
        IF v_igst > 0 AND (v_cgst > 0 OR v_sgst > 0) THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: a line has IGST (inter-state) and CGST/SGST (intra-state) together' USING ERRCODE = 'BK006';
        END IF;
        IF v_rcm AND p_kind NOT IN ('purchase', 'expense') THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: reverse_charge applies to purchases and expenses only' USING ERRCODE = 'BK006';
        END IF;

        v_raw := v_raw || jsonb_build_array(jsonb_build_object('account', COALESCE(NULLIF(v_line->>'account', ''), v_default_account),
                                                               'amount', v_taxable, 'narration', v_line->>'narration'));
        FOREACH v_tax IN ARRAY ARRAY['cgst', 'sgst', 'igst', 'cess'] LOOP
            v_amt := CASE v_tax WHEN 'cgst' THEN v_cgst WHEN 'sgst' THEN v_sgst WHEN 'igst' THEN v_igst ELSE v_cess END;
            IF v_amt > 0 THEN
                v_raw := v_raw || jsonb_build_array(jsonb_build_object('account', v_tax_prefix || v_tax, 'amount', v_amt));
            END IF;
        END LOOP;
        v_total := v_total + v_taxable;
        IF v_rcm THEN
            v_rcm_total := v_rcm_total + v_cgst + v_sgst + v_igst + v_cess;
        ELSE
            v_total := v_total + v_cgst + v_sgst + v_igst + v_cess;
        END IF;
    END LOOP;

    v_total := v_total + v_round;
    IF v_total <= 0 THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % total must be greater than zero (got %)', p_kind, v_total USING ERRCODE = 'BK006';
    END IF;
    IF p_expected_total IS NOT NULL AND p_expected_total <> v_total THEN
        RAISE EXCEPTION 'ACCOUNTING_TOTAL_MISMATCH: % %/% lines + round off add up to %, the document says %',
                        p_kind, p_source_type, p_source_id, v_total, p_expected_total
            USING ERRCODE = 'BK007';
    END IF;

    -- line side, merged per account (one line per account keeps the voucher readable)
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'account', g.account,
               'debit',  CASE WHEN v_line_side = 'debit'  THEN g.amount ELSE 0 END,
               'credit', CASE WHEN v_line_side = 'credit' THEN g.amount ELSE 0 END,
               'narration', g.narration) ORDER BY g.first_ord), '[]'::JSONB)
      INTO v_out
      FROM (SELECT r.value->>'account' AS account, sum((r.value->>'amount')::NUMERIC) AS amount,
                   min(r.ord) AS first_ord,
                   CASE WHEN count(DISTINCT r.value->>'narration') = 1 THEN min(r.value->>'narration') END AS narration
              FROM jsonb_array_elements(v_raw) WITH ORDINALITY AS r(value, ord)
             GROUP BY r.value->>'account') g
     WHERE g.amount > 0;

    -- RCM: the tax is a liability of the buyer, not owed to the supplier
    IF v_rcm_total > 0 THEN
        v_out := v_out || jsonb_build_array(jsonb_build_object('account', 'gst_rcm_payable', 'debit', 0, 'credit', v_rcm_total));
    END IF;

    -- round off: on the line side when it increases the total, opposite side when it reduces it
    IF v_round <> 0 THEN
        v_out := v_out || jsonb_build_array(jsonb_build_object('account', 'round_off',
            'debit',  CASE WHEN (v_line_side = 'debit') = (v_round > 0) THEN abs(v_round) ELSE 0 END,
            'credit', CASE WHEN (v_line_side = 'debit') = (v_round > 0) THEN 0 ELSE abs(v_round) END));
    END IF;

    -- counter (party) line for the document total
    v_out := v_out || jsonb_build_array(jsonb_build_object(
        'account', COALESCE(NULLIF(p_counter_account, ''), CASE p_kind WHEN 'sale' THEN 'sundry_debtors'
                                                                       WHEN 'credit_note' THEN 'sundry_debtors'
                                                                       WHEN 'expense' THEN 'cash'
                                                                       ELSE 'sundry_creditors' END),
        'debit',  CASE WHEN v_line_side = 'credit' THEN v_total ELSE 0 END,
        'credit', CASE WHEN v_line_side = 'debit'  THEN v_total ELSE 0 END,
        'party_type', p_party_type, 'party_id', p_party_id, 'party_name', p_party_name));

    RETURN accounting__post_entry(v_voucher, p_source_type, p_source_id, p_entry_date, p_narration, v_out, p_created_by);
END;
$$;
