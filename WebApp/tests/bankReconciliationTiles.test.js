import test from 'node:test';
import assert from 'node:assert/strict';

import { buildBankReconciliationTiles, bankReconciliationStatus, statementBelongsToBank, statementAttribution, bankIdentityLabel, formatBankAccountNumber } from '../src/bankReconciliationTiles.js';

// Round 8B addendum (bankavstemming / skattetrekkskonto 2026): the
// Overview "Bank reconciliation" card lists CONFIGURED bank
// accounts only. The fixtures below mirror the addendum's synthetic
// acceptance cases at the selector layer. The inputs are the rows
// the Swift snapshot builds from Company.effectiveBankAccounts —
// chart-of-accounts templates are never an input, so they can never
// become tiles. Native GUI/screenshot verification is NOT_RUN here
// and belongs to Work's independent audit.

const bank = (overrides = {}) => ({
  id: 'bank-1',
  code: '1920',
  name: 'Driftskonto DNB',
  accountNumber: '12345678903',
  reconciledOn: null,
  balance: null,
  hasStatement: false,
  ...overrides,
});

test('Case 1: one configured ordinary bank, no skattetrekk bank — exactly one tile', () => {
  const tiles = buildBankReconciliationTiles([bank()]);
  assert.equal(tiles.length, 1);
  assert.equal(tiles[0].code, '1920');
  assert.equal(tiles[0].status, 'none');
});

test('Case 2: cash GL accounts are not bank tiles (selector input is configured banks only)', () => {
  // 1900/1901/1905 exist in every chart of accounts and in the
  // payment-account list, but they are not configured banks, so the
  // snapshot never sends them and no tile can be built from them.
  const tiles = buildBankReconciliationTiles([bank()]);
  assert.ok(tiles.every((tile) => !['1900', '1901', '1905'].includes(tile.code)));
});

test('Case 3: no configured bank — empty list, so the card shows its empty state', () => {
  assert.deepEqual(buildBankReconciliationTiles([]), []);
  assert.deepEqual(buildBankReconciliationTiles(undefined), []);
  assert.deepEqual(buildBankReconciliationTiles(null), []);
});

test('Case 4: a real skattetrekk bank with a reconciled 2025 statement stays listed as reconciled', () => {
  const tiles = buildBankReconciliationTiles([
    bank({ id: 'bank-2', code: '1950', name: 'Skattetrekkskonto', reconciledOn: '2025-12-31', balance: 0, hasStatement: true }),
  ]);
  assert.equal(tiles.length, 1);
  assert.equal(tiles[0].status, 'reconciled');
  assert.equal(tiles[0].reconciledOn, '2025-12-31');
});

test('Case 5: legacy skattetrekk bank with unreconciled items in 2026 stays listed as pending', () => {
  const tiles = buildBankReconciliationTiles([
    bank({ id: 'bank-2', code: '1950', name: 'Skattetrekkskonto', hasStatement: true }),
  ]);
  assert.equal(tiles.length, 1);
  assert.equal(tiles[0].status, 'pending');
});

test('Case 6: closed skattetrekk bank, zero balance, with history — still listed, never dropped', () => {
  const tiles = buildBankReconciliationTiles([
    bank({ id: 'bank-2', code: '1950', name: 'Skattetrekkskonto (avsluttet)', reconciledOn: '2026-03-31', balance: 0, hasStatement: true }),
  ]);
  assert.equal(tiles.length, 1);
  assert.equal(tiles[0].balance, 0);
  assert.equal(tiles[0].status, 'reconciled');
});

test('Case 7: two real banks with near-identical names on the same ledger account are not deduplicated', () => {
  const tiles = buildBankReconciliationTiles([
    bank({ id: 'bank-a', name: 'Bankinnskudd skattetrekk' }),
    bank({ id: 'bank-b', name: 'Bankinnskudd for skattetrekk' }),
  ]);
  assert.equal(tiles.length, 2);
  assert.deepEqual(tiles.map((tile) => tile.key), ['bank-a', 'bank-b']);
});

test('Case 8: a 1950 chart template that was never configured produces no phantom tile', () => {
  // The kontoplan always contains 1930/1950/1960; with no configured
  // banks the tile list is empty (see Case 3). A tile exists only
  // when a bank was actually configured against the code.
  const tiles = buildBankReconciliationTiles([bank({ code: '1920' })]);
  assert.ok(!tiles.some((tile) => tile.code === '1950'));
  assert.ok(!tiles.some((tile) => tile.code === '1930'));
});

test('Case 9: account 2600 Forskuddstrekk never becomes a bank tile', () => {
  const tiles = buildBankReconciliationTiles([bank()]);
  assert.ok(!tiles.some((tile) => tile.code === '2600'));
});

test('Status truthfulness: no statement yet is not "Not reconciled"', () => {
  assert.equal(bankReconciliationStatus({ reconciledOn: null, hasStatement: false }), 'none');
  assert.equal(bankReconciliationStatus({ reconciledOn: null, hasStatement: true }), 'pending');
  assert.equal(bankReconciliationStatus({ reconciledOn: '2027-02-28', hasStatement: true }), 'reconciled');
});

test('Banks hidden from reconciliation in company settings are excluded by stable id', () => {
  const tiles = buildBankReconciliationTiles(
    [bank({ id: 'visible' }), bank({ id: 'hidden', code: '1930', name: 'Skattetrekk intern' })],
    ['hidden'],
  );
  assert.deepEqual(tiles.map((tile) => tile.id), ['visible']);
});

test('Malformed rows are skipped instead of rendered as banks', () => {
  const tiles = buildBankReconciliationTiles([null, {}, { code: '' }, bank()]);
  assert.equal(tiles.length, 1);
});

// ---------------------------------------------------------------------------
// Round 9 (P1-B1/B2): capability, truthful pending status, persisted
// hide flag, and statement→bank attribution.

test('R9 capability: a payment service (Vipps, 1925) never becomes a tile', () => {
  const tiles = buildBankReconciliationTiles([
    bank(),
    bank({ id: 'vipps', code: '1925', name: 'Vipps', type: 'betalingstjeneste', supportsBankStatementReconciliation: false }),
  ]);
  assert.deepEqual(tiles.map((tile) => tile.id), ['bank-1']);
});

test('R9 capability: rows without the capability field keep Round 8B behaviour', () => {
  const tiles = buildBankReconciliationTiles([bank({ id: 'legacy' })]);
  assert.equal(tiles.length, 1);
});

test('R9 status: reconciled history plus a pending statement reports pending and keeps lastReconciledThrough', () => {
  const tiles = buildBankReconciliationTiles([
    bank({ reconciledOn: '2026-01-31', lastReconciledThrough: '2026-01-31', hasStatement: true, hasPending: true, pendingThrough: '2026-02-28' }),
  ]);
  assert.equal(tiles.length, 1);
  assert.equal(tiles[0].status, 'pending');
  assert.equal(tiles[0].lastReconciledThrough, '2026-01-31');
  assert.equal(tiles[0].pendingThrough, '2026-02-28');
  assert.equal(bankReconciliationStatus({ reconciledOn: '2026-01-31', hasPending: true }), 'pending');
  assert.equal(bankReconciliationStatus({ reconciledOn: '2026-01-31', hasPending: false }), 'reconciled');
});

test('R9 hide: the persisted row flag excludes the bank without an external id list', () => {
  const tiles = buildBankReconciliationTiles([
    bank({ id: 'visible' }),
    bank({ id: 'hidden-row', code: '1930', name: 'Sparekonto', hideFromReconciliation: true }),
  ]);
  assert.deepEqual(tiles.map((tile) => tile.id), ['visible']);
});

test('R9 attribution: a stamped statement belongs only to its own bank, even on a shared GL code', () => {
  const a = { id: 'bank-a', code: '1920' };
  const b = { id: 'bank-b', code: '1920' };
  const stamped = { account: '1920', bankAccountID: 'bank-a' };
  assert.equal(statementBelongsToBank(stamped, a, [a, b]), true);
  assert.equal(statementBelongsToBank(stamped, b, [a, b]), false);
});

test('R9 attribution: a legacy unstamped statement on a shared GL code belongs to neither bank', () => {
  const a = { id: 'bank-a', code: '1920' };
  const b = { id: 'bank-b', code: '1920' };
  const legacy = { account: '1920', bankAccountID: null };
  assert.equal(statementBelongsToBank(legacy, a, [a, b]), false);
  assert.equal(statementBelongsToBank(legacy, b, [a, b]), false);
  assert.equal(statementBelongsToBank({ account: '1930', bankAccountID: null }, a, [a]), false);
});

// ---------------------------------------------------------------------------
// Round 9 Architecture (§7): the sole-bank inference is removed —
// Work's audit showed the same nil-ID statement rebinding A → B as
// the configuration changed. Attribution now needs a stamp or a
// recorded assignment; the tile status names a shared GL outright.

test('R9Arch attribution: a legacy statement does NOT rebind when the configuration changes A → A+B → B', () => {
  const a = { id: 'bank-a', code: '1920' };
  const b = { id: 'bank-b', code: '1920' };
  const legacy = { account: '1920', bankAccountID: null };
  assert.equal(statementBelongsToBank(legacy, a, [a]), false);
  assert.equal(statementBelongsToBank(legacy, a, [a, b]), false);
  assert.equal(statementBelongsToBank(legacy, b, [a, b]), false);
  assert.equal(statementBelongsToBank(legacy, b, [b]), false);
});

test('R9Arch attribution: a recorded assignment attributes the legacy statement to exactly that bank', () => {
  const a = { id: 'bank-a', code: '1920' };
  const b = { id: 'bank-b', code: '1920' };
  const assigned = { account: '1920', bankAccountID: null, assignedBankAccountID: 'bank-b' };
  assert.equal(statementBelongsToBank(assigned, b, [a, b]), true);
  assert.equal(statementBelongsToBank(assigned, a, [a, b]), false);
  // The assignment survives configuration changes verbatim — it is a
  // recorded fact, not an inference.
  assert.equal(statementBelongsToBank(assigned, b, [b]), true);
});

// ---------------------------------------------------------------------------
// W9A (§9 UI): the workspace consumes the Core attribution carried
// on the snapshot row; it is never recomputed in the WebApp.

test('W9A attribution: the Core value on the row wins, including "conflicted"', () => {
  assert.equal(statementAttribution({ attribution: 'stamped', bankAccountID: 'bank-a' }), 'stamped');
  assert.equal(statementAttribution({ attribution: 'assigned', assignedBankAccountID: 'bank-b' }), 'assigned');
  assert.equal(statementAttribution({ attribution: 'unattributed', bankAccountID: null }), 'unattributed');
  // A stamped statement whose bank sits on another GL account is
  // conflicted — the Core value overrides the mere presence of a stamp.
  assert.equal(statementAttribution({ attribution: 'conflicted', bankAccountID: 'bank-a' }), 'conflicted');
});

test('W9A attribution: legacy rows without the field fall back to recorded identity only', () => {
  assert.equal(statementAttribution({ bankAccountID: 'bank-a' }), 'stamped');
  assert.equal(statementAttribution({ bankAccountID: null, assignedBankAccountID: 'bank-b' }), 'assigned');
  assert.equal(statementAttribution({ bankAccountID: null }), 'unattributed');
  assert.equal(statementAttribution({}), 'unattributed');
  assert.equal(statementAttribution(null), 'unattributed');
  assert.equal(statementAttribution({ attribution: 'nonsense', bankAccountID: 'bank-a' }), 'stamped');
});

test('Part B identity: name + real identifier are primary, GL code is secondary', () => {
  assert.equal(
    bankIdentityLabel({ name: 'DNB', accountNumber: '0000 00 00042', accountCode: '1920' }),
    'DNB · 0000.00.00042 (1920)');
  assert.equal(bankIdentityLabel({ name: 'DNB', accountCode: '1920' }), 'DNB (1920)');
  assert.equal(bankIdentityLabel({ name: 'Driftskonto', accountNumber: '12345678903' }), 'Driftskonto · 1234.56.78903');
  // Provider stands in when the record has no display name yet.
  assert.equal(
    bankIdentityLabel({ provider: 'PayPal', accountNumber: 'firma@example.org', code: '1980' }),
    'PayPal · firma@example.org (1980)');
  // Two accounts on one GL code stay distinguishable.
  const a = bankIdentityLabel({ name: 'DNB', accountNumber: '1111 22 33333', accountCode: '1920' });
  const b = bankIdentityLabel({ name: 'DNB', accountNumber: '4444 55 66666', accountCode: '1920' });
  assert.notEqual(a, b);
  // Code-only legacy rows and empty input stay safe.
  assert.equal(bankIdentityLabel({ accountCode: '1920' }), '1920');
  assert.equal(bankIdentityLabel({}), '');
  assert.equal(bankIdentityLabel(null), '');
});

test('Part B identity: tiles carry provider and the composed identity label', () => {
  const tiles = buildBankReconciliationTiles([
    bank({ id: 'bank-a', name: 'DNB', accountNumber: '0000 00 00042', code: '1920' }),
    bank({ id: 'bank-b', name: '', provider: 'Vipps', accountNumber: '12345', code: '1925' }),
  ]);
  assert.equal(tiles[0].identity, 'DNB · 0000.00.00042 (1920)');
  assert.equal(tiles[1].provider, 'Vipps');
  assert.equal(tiles[1].identity, 'Vipps · 12345 (1925)');
});

test('R9Arch status: a bank sharing its GL code reports "shared", ahead of reconciled and pending', () => {
  assert.equal(bankReconciliationStatus({ sharesGLCode: true, reconciledOn: '2026-01-31', hasPending: true }), 'shared');
  const tiles = buildBankReconciliationTiles([
    bank({ id: 'bank-a', sharesGLCode: true, reconciledOn: '2026-01-31', hasStatement: true }),
    bank({ id: 'bank-b', code: '1930', name: 'Sparekonto' }),
  ]);
  assert.equal(tiles[0].status, 'shared');
  assert.equal(tiles[0].sharesGLCode, true);
  assert.equal(tiles[1].status, 'none');
});

test('Bank account number display format: 11 digits grouped 4-2-5 with dots', () => {
  assert.equal(formatBankAccountNumber('12345678901'), '1234.56.78901');
  assert.equal(formatBankAccountNumber('1234 56 78901'), '1234.56.78901');
  assert.equal(formatBankAccountNumber('1234.56.78901'), '1234.56.78901');
  // Anything that is not an 11-digit number is left exactly as stored.
  assert.equal(formatBankAccountNumber('12345'), '12345');
  assert.equal(formatBankAccountNumber('firma@example.org'), 'firma@example.org');
  assert.equal(formatBankAccountNumber('NO9386011117947'), 'NO9386011117947');
  assert.equal(formatBankAccountNumber(''), '');
  assert.equal(formatBankAccountNumber(null), '');
  // Payment-service identifiers are never reformatted, even when numeric.
  assert.equal(
    bankIdentityLabel({ provider: 'Stripe', type: 'betalingstjeneste', accountNumber: '12345678901', accountCode: '1928' }),
    'Stripe · 12345678901 (1928)');
});
