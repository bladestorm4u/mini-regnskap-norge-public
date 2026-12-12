import assert from 'node:assert/strict';
import {workspaceCounts,resolvedTheme} from '../src/workspaceState.js';
import {invoiceEmailTemplate} from '../src/invoiceEmail.js';
const transactions=[{id:'D1',type:'expense',status:'draft'},{id:'d2',type:'income',status:'draft'},{id:'p0',type:'expense',status:'reversed'},{id:'p1',type:'expense',status:'pending'}];
const actions=[{id:'p1',type:'payable',amount:100},{id:'p1',type:'payable',amount:100},{id:'zero',type:'receivable',amount:0}];
const inbox=[{id:'f1',kind:'purchase',processingDraftID:'d1'},{id:'f2',kind:'purchase'},{id:'s1',kind:'sale'}];
const counts=workspaceCounts(transactions,actions,inbox);
assert.deepEqual(counts.purchases,{total:3,inbox:2,drafts:1,independentDrafts:0,unpaid:1});
assert.deepEqual(counts.sales,{total:2,inbox:1,drafts:1,independentDrafts:1,unpaid:0});
assert.equal(workspaceCounts(transactions,[],[]).purchases.total,1);
for(const dark of [true,false]){
  assert.equal(resolvedTheme('light',dark),'light');
  assert.equal(resolvedTheme('dark',dark),'dark');
  // Follow-system er fjernet: 'system' er ikke lenger en gyldig modus og
  // faller tilbake til lys (appen migrerer lagrede 'system'-verdier én gang).
  assert.equal(resolvedTheme('system',dark),'light');
}
console.log('Workspace counts deduplicate queued drafts, exclude reversals and resolve all appearance modes.');
const invoice={number:42,dueDate:'2026-11-06',language:'no',company:{name:'Fixture AS',bankAccount:'1234 56 78903',email:'billing@example.invalid'},customer:{name:'Synthetic customer',email:'customer@example.invalid'},lines:[{quantity:2,unitPrice:500,discountPercent:10,vatRate:25}]};
const norwegian=invoiceEmailTemplate(invoice);
assert.equal(norwegian.recipient,'customer@example.invalid');
assert.equal(norwegian.subject,'Faktura 42 fra Fixture AS');
assert.match(norwegian.body,/1\s125,00/);
assert.match(norwegian.body,/6\. november 2026/);
assert.match(norwegian.body,/1234 56 78903/);
const english=invoiceEmailTemplate({...invoice,language:'en'});
assert.equal(english.subject,'Invoice 42 from Fixture AS');
assert.match(english.body,/6 November 2026/);
const paid=invoiceEmailTemplate({...invoice,paid:true});
assert.match(paid.body,/Betalingen er mottatt/);
assert.doesNotMatch(paid.body,/Forfallsdato|Oppgi fakturanummer/);
console.log('Invoice email templates use issued totals, due dates and payment status in Norwegian and English.');
