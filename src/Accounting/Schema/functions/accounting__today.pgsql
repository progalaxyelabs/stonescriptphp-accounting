-- ==========================================
-- Function: accounting__today()
-- "Today" for the books, in accounting_settings.timezone (default Asia/Kolkata) - never the database server's
-- zone. Every default date (report periods, reversal checks, the "year has ended" check) uses this.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__today()
RETURNS DATE
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_tz TEXT;
BEGIN
    SELECT timezone INTO v_tz FROM accounting_settings WHERE id = 1;
    RETURN (now() AT TIME ZONE COALESCE(v_tz, 'Asia/Kolkata'))::DATE;
END;
$$;
