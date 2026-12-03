-- ==========================================
-- Function: accounting_dispose_asset(asset_code, disposal_date, sale_amount?, received_account?, ...)
-- Sell, scrap or discard an asset. Depreciation for the part year up to and including the disposal date is
-- charged (Companies Act 2013 Schedule II, Part C, Note 2), then one entry removes the asset:
--   Dr depreciation            part-year depreciation
--   Dr accumulated_depreciation all depreciation charged before this year's part (incl. opening)
--   Dr received_account         sale_amount + GST (default 'cash'; a bank code or 'sundry_debtors')
--   Cr the asset's ledger       cost (asset_account_id: fixed_assets unless registered to another fixed-asset account)
--   Cr output CGST / SGST / IGST the GST charged on the sale, when given
--   Cr gain_on_asset_sale  or  Dr loss_on_asset_sale   sale_amount - book value at disposal
-- source ('asset_disposal', asset_code). sale_amount 0 = scrapped / discarded (the whole book value is a loss).
-- Refused (BK009) when a depreciation run is active for the disposal year or a later one (reverse it first),
-- and (BK010) when the previous year's depreciation has not been run.
-- Idempotent: a disposed asset returns status 'existing' for the same date and amount, BK009 otherwise.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_dispose_asset(
    p_asset_code TEXT,
    p_disposal_date DATE,
    p_sale_amount NUMERIC DEFAULT 0,
    p_received_account TEXT DEFAULT 'cash',
    p_cgst NUMERIC DEFAULT 0,
    p_sgst NUMERIC DEFAULT 0,
    p_igst NUMERIC DEFAULT 0,
    p_party_name TEXT DEFAULT NULL,
    p_party_id TEXT DEFAULT NULL,
    p_narration TEXT DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_a accounting_assets%ROWTYPE;
    v_fy RECORD;
    v_sale NUMERIC := COALESCE(p_sale_amount, 0);
    v_cgst NUMERIC := COALESCE(p_cgst, 0);
    v_sgst NUMERIC := COALESCE(p_sgst, 0);
    v_igst NUMERIC := COALESCE(p_igst, 0);
    v_blocking TEXT;
    v_calc RECORD;
    v_has_calc BOOLEAN := false;
    v_part NUMERIC := 0;
    v_bv_start NUMERIC;
    v_bv_end NUMERIC;
    v_accum_before NUMERIC;
    v_diff NUMERIC;
    v_post JSON;
    v_entry_id BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:depreciation', 0));
    SELECT * INTO v_a FROM accounting_assets WHERE asset_code = btrim(p_asset_code) FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: no asset %', p_asset_code USING ERRCODE = 'BK006';
    END IF;
    IF v_a.status = 'void' THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: asset % is void', v_a.asset_code USING ERRCODE = 'BK009';
    END IF;
    IF v_a.status = 'disposed' THEN
        IF v_a.disposal_date = p_disposal_date AND v_a.disposal_amount = v_sale THEN
            RETURN json_build_object('status', 'existing', 'asset_code', v_a.asset_code, 'entry_id', v_a.disposal_entry_id);
        END IF;
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: asset % was already disposed on % for %', p_asset_code, v_a.disposal_date, v_a.disposal_amount
            USING ERRCODE = 'BK009';
    END IF;
    IF p_disposal_date IS NULL OR p_disposal_date < v_a.put_to_use_date OR p_disposal_date <= v_a.opening_as_of THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: disposal date is required, not before the put-to-use date % and after the opening date %',
                        v_a.put_to_use_date, v_a.opening_as_of
            USING ERRCODE = 'BK006';
    END IF;
    IF least(v_sale, v_cgst, v_sgst, v_igst) < 0 OR v_sale <> round(v_sale, 2) OR v_cgst <> round(v_cgst, 2)
       OR v_sgst <> round(v_sgst, 2) OR v_igst <> round(v_igst, 2) OR (v_igst > 0 AND v_cgst + v_sgst > 0) THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: sale amount and GST must be non-negative, 2 decimals, IGST or CGST+SGST' USING ERRCODE = 'BK006';
    END IF;

    SELECT * INTO v_fy FROM accounting_fy_bounds(p_disposal_date);
    SELECT string_agg(fy_label, ', ' ORDER BY fy_start) INTO v_blocking
      FROM accounting_depreciation_runs WHERE reversed_at IS NULL AND fy_end >= v_fy.fy_start;
    IF v_blocking IS NOT NULL AND v_a.method <> 'NONE' THEN
        RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: depreciation is already run for % (covering the disposal year); reverse it first', v_blocking
            USING ERRCODE = 'BK009';
    END IF;

    v_bv_start := accounting__asset_book_value(v_a.id, v_fy.fy_start);
    IF v_a.method <> 'NONE' AND accounting__asset_dep_start(v_a.put_to_use_date, v_a.opening_as_of) <= p_disposal_date THEN
        PERFORM accounting__asset_assert_continuity(v_fy.fy_start, ARRAY[v_a.id]);
        SELECT * INTO v_calc FROM accounting__depreciation_calc(v_fy.fy_start, v_fy.fy_end, ARRAY[v_a.id], p_disposal_date);
        v_part := v_calc.depreciation;
        v_has_calc := true;
    END IF;
    v_bv_end := v_bv_start - v_part;
    v_accum_before := v_a.cost - v_bv_start;
    v_diff := v_sale - v_bv_end;

    v_post := accounting__post_entry('asset_disposal', 'asset_disposal', v_a.asset_code, p_disposal_date,
        COALESCE(p_narration, 'Disposal of fixed asset ' || v_a.asset_code || ' - ' || v_a.name),
        jsonb_build_array(
            jsonb_build_object('account', 'depreciation', 'debit', v_part),
            jsonb_build_object('account', 'accumulated_depreciation', 'debit', v_accum_before),
            jsonb_build_object('account', COALESCE(p_received_account, 'cash'), 'debit', v_sale + v_cgst + v_sgst + v_igst,
                               'party_type', 'customer', 'party_id', p_party_id, 'party_name', p_party_name),
            jsonb_build_object('account_id', v_a.asset_account_id, 'credit', v_a.cost),
            jsonb_build_object('account', 'output_cgst', 'credit', v_cgst),
            jsonb_build_object('account', 'output_sgst', 'credit', v_sgst),
            jsonb_build_object('account', 'output_igst', 'credit', v_igst),
            jsonb_build_object('account', 'gain_on_asset_sale', 'credit', greatest(v_diff, 0)),
            jsonb_build_object('account', 'loss_on_asset_sale', 'debit', greatest(-v_diff, 0))),
        p_created_by);
    v_entry_id := (v_post->>'entry_id')::BIGINT;

    IF v_has_calc THEN
        INSERT INTO accounting_asset_depreciation (asset_id, run_id, kind, fy_label, period_from, period_to, days_used, days_in_fy,
                                              method, rate_or_life, opening_book_value, depreciation, closing_book_value)
        VALUES (v_a.id, NULL, 'disposal', v_fy.fy_label, v_calc.period_from, v_calc.period_to, v_calc.days_used, v_calc.days_in_fy,
                v_calc.method, v_calc.rate_or_life, v_calc.opening_book_value, v_part, v_bv_end);
    END IF;

    UPDATE accounting_assets
       SET status = 'disposed', disposal_date = p_disposal_date, disposal_amount = v_sale, disposal_entry_id = v_entry_id,
           updated_by = p_created_by
     WHERE id = v_a.id;

    RETURN json_build_object('status', 'disposed', 'asset_code', v_a.asset_code, 'entry_id', v_entry_id,
                             'part_year_depreciation', v_part, 'book_value_at_disposal', v_bv_end,
                             'sale_amount', v_sale, 'gain_or_loss', v_diff);
END;
$$;
