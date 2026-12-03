-- ==========================================
-- Function: accounting__assert_app_source_type(source_type)
-- The source types the package itself writes ('reversal', 'depreciation_run', 'asset_purchase',
-- 'asset_disposal') are reserved: an app posting with one of them could collide with, or be mistaken for,
-- a package entry. Raises BK006.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__assert_app_source_type(p_source_type TEXT)
RETURNS VOID
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF p_source_type IN ('reversal', 'depreciation_run', 'asset_purchase', 'asset_disposal') THEN
        RAISE EXCEPTION 'ACCOUNTING_INVALID_INPUT: source type % is reserved for the accounting package', p_source_type
            USING ERRCODE = 'BK006';
    END IF;
END;
$$;
