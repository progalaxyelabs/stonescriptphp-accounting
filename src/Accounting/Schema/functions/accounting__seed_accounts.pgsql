-- ==========================================
-- Function: accounting__seed_accounts()
-- Default chart of accounts for an Indian small business (system accounts). Idempotent: inserts only the
-- system_keys that are missing, never touches an existing row (a renamed system account keeps its name).
-- The posting functions refer to accounts by these system_keys (e.g. 'sales', 'output_cgst').
-- Add rows here (new system_key) and bump the version in accounting_ensure_setup to roll them out.
-- ==========================================
CREATE OR REPLACE FUNCTION accounting__seed_accounts()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    INSERT INTO accounting_accounts (system_key, code, name, account_type, account_group, is_system, created_by)
    SELECT v.system_key, v.code, v.name, v.account_type, v.account_group, true, 'system'
      FROM (VALUES
        -- assets
        ('cash',                     '1100', 'Cash in hand',                                 'asset',     'cash'),
        ('bank',                     '1200', 'Bank account',                                 'asset',     'bank'),
        ('sundry_debtors',           '1300', 'Sundry debtors (customers)',                   'asset',     'debtors'),
        ('stock_in_hand',            '1400', 'Stock in hand',                                'asset',     'current_asset'),
        ('loans_advances_given',     '1500', 'Loans and advances given',                     'asset',     'current_asset'),
        ('input_cgst',               '1610', 'Input CGST',                                   'asset',     'tax_asset'),
        ('input_sgst',               '1611', 'Input SGST / UTGST',                           'asset',     'tax_asset'),
        ('input_igst',               '1612', 'Input IGST',                                   'asset',     'tax_asset'),
        ('input_cess',               '1613', 'Input GST compensation cess',                  'asset',     'tax_asset'),
        ('tds_receivable',           '1620', 'TDS receivable',                               'asset',     'tax_asset'),
        ('fixed_assets',             '1700', 'Fixed assets (at cost)',                       'asset',     'fixed_asset'),
        ('accumulated_depreciation', '1710', 'Accumulated depreciation',                     'asset',     'fixed_asset'),
        -- liabilities
        ('sundry_creditors',         '2100', 'Sundry creditors (suppliers)',                 'liability', 'creditors'),
        ('customer_advances',        '2200', 'Advances from customers',                      'liability', 'current_liability'),
        ('salary_payable',           '2210', 'Salaries payable',                             'liability', 'current_liability'),
        ('output_cgst',              '2310', 'Output CGST',                                  'liability', 'tax_liability'),
        ('output_sgst',              '2311', 'Output SGST / UTGST',                          'liability', 'tax_liability'),
        ('output_igst',              '2312', 'Output IGST',                                  'liability', 'tax_liability'),
        ('output_cess',              '2313', 'Output GST compensation cess',                 'liability', 'tax_liability'),
        ('gst_rcm_payable',          '2320', 'GST payable on reverse charge (RCM)',          'liability', 'tax_liability'),
        ('tds_payable',              '2330', 'TDS payable',                                  'liability', 'tax_liability'),
        ('loans_borrowed',           '2400', 'Loans borrowed',                               'liability', 'loan'),
        -- equity
        ('capital',                  '3100', 'Capital account',                              'equity',    'capital'),
        ('drawings',                 '3110', 'Drawings',                                     'equity',    'capital'),
        ('opening_balance_equity',   '3120', 'Opening balance difference',                   'equity',    'capital'),
        ('retained_earnings',        '3200', 'Profit and loss account (retained earnings)',  'equity',    'reserves'),
        -- income
        ('sales',                    '4100', 'Sales',                                        'income',    'direct_income'),
        ('sales_returns',            '4110', 'Sales returns',                                'income',    'direct_income'),
        ('service_income',           '4120', 'Service income',                               'income',    'direct_income'),
        ('other_income',             '4200', 'Other income',                                 'income',    'indirect_income'),
        ('interest_income',          '4210', 'Interest received',                            'income',    'indirect_income'),
        ('discount_received',        '4220', 'Discount received',                            'income',    'indirect_income'),
        ('gain_on_asset_sale',       '4230', 'Profit on sale of fixed assets',               'income',    'indirect_income'),
        -- expenses
        ('purchases',                '5100', 'Purchases',                                    'expense',   'direct_expense'),
        ('purchase_returns',         '5110', 'Purchase returns',                             'expense',   'direct_expense'),
        ('freight_inward',           '5120', 'Freight inward',                               'expense',   'direct_expense'),
        ('salaries',                 '6100', 'Salaries and wages',                           'expense',   'indirect_expense'),
        ('rent',                     '6110', 'Rent',                                         'expense',   'indirect_expense'),
        ('electricity',              '6120', 'Electricity',                                  'expense',   'indirect_expense'),
        ('water',                    '6125', 'Water charges',                                'expense',   'indirect_expense'),
        ('telephone_internet',       '6130', 'Telephone and internet',                       'expense',   'indirect_expense'),
        ('transport',                '6140', 'Transport and conveyance',                     'expense',   'indirect_expense'),
        ('repairs_maintenance',      '6150', 'Repairs and maintenance',                      'expense',   'indirect_expense'),
        ('insurance',                '6160', 'Insurance',                                    'expense',   'indirect_expense'),
        ('professional_fees',        '6170', 'Professional fees',                            'expense',   'indirect_expense'),
        ('office_expenses',          '6180', 'Office expenses',                              'expense',   'indirect_expense'),
        ('printing_stationery',      '6185', 'Printing and stationery',                      'expense',   'indirect_expense'),
        ('advertising',              '6190', 'Advertising and marketing',                    'expense',   'indirect_expense'),
        ('travel',                   '6200', 'Travel',                                       'expense',   'indirect_expense'),
        ('bank_charges',             '6210', 'Bank charges',                                 'expense',   'indirect_expense'),
        ('interest_expense',         '6220', 'Interest paid',                                'expense',   'indirect_expense'),
        ('discount_allowed',         '6230', 'Discount allowed',                             'expense',   'indirect_expense'),
        ('bad_debts',                '6240', 'Bad debts written off',                        'expense',   'indirect_expense'),
        ('depreciation',             '6250', 'Depreciation',                                 'expense',   'indirect_expense'),
        ('loss_on_asset_sale',       '6260', 'Loss on sale of fixed assets',                 'expense',   'indirect_expense'),
        ('general_expenses',         '6900', 'General expenses',                             'expense',   'indirect_expense'),
        ('round_off',                '6990', 'Round off',                                    'expense',   'indirect_expense')
      ) AS v(system_key, code, name, account_type, account_group)
     WHERE NOT EXISTS (SELECT 1 FROM accounting_accounts a WHERE a.system_key = v.system_key)
       AND NOT EXISTS (SELECT 1 FROM accounting_accounts a WHERE a.code = v.code);
    GET DIAGNOSTICS v_count = ROW_COUNT;

    -- A tenant account that already took one of the template codes blocks that system account: say so loudly
    -- instead of leaving the posting functions to fail later with "account not found".
    IF EXISTS (
        SELECT 1 FROM (VALUES ('cash'), ('bank'), ('sundry_debtors'), ('sundry_creditors'), ('sales'), ('purchases'),
                              ('output_cgst'), ('output_sgst'), ('output_igst'), ('input_cgst'), ('input_sgst'), ('input_igst'),
                              ('fixed_assets'), ('accumulated_depreciation'), ('depreciation'), ('round_off')) k(key)
         WHERE NOT EXISTS (SELECT 1 FROM accounting_accounts a WHERE a.system_key = k.key)
    ) THEN
        RAISE EXCEPTION 'ACCOUNTING_SETUP_FAILED: a core system account could not be created because its code is already used by a tenant account'
            USING ERRCODE = 'BK006';
    END IF;
    RETURN v_count;
END;
$$;
