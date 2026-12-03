-- ==========================================
-- Function: accounting_add_asset(...)
-- Register a fixed asset. Method / rate / life default from the settings and the category:
--   method NULL -> accounting_settings.default_depreciation_method when the category supports it (WDV needs an
--   Income-tax rate, SLM a useful life), else whichever the category supports, else BK006 (pass them).
--   Non-depreciable category (land) -> 'NONE'.
--   NOTE: WDV at the Income-tax rate pro rata by days is a SIMPLIFIED book method (common for non-company
--   businesses); it is neither the Schedule II computation nor the income-tax block computation. Companies
--   should set default_depreciation_method = 'SLM' (Schedule II useful lives).
-- p_asset_account: the fixed-asset ledger holding the cost (default 'fixed_assets'); disposal credits it.
-- The asset must be posted when it carries opening accumulated depreciation (p_credit_account required).
-- An asset in use before the books' first depreciation year must come with opening figures (BK009).
--   residual NULL -> SLM: 5% of cost (the Companies Act Schedule II Part A 3(i) ceiling); WDV / NONE: 0.
-- Posting (optional): p_credit_account = where the money came from ('bank', 'cash', 'sundry_creditors',
--   or 'opening_balance_equity' for an asset brought in at the start of the books). Then posts
--   Dr fixed_assets (cost) / Cr accumulated_depreciation (opening accumulated, if any) / Cr p_credit_account,
--   source ('asset_purchase', asset_code). Leave it NULL when the purchase was already posted through
--   accounting_post_purchase_bill with the line account 'fixed_assets' (no double posting).
-- An existing asset brought in mid-life: p_opening_accumulated_depreciation + p_opening_as_of (the date the
--   opening figure is as of); depreciation starts the next day.
-- Idempotent on asset_code (same code + same cost returns 'existing'; a different cost raises BK009).
-- Refused when a depreciation run already covers the asset's first depreciation day (BK009): reverse that
-- run first, or bring the asset in with opening figures as of that run's year end.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting_add_asset(
    p_asset_code TEXT,
    p_name TEXT,
    p_category_code TEXT,
    p_purchase_date DATE,
    p_put_to_use_date DATE,
    p_cost NUMERIC,
    p_vendor_name TEXT DEFAULT NULL,
    p_location TEXT DEFAULT NULL,
    p_notes TEXT DEFAULT NULL,
    p_method TEXT DEFAULT NULL,
    p_wdv_rate_pct NUMERIC DEFAULT NULL,
    p_useful_life_years NUMERIC DEFAULT NULL,
    p_residual_value NUMERIC DEFAULT NULL,
    p_credit_account TEXT DEFAULT NULL,
    p_opening_accumulated_depreciation NUMERIC DEFAULT 0,
    p_opening_as_of DATE DEFAULT NULL,
    p_created_by TEXT DEFAULT NULL,
    p_asset_account TEXT DEFAULT 'fixed_assets'
)
RETURNS JSON
LANGUAGE plpgsql
AS $$
DECLARE
    v_asset_account BIGINT;
    v_floor DATE;
    v_cat accounting_asset_categories%ROWTYPE;
    v_existing accounting_assets%ROWTYPE;
    v_method TEXT := upper(NULLIF(btrim(p_method), ''));
    v_rate NUMERIC := p_wdv_rate_pct;
    v_life NUMERIC := p_useful_life_years;
    v_residual NUMERIC := p_residual_value;
    v_opening NUMERIC := COALESCE(p_opening_accumulated_depreciation, 0);
    v_dep_start DATE;
    v_blocking TEXT;
    v_asset_id BIGINT;
    v_post JSON;
    v_entry_id BIGINT;
BEGIN
    PERFORM accounting_ensure_setup();
    IF p_asset_code IS NULL OR btrim(p_asset_code) = '' OR p_name IS NULL OR btrim(p_name) = '' THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: asset code and name are required' USING ERRCODE = 'BK006';
    END IF;
    IF p_cost IS NULL OR p_cost <= 0 OR p_cost <> round(p_cost, 2) THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: asset cost must be above 0 with at most 2 decimals' USING ERRCODE = 'BK006';
    END IF;
    IF p_purchase_date IS NULL OR p_put_to_use_date IS NULL OR p_put_to_use_date < p_purchase_date THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: purchase date and put-to-use date are required, put-to-use not before purchase' USING ERRCODE = 'BK006';
    END IF;
    IF v_opening < 0 OR v_opening <> round(v_opening, 2) OR (v_opening > 0 AND p_opening_as_of IS NULL) THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: opening accumulated depreciation needs a non-negative amount and its as-of date' USING ERRCODE = 'BK006';
    END IF;
    IF v_opening > 0 AND p_credit_account IS NULL THEN
        -- the opening accumulated depreciation must be in the books, or a later disposal leaves the
        -- accumulated depreciation ledger wrong
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: an asset with opening accumulated depreciation must be posted: pass credit_account (e.g. opening_balance_equity) and do not repeat it in the opening journal'
            USING ERRCODE = 'BK006';
    END IF;
    IF p_opening_as_of IS NOT NULL AND p_opening_as_of < p_put_to_use_date THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: opening figures cannot be as of a date before the asset was put to use' USING ERRCODE = 'BK006';
    END IF;
    v_asset_account := accounting__account_id(COALESCE(NULLIF(p_asset_account, ''), 'fixed_assets'));
    IF NOT EXISTS (SELECT 1 FROM accounting_accounts WHERE id = v_asset_account AND account_group = 'fixed_asset' AND system_key IS DISTINCT FROM 'accumulated_depreciation') THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: % is not a fixed-asset account', p_asset_account USING ERRCODE = 'BK006';
    END IF;

    -- one register change or depreciation run at a time
    PERFORM pg_advisory_xact_lock(hashtextextended('accounting:depreciation', 0));

    SELECT * INTO v_existing FROM accounting_assets WHERE asset_code = btrim(p_asset_code);
    IF FOUND THEN
        IF v_existing.cost = p_cost THEN
            RETURN json_build_object('status', 'existing', 'asset_id', v_existing.id, 'asset_code', v_existing.asset_code,
                                     'purchase_entry_id', v_existing.purchase_entry_id);
        END IF;
        RAISE EXCEPTION 'ACCOUNTING_ASSET_EXISTS: asset % is already registered with cost %', p_asset_code, v_existing.cost USING ERRCODE = 'BK009';
    END IF;

    SELECT * INTO v_cat FROM accounting_asset_categories WHERE code = p_category_code AND is_active;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: no active asset category %', p_category_code USING ERRCODE = 'BK006';
    END IF;

    IF NOT v_cat.is_depreciable THEN
        IF v_method IS NOT NULL AND v_method <> 'NONE' THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: category % is not depreciable', p_category_code USING ERRCODE = 'BK006';
        END IF;
        v_method := 'NONE';
    END IF;
    IF v_method IS NULL THEN
        -- the tenant's default (accounting_settings.default_depreciation_method), else whichever the category supports
        SELECT CASE WHEN s.default_depreciation_method = 'SLM' AND COALESCE(v_life, v_cat.useful_life_years) IS NOT NULL THEN 'SLM'
                    WHEN s.default_depreciation_method = 'WDV' AND COALESCE(v_rate, v_cat.it_wdv_rate_pct) IS NOT NULL THEN 'WDV'
                    WHEN COALESCE(v_rate, v_cat.it_wdv_rate_pct) IS NOT NULL THEN 'WDV'
                    WHEN COALESCE(v_life, v_cat.useful_life_years) IS NOT NULL THEN 'SLM' END
          INTO v_method
          FROM accounting_settings s WHERE s.id = 1;
        IF v_method IS NULL THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: category % has no default rate or life; pass the method and its rate / life', p_category_code
                USING ERRCODE = 'BK006';
        END IF;
    END IF;
    IF v_method NOT IN ('WDV', 'SLM', 'NONE') THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: method must be WDV, SLM or NONE' USING ERRCODE = 'BK006';
    END IF;
    IF v_method = 'WDV' THEN
        v_rate := COALESCE(v_rate, v_cat.it_wdv_rate_pct);
        IF v_rate IS NULL THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: WDV needs a rate (category % has none)', p_category_code USING ERRCODE = 'BK006';
        END IF;
        v_residual := COALESCE(v_residual, 0);
    ELSIF v_method = 'SLM' THEN
        v_life := COALESCE(v_life, v_cat.useful_life_years);
        IF v_life IS NULL THEN
            RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: SLM needs a useful life (category % has none)', p_category_code USING ERRCODE = 'BK006';
        END IF;
        v_residual := COALESCE(v_residual, round(p_cost * 0.05, 2));
    ELSE
        v_rate := NULL;
        v_life := NULL;
        v_residual := 0;
    END IF;
    IF v_residual < 0 OR v_residual <> round(v_residual, 2) OR v_residual + v_opening > p_cost THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: residual value + opening accumulated depreciation cannot exceed the cost' USING ERRCODE = 'BK006';
    END IF;

    -- a run that already covers the asset's first depreciation day would silently miss it
    v_dep_start := accounting__asset_dep_start(p_put_to_use_date, p_opening_as_of);
    IF v_method <> 'NONE' THEN
        SELECT string_agg(r.fy_label, ', ' ORDER BY r.fy_start) INTO v_blocking
          FROM accounting_depreciation_runs r WHERE r.reversed_at IS NULL AND r.fy_end >= v_dep_start;
        IF v_blocking IS NOT NULL THEN
            RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: depreciation is already run for % which covers %; reverse that run first or add the asset with opening figures as of its year end',
                            v_blocking, v_dep_start
                USING ERRCODE = 'BK009';
        END IF;
        -- an asset already in use before the books' first depreciation year needs opening figures, or the
        -- year-by-year continuity check would block every later run (BK010) for all assets.
        -- First depreciation year = the earliest active run's year; with no run yet, the year of the books'
        -- earliest entry, but never later than the previous financial year.
        SELECT min(r.fy_start) INTO v_floor FROM accounting_depreciation_runs r WHERE r.reversed_at IS NULL;
        IF v_floor IS NULL THEN
            SELECT least(
                       (SELECT b.fy_start FROM accounting_fy_bounds((SELECT min(e.entry_date) FROM accounting_journal_entries e)) b
                         WHERE EXISTS (SELECT 1 FROM accounting_journal_entries)),
                       (SELECT b.fy_start FROM accounting_fy_bounds((SELECT c.fy_start FROM accounting_fy_bounds(accounting__today()) c) - 1) b))
              INTO v_floor;
        END IF;
        IF v_dep_start < v_floor THEN
            RAISE EXCEPTION 'ACCOUNTING_ASSET_LOCKED: % was in use before % (the first financial year the books depreciate); register it with opening accumulated depreciation as of %',
                            p_asset_code, v_floor, v_floor - 1
                USING ERRCODE = 'BK009';
        END IF;
    END IF;

    -- post first: purchase_entry_id is immutable once the asset row exists (accounting__assets_guard)
    IF p_credit_account IS NOT NULL THEN
        -- an opening asset is posted on its opening date (the books' start), not years back on its purchase date
        v_post := accounting__post_entry('asset_purchase', 'asset_purchase', btrim(p_asset_code), COALESCE(p_opening_as_of, p_purchase_date),
            'Fixed asset ' || btrim(p_asset_code) || ' - ' || btrim(p_name),
            jsonb_build_array(
                jsonb_build_object('account_id', v_asset_account, 'debit', p_cost),
                jsonb_build_object('account', 'accumulated_depreciation', 'credit', v_opening),
                jsonb_build_object('account', p_credit_account, 'credit', p_cost - v_opening,
                                   'party_type', 'supplier', 'party_name', p_vendor_name)),
            p_created_by);
        v_entry_id := (v_post->>'entry_id')::BIGINT;
    END IF;

    INSERT INTO accounting_assets (asset_code, name, category_id, purchase_date, put_to_use_date, cost, vendor_name, location, notes,
                              method, wdv_rate_pct, useful_life_years, residual_value, opening_accumulated_depreciation,
                              opening_as_of, asset_account_id, purchase_entry_id, created_by, updated_by)
    VALUES (btrim(p_asset_code), btrim(p_name), v_cat.id, p_purchase_date, p_put_to_use_date, p_cost, p_vendor_name, p_location,
            p_notes, v_method, v_rate, v_life, v_residual, v_opening, p_opening_as_of, v_asset_account, v_entry_id,
            p_created_by, p_created_by)
    RETURNING id INTO v_asset_id;

    RETURN json_build_object('status', 'created', 'asset_id', v_asset_id, 'asset_code', btrim(p_asset_code),
                             'method', v_method, 'wdv_rate_pct', v_rate, 'useful_life_years', v_life,
                             'residual_value', v_residual, 'purchase_entry_id', v_entry_id);
END;
$$;
