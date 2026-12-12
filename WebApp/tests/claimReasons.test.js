import test from 'node:test';
import assert from 'node:assert/strict';
import {optionsForClaim, defaultClaimReason, claimDescription} from '../src/claimReasons.js';
test('options are specific to claim type and always include custom', () => {
  assert.deepEqual(optionsForClaim('lateInterest').map(x=>x[0]), ['unpaid_due','partial_late','paid_late','agreed_interest','other']);
  assert.deepEqual(optionsForClaim('reminderFee').map(x=>x[0]), ['payment_reminder','repeat_reminder','other']);
  assert.deepEqual(optionsForClaim('ownCollectionFee').map(x=>x[0]), ['collection_notice','collection_demand','other']);
  assert.equal(optionsForClaim('businessCompensation')[0][0], 'business_compensation');
});
test('defaults use actual late payments and existing reminders', () => {
  const tx = {dueDate:'2026-10-01', principalRemainingAmount:50, payments:[{date:'2026-10-02',principalAmount:50}]};
  assert.equal(defaultClaimReason('lateInterest', tx),'partial_late');
  assert.equal(defaultClaimReason('lateInterest', {...tx, principalRemainingAmount:0}),'paid_late');
  assert.equal(defaultClaimReason('lateInterest', {...tx, payments:[]}), 'unpaid_due');
  assert.equal(defaultClaimReason('reminderFee', {claims:[{kind:'reminderFee'}]}), 'repeat_reminder');
});
test('descriptions contain known invoice context, custom explanation and note', () => {
  const base={kind:'lateInterest',transaction:{invoiceNumber:'42',dueDate:'2026-10-01'},note:'Skriftlig avtale'};
  assert.equal(claimDescription({...base,reasonCode:'unpaid_due'}), 'Faktura ikke betalt innen forfall (Faktura 42 · forfall 2026-10-01). Skriftlig avtale');
  assert.equal(claimDescription({...base,reasonCode:'other',customReason:' '}),'');
  assert.equal(claimDescription({...base,reasonCode:'other',customReason:'Spesielt grunnlag'}), 'Spesielt grunnlag (Faktura 42 · forfall 2026-10-01). Skriftlig avtale');
  assert.equal(claimDescription({...base,kind:'reminderFee',reasonCode:'unpaid_due'}),'');
});
