import test from 'node:test';
import assert from 'node:assert/strict';
import {
  BOOKKEEPING_TEMPLATES,
  TEMPLATE_GROUPS,
  getAvailableTemplates,
  searchTemplates,
  resolveBookkeepingTemplate,
  calculateInventoryAdjustment,
  calculateDepreciation,
  isValidBankAccountSelection,
  CASH_ACCOUNT_CODES,
} from '../src/bookkeepingTemplates.js';

test('Template Registry contains approved catalogue with 5 groups and valid classifications', () => {
  assert.equal(TEMPLATE_GROUPS.length, 5);
  assert.ok(!TEMPLATE_GROUPS.some((g) => g.id === 'pensjon'));
  assert.ok(BOOKKEEPING_TEMPLATES.length >= 17);

  BOOKKEEPING_TEMPLATES.forEach((tpl) => {
    assert.ok(tpl.id, 'template has id');
    assert.ok(['SIMPLE_AUTO', 'CONDITIONAL_AUTO', 'GUIDED_CALCULATION'].includes(tpl.kind), `valid kind for ${tpl.id}`);
    assert.ok(tpl.companyTypes.length > 0, `has companyTypes for ${tpl.id}`);
    assert.ok(tpl.debitAccount, `has debitAccount for ${tpl.id}`);
    assert.ok(tpl.creditAccount, `has creditAccount for ${tpl.id}`);
    assert.ok(tpl.label.no, `has norwegian label for ${tpl.id}`);
    assert.ok(tpl.label.en, `has english label for ${tpl.id}`);
    assert.ok(tpl.label.vi, `has vietnamese label for ${tpl.id}`);
  });
});

test('Company Profile Filtering: ENK vs AS', () => {
  const enkTemplates = getAvailableTemplates('ENK');
  const asTemplates = getAvailableTemplates('AS');

  // ENK templates must include Privatuttak, Innskudd fra eier, Forskuddsskatt ENK
  assert.ok(enkTemplates.some((t) => t.id === 'enk-privatuttak'));
  assert.ok(enkTemplates.some((t) => t.id === 'enk-innskudd-eier'));
  assert.ok(enkTemplates.some((t) => t.id === 'enk-forskuddsskatt'));

  // Neither ENK nor AS templates may include pension templates (deferred to Lønn module)
  assert.ok(!enkTemplates.some((t) => t.id === 'pension-enk-eier'));
  assert.ok(!enkTemplates.some((t) => t.id === 'pension-otp-ansatte'));
  assert.ok(!enkTemplates.some((t) => t.id === 'pension-betaling-faktura'));
  assert.ok(!asTemplates.some((t) => t.id === 'pension-enk-eier'));
  assert.ok(!asTemplates.some((t) => t.id === 'pension-otp-ansatte'));
  assert.ok(!asTemplates.some((t) => t.id === 'pension-betaling-faktura'));

  // ENK templates must NOT include AS-only templates
  assert.ok(!enkTemplates.some((t) => t.id === 'as-forskuddsskatt'));
  assert.ok(!enkTemplates.some((t) => t.id === 'as-laan-fra-eier'));
  assert.ok(!enkTemplates.some((t) => t.id === 'as-tilbakebetaling-eierlaan'));
  assert.ok(!enkTemplates.some((t) => t.id === 'as-privat-firmakort-aksjonaer'));

  // AS templates must include Forskuddsskatt AS, Lån fra eier, Aksjonærutlegg
  assert.ok(asTemplates.some((t) => t.id === 'as-forskuddsskatt'));
  assert.ok(asTemplates.some((t) => t.id === 'as-laan-fra-eier'));
  assert.ok(asTemplates.some((t) => t.id === 'as-tilbakebetaling-eierlaan'));
  assert.ok(asTemplates.some((t) => t.id === 'as-privat-firmakort-aksjonaer'));

  // AS templates must NOT include ENK-only templates
  assert.ok(!asTemplates.some((t) => t.id === 'enk-privatuttak'));
  assert.ok(!asTemplates.some((t) => t.id === 'enk-innskudd-eier'));
  assert.ok(!asTemplates.some((t) => t.id === 'enk-forskuddsskatt'));

  // Both must include shared bank, cash, inventory, depreciation
  ['bank-uttak-kontanter', 'bank-gebyr', 'bank-renteinntekt', 'inventory-resale', 'depreciation-inventar'].forEach((id) => {
    assert.ok(enkTemplates.some((t) => t.id === id), `ENK includes ${id}`);
    assert.ok(asTemplates.some((t) => t.id === id), `AS includes ${id}`);
  });
});

test('Automatic Account Population: Standard ENK & AS templates resolve accounts & default bank', () => {
  const chartOfAccounts = [
    { code: '1250', name: 'Inventar' },
    { code: '1461', name: 'Innkjøpte varer for videresalg' },
    { code: '1574', name: 'Kortsiktig lån til aksjonær' },
    { code: '1901', name: 'Kontanter' },
    { code: '1920', name: 'Bankinnskudd' },
    { code: '1925', name: 'Driftskonto Sparekassen' },
    { code: '2055', name: 'Privatinnskudd' },
    { code: '2060', name: 'Privatuttak' },
    { code: '2070', name: 'Forskuddsskatt' },
    { code: '2400', name: 'Leverandørgjeld' },
    { code: '2540', name: 'Forskuddsskatt (AS)' },
    { code: '2915', name: 'Kortsiktig gjeld til eiere' },
    { code: '4390', name: 'Beholdningsendring varer' },
    { code: '5950', name: 'Obligatorisk tjenestepensjon' },
    { code: '5951', name: 'Egen pensjonsordning for ENK-eier' },
    { code: '6017', name: 'Avskrivning på inventar' },
    { code: '7770', name: 'Bank- og kortgebyr' },
    { code: '8051', name: 'Renteinntekt bankinnskudd' },
    { code: '8151', name: 'Rentekostnad banklån' },
  ];

  // 1. ENK with default bank 1920
  const enkProfile = {
    companyType: 'ENK',
    defaultBankAccount: '1920',
    bankAccounts: [{ accountCode: '1920', name: 'Bankinnskudd', isDefault: true }],
  };

  const privatuttak = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'enk-privatuttak');
  const res1 = resolveBookkeepingTemplate(privatuttak, enkProfile, chartOfAccounts);
  assert.equal(res1.debitAccount, '2060');
  assert.equal(res1.creditAccount, '1920');
  assert.equal(res1.vatCode, '0');
  assert.equal(res1.warnings.length, 0);

  const innskudd = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'enk-innskudd-eier');
  const res2 = resolveBookkeepingTemplate(innskudd, enkProfile, chartOfAccounts);
  assert.equal(res2.debitAccount, '1920');
  assert.equal(res2.creditAccount, '2055');

  const forskuddENK = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'enk-forskuddsskatt');
  const res3 = resolveBookkeepingTemplate(forskuddENK, enkProfile, chartOfAccounts);
  assert.equal(res3.debitAccount, '2070');
  assert.equal(res3.creditAccount, '1920');

  // 2. AS with custom default bank 1925 (not 1920!)
  const asProfile = {
    companyType: 'AS',
    defaultBankAccount: '1925',
    bankAccounts: [{ accountCode: '1925', name: 'Driftskonto Sparekassen', isDefault: true }],
  };

  const forskuddAS = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'as-forskuddsskatt');
  const resAS1 = resolveBookkeepingTemplate(forskuddAS, asProfile, chartOfAccounts);
  assert.equal(resAS1.debitAccount, '2540');
  assert.equal(resAS1.creditAccount, '1925'); // Must resolve to configured 1925, NOT hard-coded 1920!

  const bankFee = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'bank-gebyr');
  const resFee = resolveBookkeepingTemplate(bankFee, asProfile, chartOfAccounts);
  assert.equal(resFee.debitAccount, '7770');
  assert.equal(resFee.creditAccount, '1925');

  const cashWithdrawal = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'bank-uttak-kontanter');
  const resCash = resolveBookkeepingTemplate(cashWithdrawal, asProfile, chartOfAccounts);
  assert.equal(resCash.debitAccount, '1901');
  assert.equal(resCash.creditAccount, '1925');

  const interestIncome = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'bank-renteinntekt');
  const resInterest = resolveBookkeepingTemplate(interestIncome, asProfile, chartOfAccounts);
  assert.equal(resInterest.debitAccount, '1925');
  assert.equal(resInterest.creditAccount, '8051');

  const interestLoan = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'bank-rentekostnad-laan');
  const resLoan = resolveBookkeepingTemplate(interestLoan, asProfile, chartOfAccounts);
  assert.equal(resLoan.debitAccount, '8151');
  assert.equal(resLoan.creditAccount, '1925');
});

test('Account resolver falls back to legacy/equivalent accounts when primary sub-account is missing', () => {
  // Chart lacking 1461, 8051, 8151, 6017, 1901, 5950 but having 1460, 8050, 8150, 6000, 1900, 5420.
  // Round 3: 6000 is present in this chart on purpose — the depreciation
  // resolver must NOT fall back to it (6000 is buildings-only in both the
  // Core chart and Fiken's chart); the primary 6017 is reported instead,
  // with a missing-account warning.
  const legacyChart = [
    { code: '1250', name: 'Inventar' },
    { code: '1460', name: 'Innkjøpte varer for videresalg' },
    { code: '1900', name: 'Kontanter' },
    { code: '1920', name: 'Bankinnskudd' },
    { code: '4300', name: 'Innkjøp varer for videresalg' },
    { code: '5420', name: 'Pensjonskostnad' },
    { code: '6000', name: 'Avskrivning' },
    { code: '8050', name: 'Annen renteinntekt' },
    { code: '8150', name: 'Annen rentekostnad' },
  ];

  const profile = { companyType: 'ENK', defaultBankAccount: '1920', bankAccounts: [{ accountCode: '1920', isDefault: true }] };

  // 1461 fallback to 1460, 4390 fallback to 4300
  const invTpl = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'inventory-resale');
  const resInv = resolveBookkeepingTemplate(invTpl, profile, legacyChart);
  assert.equal(resInv.debitAccount, '1460');
  assert.equal(resInv.creditAccount, '4300');

  // 8051 fallback to 8050
  const rentTpl = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'bank-renteinntekt');
  const resRent = resolveBookkeepingTemplate(rentTpl, profile, legacyChart);
  assert.equal(resRent.creditAccount, '8050');

  // 8151 fallback to 8150
  const loanTpl = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'bank-rentekostnad-laan');
  const resLoan = resolveBookkeepingTemplate(loanTpl, profile, legacyChart);
  assert.equal(resLoan.debitAccount, '8150');

  // Round 3: no fallback to 6000 (buildings-only). The primary account is
  // kept and the missing account is surfaced as a warning instead of a
  // silent misclassification.
  const depTpl = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'depreciation-inventar');
  const resDep = resolveBookkeepingTemplate(depTpl, profile, legacyChart);
  assert.equal(resDep.debitAccount, '6017');
  assert.ok(resDep.warnings.some((w) => w.includes('6017')), 'Missing 6017 must be warned, not silently replaced by 6000');

  // 1901 fallback to 1900
  const cashTpl = BOOKKEEPING_TEMPLATES.find((t) => t.id === 'bank-uttak-kontanter');
  const resCash = resolveBookkeepingTemplate(cashTpl, profile, legacyChart);
  assert.equal(resCash.debitAccount, '1900');
});

test('Search functionality filters across names, synonyms, account codes and descriptions', () => {
  const enkList = getAvailableTemplates('ENK');

  // Search by synonym 'egenuttak'
  const match1 = searchTemplates(enkList, 'egenuttak', 'no');
  assert.ok(match1.some((t) => t.id === 'enk-privatuttak'));

  // Search by code '2060'
  const match2 = searchTemplates(enkList, '2060', 'no');
  assert.ok(match2.some((t) => t.id === 'enk-privatuttak'));

  // Search by keyword 'forskuddsskatt'
  const match3 = searchTemplates(enkList, 'forskuddsskatt', 'no');
  assert.ok(match3.some((t) => t.id === 'enk-forskuddsskatt'));
  assert.ok(!match3.some((t) => t.id === 'as-forskuddsskatt')); // AS should not be in ENK list

  // Search by keyword 'OTP' or 'pensjon' returns nothing (deferred to Lønn module)
  const match4 = searchTemplates(enkList, 'OTP', 'no');
  assert.equal(match4.length, 0);
  const matchPension = searchTemplates(enkList, 'pensjon', 'no');
  assert.equal(matchPension.length, 0);

  // Search by code '1461'
  const match5 = searchTemplates(enkList, '1461', 'no');
  assert.ok(match5.some((t) => t.id === 'inventory-resale'));
});

test('Regression: OTP and Pension templates are completely unavailable (DEFERRED_TO_LONN_MODULE)', () => {
  const enkTemplates = getAvailableTemplates('ENK');
  const asTemplates = getAvailableTemplates('AS');

  // Neither ENK nor AS should have any pension templates
  ['pension-otp-ansatte', 'pension-enk-eier', 'pension-betaling-faktura'].forEach((id) => {
    assert.equal(BOOKKEEPING_TEMPLATES.find((t) => t.id === id), undefined, `Template ${id} must not exist in registry`);
    assert.ok(!enkTemplates.some((t) => t.id === id), `ENK must not include ${id}`);
    assert.ok(!asTemplates.some((t) => t.id === id), `AS must not include ${id}`);
  });

  // Searching for pension keywords or accounts must return 0 results
  ['otp', 'OTP', 'pensjon', 'pensjonsinnbetaling', 'eierpensjon', '5950', '5951'].forEach((term) => {
    assert.equal(searchTemplates(enkTemplates, term, 'no').length, 0, `Search '${term}' in ENK must return 0`);
    assert.equal(searchTemplates(asTemplates, term, 'no').length, 0, `Search '${term}' in AS must return 0`);
  });

  // Pensjon group must not exist in TEMPLATE_GROUPS
  assert.ok(!TEMPLATE_GROUPS.some((g) => g.id === 'pensjon'), 'pensjon group must be removed');
});

test('F-05 regression: cash account 1901 is never accepted as bank (independent retest fixture)', () => {
  const tpl = BOOKKEEPING_TEMPLATES.find((x) => x.id === 'enk-privatuttak');
  // Exact chart from ChatGPT Work's independent reproducer (retest-independent.mjs)
  const chart = [
    { code: '2060', name: 'Privatuttak' },
    { code: '1901', name: 'Kontanter', payment: false, isBank: false },
    { code: '1920', name: 'Bank', payment: true },
    { code: '1930', name: 'Bank inactive', payment: true, active: false },
  ];

  const cash = resolveBookkeepingTemplate(tpl, { businessForm: 'ENK', defaultBankAccount: '1901' }, chart);
  assert.equal(cash.creditAccount, '');
  assert.equal(cash.requiresBankSelection, true);
  assert.ok(cash.warnings.length > 0);

  const valid = resolveBookkeepingTemplate(tpl, { businessForm: 'ENK', defaultBankAccount: '1920' }, chart);
  assert.equal(valid.creditAccount, '1920');
  assert.equal(valid.requiresBankSelection, false);
  assert.equal(valid.warnings.length, 0);

  // Inactive bank must be rejected even though it is a payment account
  const inactive = resolveBookkeepingTemplate(tpl, { businessForm: 'ENK', defaultBankAccount: '1930' }, chart);
  assert.equal(inactive.creditAccount, '');
  assert.equal(inactive.requiresBankSelection, true);

  const unknown = resolveBookkeepingTemplate(tpl, { businessForm: 'ENK', defaultBankAccount: '9999' }, chart);
  assert.equal(unknown.creditAccount, '');
  assert.equal(unknown.requiresBankSelection, true);

  const missing = resolveBookkeepingTemplate(tpl, { businessForm: 'ENK', defaultBankAccount: '' }, chart);
  assert.equal(missing.creditAccount, '');
  assert.equal(missing.requiresBankSelection, true);
});

test('F-05 regression: bank validity comes from company configuration, not number range', () => {
  const tpl = BOOKKEEPING_TEMPLATES.find((x) => x.id === 'enk-privatuttak');
  const chart = [
    { code: '1901', name: 'Kontanter', payment: true },
    { code: '1920', name: 'Bankinnskudd', payment: true },
    { code: '1930', name: 'Bankinnskudd skattetrekk', payment: true },
    { code: '2060', name: 'Privatuttak' },
  ];

  // Cash stays rejected even when the chart flags it as a payment account
  // and even when it is (mis)configured as the company's default bank.
  const cashConfigured = {
    businessForm: 'ENK',
    defaultBankAccount: '1901',
    bankAccounts: [{ accountCode: '1901', isDefault: true }],
  };
  const resCash = resolveBookkeepingTemplate(tpl, cashConfigured, chart);
  assert.equal(resCash.creditAccount, '');
  assert.equal(resCash.requiresBankSelection, true);
  CASH_ACCOUNT_CODES.forEach((code) => {
    assert.equal(isValidBankAccountSelection(code, cashConfigured, chart), false, `${code} is cash, never bank`);
  });

  // 1930 is valid when configured as the company's active default bank
  const profile1930 = {
    businessForm: 'ENK',
    bankAccounts: [
      { accountCode: '1920', isDefault: false },
      { accountCode: '1930', isDefault: true },
    ],
  };
  const res1930 = resolveBookkeepingTemplate(tpl, profile1930, chart);
  assert.equal(res1930.creditAccount, '1930');
  assert.equal(res1930.requiresBankSelection, false);

  // With several configured banks, the explicitly configured default wins —
  // the resolver never silently picks the first account.
  const profileMulti = {
    businessForm: 'ENK',
    bankAccounts: [
      { accountCode: '1930', isDefault: false },
      { accountCode: '1920', isDefault: true },
    ],
  };
  const resMulti = resolveBookkeepingTemplate(tpl, profileMulti, chart);
  assert.equal(resMulti.creditAccount, '1920');

  // Both configured banks are valid for explicit selection; the default
  // resolution above is what picks 1920. An account outside the configured
  // bank set is not a company bank, even if the chart flags it as payment.
  assert.equal(isValidBankAccountSelection('1930', profileMulti, chart), true);
  assert.equal(isValidBankAccountSelection('1920', profileMulti, chart), true);
  const chartWith1950 = [...chart, { code: '1950', name: 'Bankinnskudd for skattetrekk', payment: true }];
  assert.equal(isValidBankAccountSelection('1950', profileMulti, chartWith1950), false);

  // Inactive configured bank entry is rejected
  const profileInactive = {
    businessForm: 'ENK',
    bankAccounts: [{ accountCode: '1930', isDefault: true, active: false }],
  };
  const resInactive = resolveBookkeepingTemplate(tpl, profileInactive, chart);
  assert.equal(resInactive.creditAccount, '');
  assert.equal(resInactive.requiresBankSelection, true);
});

test('Round 3 / R3-04: skattetrekk accounts are not banks through the unconfigured fallback', () => {
  const chart = [
    { code: '1920', name: 'Bankinnskudd', payment: true },
    { code: '1930', name: 'Bankinnskudd skattetrekk', payment: true },
    { code: '1950', name: 'Bankinnskudd for skattetrekk', payment: true },
    { code: '1935', name: 'Skattetrekk avviklet 2025', payment: true },
    { code: '2060', name: 'Privatuttak' },
  ];
  const unconfigured = { businessForm: 'ENK' };

  // The separate skattetrekkskonto requirement ended 2026-01-01
  // (Skatteetaten): a historical withholding account must not be
  // silently treated as the operating bank.
  assert.equal(isValidBankAccountSelection('1930', unconfigured, chart), false);
  assert.equal(isValidBankAccountSelection('1950', unconfigured, chart), false);
  // Name-based identification catches re-purposed codes too.
  assert.equal(isValidBankAccountSelection('1935', unconfigured, chart), false);
  // An ordinary payment account in the chart stays eligible.
  assert.equal(isValidBankAccountSelection('1920', unconfigured, chart), true);

  // Explicit configuration is the company's own decision and stands.
  const configured = { businessForm: 'AS', bankAccounts: [{ accountCode: '1930', isDefault: true }] };
  assert.equal(isValidBankAccountSelection('1930', configured, chart), true);
  // An explicitly named default bank account also counts as configuration.
  const namedDefault = { businessForm: 'ENK', defaultBankAccount: '1930' };
  assert.equal(isValidBankAccountSelection('1930', namedDefault, chart), true);

  // Resolver level: an unconfigured profile naming 1930 as its default
  // in bankAccounts is configuration (valid); with no configuration at
  // all the template requires manual bank selection instead of silently
  // resolving to any chart payment account.
  const tpl = BOOKKEEPING_TEMPLATES.find((x) => x.id === 'enk-privatuttak');
  const resNone = resolveBookkeepingTemplate(tpl, unconfigured, chart);
  assert.equal(resNone.creditAccount, '');
  assert.equal(resNone.requiresBankSelection, true);
});

test('F-05 regression: switching companies cannot retain a stale bank selection', () => {
  const tpl = BOOKKEEPING_TEMPLATES.find((x) => x.id === 'enk-privatuttak');
  const chart = [
    { code: '1920', name: 'Bank A', payment: true },
    { code: '1930', name: 'Bank B', payment: true },
    { code: '2060', name: 'Privatuttak' },
  ];
  const companyA = { businessForm: 'ENK', bankAccounts: [{ accountCode: '1920', isDefault: true }] };
  const companyB = { businessForm: 'ENK', bankAccounts: [{ accountCode: '1930', isDefault: true }] };

  assert.equal(resolveBookkeepingTemplate(tpl, companyA, chart).creditAccount, '1920');
  // Resolving for company B afterwards must use B's bank, never A's stale one
  assert.equal(resolveBookkeepingTemplate(tpl, companyB, chart).creditAccount, '1930');
  // A profile whose configured default no longer exists after a switch is rejected
  const stale = { businessForm: 'ENK', defaultBankAccount: '1901', bankAccounts: [{ accountCode: '1930', isDefault: true }] };
  assert.equal(resolveBookkeepingTemplate(tpl, stale, chart).creditAccount, '1930');
});

test('F-08 regression: no template can post to pension accounts 5950/5951', () => {
  BOOKKEEPING_TEMPLATES.forEach((tpl) => {
    assert.notEqual(tpl.debitAccount, '5950', `${tpl.id} must not debit 5950`);
    assert.notEqual(tpl.creditAccount, '5950', `${tpl.id} must not credit 5950`);
    assert.notEqual(tpl.debitAccount, '5951', `${tpl.id} must not debit 5951`);
    assert.notEqual(tpl.creditAccount, '5951', `${tpl.id} must not credit 5951`);
    assert.ok(!(tpl.debitFallback || []).includes('5950'), `${tpl.id} fallback must not include 5950`);
    assert.ok(!(tpl.creditFallback || []).includes('5950'), `${tpl.id} fallback must not include 5950`);
    assert.ok(!(tpl.debitFallback || []).includes('5951'), `${tpl.id} fallback must not include 5951`);
    assert.ok(!(tpl.creditFallback || []).includes('5951'), `${tpl.id} fallback must not include 5951`);
  });
});

test('Guided Inventory Adjustment Calculations', () => {
  // Scenario 1: Booked 30,000, Counted 22,000 -> Diff -8,000, Decrease
  const sc1 = calculateInventoryAdjustment({
    assetAccount: '1461',
    changeAccount: '4390',
    bookedBalance: 30000,
    newCountedValue: 22000,
  });
  assert.equal(sc1.difference, -8000);
  assert.equal(sc1.action, 'decrease');
  assert.equal(sc1.amount, 8000);
  assert.equal(sc1.debitAccount, '4390');
  assert.equal(sc1.creditAccount, '1461');

  // Scenario 2: Booked 10,000, Counted 14,500 -> Diff +4,500, Increase
  const sc2 = calculateInventoryAdjustment({
    assetAccount: '1401',
    changeAccount: '4090',
    bookedBalance: 10000,
    newCountedValue: 14500,
  });
  assert.equal(sc2.difference, 4500);
  assert.equal(sc2.action, 'increase');
  assert.equal(sc2.amount, 4500);
  assert.equal(sc2.debitAccount, '1401');
  assert.equal(sc2.creditAccount, '4090');

  // Scenario 3: Booked equals Counted -> Diff 0, No journal
  const sc3 = calculateInventoryAdjustment({
    assetAccount: '1461',
    changeAccount: '4390',
    bookedBalance: 25000,
    newCountedValue: 25000,
  });
  assert.equal(sc3.difference, 0);
  assert.equal(sc3.action, 'none');
  assert.equal(sc3.amount, 0);
});

test('Guided Depreciation Calculations', () => {
  // Valid depreciation within carrying value
  const dep1 = calculateDepreciation({
    assetAccount: '1250',
    expenseAccount: '6017',
    bookedBalance: 50000,
    depreciationAmount: 10000,
  });
  assert.equal(dep1.valid, true);
  assert.equal(dep1.amount, 10000);
  assert.equal(dep1.debitAccount, '6017');
  assert.equal(dep1.creditAccount, '1250');
  assert.equal(dep1.remainingBalance, 40000);

  // Invalid: exceeds carrying value
  const dep2 = calculateDepreciation({
    assetAccount: '1250',
    expenseAccount: '6017',
    bookedBalance: 8000,
    depreciationAmount: 12000,
  });
  assert.equal(dep2.valid, false);
  assert.ok(dep2.error.includes('kan ikke overstige bokført restverdi'));

  // Invalid: zero or negative
  const dep3 = calculateDepreciation({
    assetAccount: '1250',
    expenseAccount: '6017',
    bookedBalance: 50000,
    depreciationAmount: 0,
  });
  assert.equal(dep3.valid, false);
});

test('M-02 regression: Swift guided template spec mirrors this registry', () => {
  // Transcription of LedgerEngine.guidedTemplateSpecs in
  // Sources/MiniRegnskapCore/LedgerEngine.swift. The trusted Swift layer
  // validates guided postings against that table; if the registry or the
  // Swift table changes, this test forces both sides to be updated together.
  const swiftSpec = {
    'enk-privatuttak': { kind: 'bank', forms: ['ENK'], bankSide: 'credit', counter: ['2060'] },
    'enk-innskudd-eier': { kind: 'bank', forms: ['ENK'], bankSide: 'debit', counter: ['2050', '2055'] },
    'enk-forskuddsskatt': { kind: 'bank', forms: ['ENK'], bankSide: 'credit', counter: ['2070'] },
    'enk-privat-kjop-firmakort': { kind: 'bank', forms: ['ENK'], bankSide: 'credit', counter: ['2060'] },
    'enk-privat-tilbakebetaling': { kind: 'bank', forms: ['ENK'], bankSide: 'debit', counter: ['2055', '2060'] },
    'as-forskuddsskatt': { kind: 'bank', forms: ['AS'], bankSide: 'credit', counter: ['2540'] },
    'as-laan-fra-eier': { kind: 'bank', forms: ['AS'], bankSide: 'debit', counter: ['2915'] },
    'as-tilbakebetaling-eierlaan': { kind: 'bank', forms: ['AS'], bankSide: 'credit', counter: ['2915'] },
    'as-privat-firmakort-aksjonaer': { kind: 'bank', forms: ['AS'], bankSide: 'credit', counter: ['1570', '1574'] },
    'as-aksjonaer-tilbakebetaling': { kind: 'bank', forms: ['AS'], bankSide: 'debit', counter: ['1570', '1574'] },
    'bank-uttak-kontanter': { kind: 'bank', forms: ['AS', 'ENK'], bankSide: 'credit', counter: ['1900', '1901', '1905'] },
    'bank-innskudd-kontanter': { kind: 'bank', forms: ['AS', 'ENK'], bankSide: 'debit', counter: ['1900', '1901', '1905'] },
    'bank-overforing-egne-kontoer': { kind: 'bank', forms: ['AS', 'ENK'], bankSide: 'both', counter: [] },
    'bank-gebyr': { kind: 'bank', forms: ['AS', 'ENK'], bankSide: 'credit', counter: ['7770'] },
    'bank-renteinntekt': { kind: 'bank', forms: ['AS', 'ENK'], bankSide: 'debit', counter: ['8050', '8051'] },
    'bank-rentekostnad-laan': { kind: 'bank', forms: ['AS', 'ENK'], bankSide: 'credit', counter: ['8150', '8151'] },
    'inventory-resale': { kind: 'inventory', forms: ['AS', 'ENK'], asset: ['1460', '1461'], change: ['4300', '4390'] },
    'inventory-raw-materials': { kind: 'inventory', forms: ['AS', 'ENK'], asset: ['1400', '1401'], change: ['4000', '4090'] },
    'depreciation-inventar': { kind: 'depreciation', forms: ['AS', 'ENK'], asset: ['1250'], change: ['6017'] },
    'depreciation-machinery': { kind: 'depreciation', forms: ['AS', 'ENK'], asset: ['1200'], change: ['6010'] },
  };
  const uniqSorted = (arr) => [...new Set(arr)].sort();
  const derived = {};
  for (const t of BOOKKEEPING_TEMPLATES) {
    const forms = uniqSorted(t.companyTypes.map((f) => (f === 'AS' ? 'AS' : 'ENK')));
    if ((t.additionalRequirements || []).includes('inventory_difference')) {
      derived[t.id] = {
        kind: 'inventory', forms,
        asset: uniqSorted([t.debitAccount, ...(t.debitFallback || [])]),
        change: uniqSorted([t.creditAccount, ...(t.creditFallback || [])]),
      };
    } else if ((t.additionalRequirements || []).includes('depreciation_amount')) {
      derived[t.id] = {
        kind: 'depreciation', forms,
        asset: uniqSorted([t.creditAccount, ...(t.creditFallback || [])]),
        change: uniqSorted([t.debitAccount, ...(t.debitFallback || [])]),
      };
    } else if (t.debitAccount === 'BANK' || t.creditAccount === 'BANK') {
      const bankSide = t.debitAccount === 'BANK' && t.creditAccount === 'BANK' ? 'both' : t.debitAccount === 'BANK' ? 'debit' : 'credit';
      const counter = bankSide === 'both' ? [] : bankSide === 'debit'
        ? uniqSorted([t.creditAccount, ...(t.creditFallback || [])])
        : uniqSorted([t.debitAccount, ...(t.debitFallback || [])]);
      derived[t.id] = { kind: 'bank', forms, bankSide, counter };
    }
  }
  assert.deepEqual(Object.keys(derived).sort(), Object.keys(swiftSpec).sort(),
    'every registry template that can carry a guided context must appear in the Swift spec, and vice versa');
  for (const id of Object.keys(swiftSpec)) {
    assert.deepEqual(derived[id], swiftSpec[id], `guided spec mismatch for ${id}`);
  }
});
