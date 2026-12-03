-- ==========================================
-- Function: accounting__seed_asset_categories()
-- Default fixed-asset categories with their depreciation defaults. Idempotent: inserts missing codes only,
-- never overwrites a row (an admin's edited rate stays as edited).
--
-- SOURCES (primary, official; fetched 2026-11-25 with a real browser):
--   it_wdv_rate_pct  = Income-tax Rules, 2026, APPENDIX I (see rule 25) "Table of rates at which depreciation
--                      is admissible" (% of written down value), Central Board of Direct Taxes,
--                      https://incometaxindia.gov.in/w/appendix-i-1 (page "Upload Date 05/05/2026").
--                      Entries quoted as "IT App.I <Part> <item>". The identical rates for these entries appear
--                      in the Income-tax Rules, 1962 New Appendix I: https://incometaxindia.gov.in/w/new-appendix-i
--   useful_life_years = Companies Act, 2013, SCHEDULE II (see section 123), PART 'C' "useful lives of various
--                      tangible assets", Ministry of Corporate Affairs consolidated Act PDF ("Last update
--                      29-7-2022", pages 277-282): https://www.mca.gov.in/content/dam/mca/pdf/CompaniesAct2013.pdf
--                      cross-checked with the CBDT copy https://incometaxindia.gov.in/w/schedule-ii .
--                      Entries quoted as "Sch.II C <item>".
--   Schedule II Part A para 3(i): residual value "shall not be more than five per cent of the original cost";
--   Part A para 3(ii): intangible assets follow the accounting standards (no Part C life) -> life left NULL.
--   Schedule II Part C Note 2: depreciation pro rata from the date of addition / up to the date of sale.
--
-- CLASSIFICATION NOTE: where an asset type is not named in Appendix I (office equipment, two-wheelers, goods
-- vehicles not on hire, lab and medical equipment) it is mapped to III(1) "Machinery and plant other than ..."
-- at 15%. That mapping is this package's default, flagged "(general P&M)" in source_note; the tenant's CA
-- should confirm it and may change it with accounting_upsert_asset_category. These are BOOK depreciation defaults;
-- the income-tax block-of-assets computation (incl. any part-year rule) is NOT done by this package.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__seed_asset_categories()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    INSERT INTO accounting_asset_categories (code, name, is_depreciable, it_wdv_rate_pct, useful_life_years, source_note, is_system, created_by)
    SELECT v.code, v.name, v.dep, v.rate, v.life, v.note, true, 'system'
      FROM (VALUES
        ('LAND', 'Land', false, NULL::NUMERIC, NULL::NUMERIC,
            'Not depreciated: land is not listed in IT App.I or Sch.II C'),
        ('BUILDING_RESIDENTIAL', 'Building used mainly for residence (RCC frame)', true, 5, 60,
            'IT App.I Part A I(1): 5%; Sch.II C I(a): 60 years'),
        ('BUILDING_RCC', 'Building - shop, office, godown (RCC frame)', true, 10, 60,
            'IT App.I Part A I(2): 10%; Sch.II C I(a): 60 years'),
        ('BUILDING_NON_RCC', 'Building - other than RCC frame', true, 10, 30,
            'IT App.I Part A I(2): 10%; Sch.II C I(b): 30 years'),
        ('FACTORY_BUILDING', 'Factory building', true, 10, 30,
            'IT App.I Part A I(2): 10%; Sch.II C I(c): 30 years'),
        ('TEMPORARY_STRUCTURE', 'Purely temporary structure (e.g. wooden)', true, 40, 3,
            'IT App.I Part A I(4): 40%; Sch.II C I(e): 3 years'),
        ('FURNITURE_GENERAL', 'Furniture and fittings (general)', true, 10, 10,
            'IT App.I Part A II: 10%; Sch.II C V(i): 10 years'),
        ('FURNITURE_HOSPITALITY_EDU', 'Furniture and fittings - hotels, restaurants, schools, colleges, libraries', true, 10, 8,
            'IT App.I Part A II: 10%; Sch.II C V(ii): 8 years'),
        ('ELECTRICAL_FITTINGS', 'Electrical installations and fittings (wiring, switches, fans)', true, 10, 10,
            'IT App.I Part A II with Note 5 (electrical fittings): 10%; Sch.II C XIV: 10 years'),
        ('PLANT_MACHINERY_GENERAL', 'Plant and machinery (general)', true, 15, 15,
            'IT App.I Part A III(1): 15%; Sch.II C IV(i)(a): 15 years'),
        ('OFFICE_EQUIPMENT', 'Office equipment', true, 15, 5,
            'IT App.I Part A III(1) (general P&M): 15%; Sch.II C XI: 5 years'),
        ('COMPUTER_END_USER', 'Computers - desktops, laptops and other end-user devices', true, 40, 3,
            'IT App.I Part A III(5): 40%; Sch.II C XII(ii): 3 years'),
        ('COMPUTER_SERVER', 'Computers - servers and networks', true, 40, 6,
            'IT App.I Part A III(5): 40%; Sch.II C XII(i): 6 years'),
        ('COMPUTER_SOFTWARE', 'Computer software', true, 40, NULL,
            'IT App.I Part A III(5) (computers including software): 40%; intangible - Sch.II A 3(ii): set the useful life yourself'),
        ('MOTOR_CAR', 'Motor car (not used in a hire business)', true, 15, 8,
            'IT App.I Part A III(2)(i): 15%; Sch.II C VI(3): 8 years'),
        ('TWO_WHEELER', 'Motor cycle, scooter, moped', true, 15, 10,
            'IT App.I Part A III(1) (general P&M): 15%; Sch.II C VI(1): 10 years'),
        ('GOODS_VEHICLE', 'Motor lorry or bus (not used in a hire business)', true, 15, 8,
            'IT App.I Part A III(1) (general P&M): 15%; Sch.II C VI(3): 8 years'),
        ('VEHICLE_ON_HIRE', 'Motor bus, lorry or taxi used in a business of running them on hire', true, 30, 6,
            'IT App.I Part A III(3)(ii): 30%; Sch.II C VI(2): 6 years'),
        ('ELECTRIC_VEHICLE', 'Electrically operated vehicle (battery or fuel-cell)', true, 40, 8,
            'IT App.I Part A III(7)(xiii)(o): 40%; Sch.II C VI(5): 8 years'),
        ('LAB_EQUIPMENT_GENERAL', 'Laboratory equipment (general)', true, 15, 10,
            'IT App.I Part A III(1) (general P&M): 15%; Sch.II C XIII(i): 10 years'),
        ('LAB_EQUIPMENT_EDU', 'Laboratory equipment used in educational institutions', true, 15, 5,
            'IT App.I Part A III(1) (general P&M): 15%; Sch.II C XIII(ii): 5 years'),
        ('MEDICAL_EQUIPMENT', 'Medical and diagnostic equipment (X-ray, ultrasound, ECG monitors)', true, 15, 13,
            'IT App.I Part A III(1) (general P&M; life-saving items listed in III(3)(x) are 40%): 15%; Sch.II C IV(ii)(i)(1): 13 years'),
        ('LIBRARY_BOOKS', 'Books (profession or lending library)', true, 40, NULL,
            'IT App.I Part A III(8): 40%; not in Sch.II C - set the useful life yourself'),
        ('INTANGIBLE_RIGHTS', 'Know-how, patents, copyrights, trademarks, licences, franchises', true, 25, NULL,
            'IT App.I Part B: 25%; intangible - Sch.II A 3(ii): set the useful life yourself')
      ) AS v(code, name, dep, rate, life, note)
     WHERE NOT EXISTS (SELECT 1 FROM accounting_asset_categories c WHERE c.code = v.code);
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;
