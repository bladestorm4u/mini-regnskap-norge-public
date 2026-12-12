import test from 'node:test';
import assert from 'node:assert/strict';

import { readFileSync } from 'node:fs';
import { buildGuideAccountList, accountClasses } from '../src/fikenAccountsData.js';
import { coreDefaultAccounts } from '../src/defaultAccounts.js';

// Compare against the Swift source so a stale JS chart cannot pass by
// sharing its fixture with the implementation.
const swift = readFileSync(new URL('../../Sources/MiniRegnskapCore/Models.swift', import.meta.url), 'utf8');
const defaults = swift.split('public static let defaults: [Account] = {')[1].split('var result = assets')[0];
const CORE_DEFAULT_ACCOUNTS = Array.from(
  defaults.matchAll(/let \w+ = make\(\[([\s\S]*?)\], \.(\w+)\)/g),
  ([, rows, category]) => Array.from(rows.matchAll(/\("(\d{4})", "([^"]+)"\)/g),
    ([, code, name]) => ({ code, name, category }))
).flat().sort((a, b) => a.code.localeCompare(b.code));

test('Starter chart matches the Swift account codes, names and categories exactly', () => {
  assert.equal(CORE_DEFAULT_ACCOUNTS.length, 149);
  assert.deepEqual(coreDefaultAccounts.map(({ code, name, category }) => ({ code, name, category })),
    CORE_DEFAULT_ACCOUNTS);
});

test('Guide merge covers every Core default account with the company identity', () => {
  const guide = buildGuideAccountList(CORE_DEFAULT_ACCOUNTS);
  const byCode = new Map(guide.map((a) => [String(a.code), a]));

  assert.equal(byCode.size, guide.length, 'Guide must not contain duplicate account codes');
  for (const core of CORE_DEFAULT_ACCOUNTS) {
    const row = byCode.get(core.code);
    assert.ok(row, `Core account ${core.code} must be discoverable in the guide`);
    assert.equal(row.name, core.name, `Guide must show the company name for ${core.code}`);
    assert.equal(row.accountStatus, 'company',
      `${core.code} must be marked as a company account, not reference`);
  }
});

test('Guide merge: 1930 keeps its Core identity as a company account', () => {
  const guide = buildGuideAccountList(CORE_DEFAULT_ACCOUNTS);
  const row = guide.find((a) => String(a.code) === '1930');
  assert.ok(row, '1930 must be visible in the guide');
  assert.equal(row.name, 'Bankinnskudd skattetrekk');
  assert.equal(row.accountStatus, 'company');
});

test('Guide merge: ENK owner accounts are covered', () => {
  const guide = buildGuideAccountList(CORE_DEFAULT_ACCOUNTS);
  for (const code of ['2055', '2060', '2070']) {
    const row = guide.find((a) => String(a.code) === code);
    assert.ok(row, `${code} must be discoverable`);
    assert.equal(row.accountStatus, 'company');
  }
});

test('Guide merge: custom company accounts appear exactly once, marked custom', () => {
  const company = [...CORE_DEFAULT_ACCOUNTS, { code: '3999', name: 'Tilpasset salgsinntekt' }];
  const guide = buildGuideAccountList(company);
  const matches = guide.filter((a) => String(a.code) === '3999');
  assert.equal(matches.length, 1);
  assert.equal(matches[0].accountStatus, 'custom');
  assert.equal(matches[0].name, 'Tilpasset salgsinntekt');
});

test('Guide merge: reference-only accounts stay reference and are not activated', () => {
  const company = [{ code: '3000', name: 'My sales' }, { code: '3999', name: 'My custom sales' }];
  const guide = buildGuideAccountList(company);
  const referenceOnly = guide.filter(a => a.accountStatus === 'reference');
  assert.equal(guide.length, CORE_DEFAULT_ACCOUNTS.length + 1);
  assert.equal(referenceOnly.length, CORE_DEFAULT_ACCOUNTS.length - 1);
  assert.deepEqual(referenceOnly.map(a => a.code),
    CORE_DEFAULT_ACCOUNTS.filter(a => a.code !== '3000').map(a => a.code));
  assert.equal(guide.find(a => a.code === '3000').name, 'My sales');
  assert.equal(guide.find(a => a.code === '3999').accountStatus, 'custom');
});

test('Guide merge: without company accounts only Core defaults appear, all as references', () => {
  const guide = buildGuideAccountList([]);
  assert.deepEqual(guide.map(a => a.code), CORE_DEFAULT_ACCOUNTS.map(a => a.code));
  assert.ok(guide.every(a => a.accountStatus === 'reference'));
});

test('Localised class, group and help labels preserve the exact company account name', () => {
  const guide = buildGuideAccountList([{ code: '3000', name: 'Local name' }]);
  const row = guide.find(a => a.code === '3000');
  const group = accountClasses.find(c => c.id === row.classId);
  assert.equal(row.name, 'Local name');
  assert.equal(row.groupCode, '30');
  for (const language of ['no', 'en', 'vi']) {
    assert.ok(group['title_' + language].includes('3'));
    assert.ok(row['group_' + language].includes('30'));
    assert.ok(row['help_' + language].length);
  }
});
