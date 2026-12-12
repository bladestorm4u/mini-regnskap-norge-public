import test from 'node:test';
import assert from 'node:assert/strict';

import { buildSelectableAccounts } from '../src/fikenAccountsData.js';

import { coreDefaultAccounts } from '../src/defaultAccounts.js';

const COMPANY = [
  { code: '1500', name: 'Kundefordringer' },
  { code: '1571', name: 'PayPal-oppgjør underveis' },
  { code: '1572', name: 'Vipps-oppgjør underveis' },
  { code: '1920', name: 'Bankinnskudd' },
  { code: '1930', name: 'Bankinnskudd skattetrekk' },
  { code: '3000', name: 'Salgsinntekt varer, høy MVA-sats' },
  { code: '6300', name: 'Leie lokaler' },
  { code: '4501', name: 'Firmaspesifikk kostnad' },
];

test('Selectable accounts exclude reference-only accounts', () => {
  const all = buildSelectableAccounts(COMPANY, 'all');
  const codes = all.map((a) => String(a.code));
  for (const referenceOnly of ['4000', '3010', '1040', '2400', '2700']) {
    assert.ok(!codes.includes(referenceOnly), `${referenceOnly} is reference-only and must not be selectable`);
  }
});

test('Selectable accounts include every company account in "all" kind, with company names', () => {
  const all = buildSelectableAccounts(COMPANY, 'all');
  const byCode = new Map(all.map((a) => [String(a.code), a]));
  for (const company of COMPANY) {
    const row = byCode.get(company.code);
    assert.ok(row, `Company account ${company.code} must be selectable`);
    assert.equal(row.name, company.name, `Picker must show the company name for ${company.code}`);
  }
  assert.equal(all.length, COMPANY.length);
});

test('Company names and explicit VAT settings take precedence, including zero', () => {
  const accounts = buildSelectableAccounts([
    {code: '3000', name: 'Special sales', defaultVAT: 0},
    {code: '3020', name: 'Other sales', defaultVAT: 15},
  ], 'income');
  assert.deepEqual(accounts.map(a => [a.name, a.defaultVAT, a.mva]),
    [['Special sales', 0, ''], ['Other sales', 15, '15%']]);
});

test('Sales only allow class 3 income and purchases only allow expense accounts', () => {
  const rows = [...coreDefaultAccounts, {code: '3999', name: 'Other', category: 'asset'}];
  assert.deepEqual(buildSelectableAccounts(rows, 'income').map(a => a.code),
    rows.filter(a => a.category === 'income' && a.code.startsWith('3')).map(a => a.code));
  assert.deepEqual(buildSelectableAccounts(rows, 'expense').map(a => a.code),
    rows.filter(a => a.category === 'expense').map(a => a.code));
});

test('Starter VAT suggestions cover standard, reduced and no-rate accounts', () => {
  const rates = new Map(buildSelectableAccounts(coreDefaultAccounts).map(a => [a.code, a.defaultVAT]));
  for (const [code, rate] of Object.entries({
    3000: 25, 3030: 15, 3040: 15, 3050: 12, 3100: 0, 3200: 0, 4000: 25,
    4030: 15, 6300: 0, 6340: 25, 7140: 12, 7500: 0, 8055: 0, 8155: 0,
  })) assert.equal(rates.get(code), rate, code);
});

test('Selectable accounts include custom company accounts and 1930', () => {
  const all = buildSelectableAccounts(COMPANY, 'all');
  assert.ok(all.some((a) => String(a.code) === '1930'));
  assert.ok(all.some((a) => String(a.code) === '4501' && a.accountStatus === 'custom'));
});

test('Kind filters still apply on top of the company chart', () => {
  const income = buildSelectableAccounts(COMPANY, 'income').map((a) => String(a.code));
  assert.ok(income.includes('3000'));
  assert.ok(!income.includes('6300'));

  const expense = buildSelectableAccounts(COMPANY, 'expense').map((a) => String(a.code));
  assert.ok(expense.includes('6300'));
  assert.ok(expense.includes('4501'));
  assert.ok(!expense.includes('3000'));
  assert.ok(!expense.includes('1920'), 'Bank accounts stay excluded from purchase lines');
});

test('Without company accounts nothing is selectable', () => {
  assert.equal(buildSelectableAccounts([], 'all').length, 0);
  assert.equal(buildSelectableAccounts([], 'expense').length, 0);
});
