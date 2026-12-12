import test from 'node:test';
import assert from 'node:assert/strict';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { createServer } from 'vite';

const server = await createServer({ server: { middlewareMode: true, hmr: false, ws: false }, appType: 'custom', logLevel: 'error' });
const { BankAccountDialogForm, shouldAutomaticallyMapBankAccount, paymentAccountIdentifier, nextAccountCodeForTypeChange, nextReconciliationVisibility } = await server.ssrLoadModule('/src/AccountingDashboard.jsx');
test.after(async () => server.close());
const chart = [{ code: '1920', name: 'Bankinnskudd' }, { code: '1930', name: 'Bankinnskudd skattetrekk' }];
function render(props = {}) {
  return renderToStaticMarkup(React.createElement(BankAccountDialogForm, {
    t: x => x, isOnlyAccount: false, chartOfAccounts: chart, ...props,
  }));
}
test('new bank indicates automatic assignment and displays real chart account names', () => {
  const html = render();
  assert.match(html, /Velges automatisk ved lagring/);
  assert.match(html, /1930 · Bankinnskudd skattetrekk/);
  assert.doesNotMatch(html, /1930 · Sparekonto/);
  assert.doesNotMatch(html, /Auto-valgt: 1920/);
  assert.match(html, /<option value="" disabled="" selected="">Velges automatisk ved lagring<\/option>/);
});
test('existing account retains its own code rather than showing an automatic placeholder', () => {
  const html = render({ account: { id: 'id-existing', type: 'bank', accountCode: '1921', name: 'Bank', accountNumber: '12345678901' } });
  assert.doesNotMatch(html, /Velges automatisk ved lagring/);
  assert.match(html, /<option value="1921" selected="">1921<\/option>/);
});
test('automatic assignment text respects English and Vietnamese', () => {
  assert.match(render({ language: 'en' }), /Assigned when saved/);
  assert.match(render({ language: 'vi' }), /Tự chọn khi lưu/);
});

test('only new ordinary or foreign bank accounts request automatic GL allocation', () => {
  assert.equal(shouldAutomaticallyMapBankAccount(null, false, 'vanlig'), true);
  assert.equal(shouldAutomaticallyMapBankAccount(null, false, 'utenlandsk'), true);
  assert.equal(shouldAutomaticallyMapBankAccount(null, true, 'vanlig'), false);
  assert.equal(shouldAutomaticallyMapBankAccount({ id: 'existing' }, false, 'vanlig'), false);
  assert.equal(shouldAutomaticallyMapBankAccount(null, false, 'skattetrekk'), false);
  assert.equal(shouldAutomaticallyMapBankAccount(null, false, 'betalingstjeneste'), false);
});

test('payment service identity requires a real account or username, never a provider name', () => {
  assert.equal(paymentAccountIdentifier('', ''), '');
  assert.equal(paymentAccountIdentifier('   ', '   '), '');
  assert.equal(paymentAccountIdentifier(' acct_123 ', 'contact@example.test'), 'acct_123');
  assert.equal(paymentAccountIdentifier('  ', 'contact@example.test '), 'contact@example.test');
  const html = render({account: { id: 'id-wallet', type: 'paymentService', provider: 'Stripe' }});
  assert.match(html, /name|Merchant-ID/);
  assert.equal((html.match(/required=""/g) || []).length >= 3, true);
});

test('card and other types retain their own identity fields', () => {
  const card = render({account: { id: 'id-card', type: 'card', accountCode: '1926' }});
  const other = render({account: { id: 'id-other', type: 'other', accountCode: '1920' }});
  assert.match(card, /Bankkontonummer \/ Kortnummer/);
  assert.match(other, /Kontonummer eller identifikator/);
});


test('editing a bank or provider does not silently remap its GL account', () => {
  const account = {id: 'existing', accountCode: '1920:1'};
  assert.equal(nextAccountCodeForTypeChange(account, '1920:1', 'utenlandsk'), '1920:1');
  assert.equal(nextAccountCodeForTypeChange(account, '1980', 'betalingstjeneste', 'Stripe'), '1980');
  assert.equal(nextAccountCodeForTypeChange(null, '1927', 'vanlig'), '1920');
});

test('switching new account type back to a bank does not leave it invisibly hidden', () => {
  assert.equal(nextReconciliationVisibility(null, true, 'vanlig'), false);
  assert.equal(nextReconciliationVisibility(null, false, 'betalingstjeneste'), true);
  assert.equal(nextReconciliationVisibility({id:'existing'}, true, 'vanlig'), true);
  assert.equal(nextReconciliationVisibility({id:'existing'}, false, 'betalingstjeneste'), false);
});
