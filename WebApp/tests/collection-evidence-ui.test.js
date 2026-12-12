import test from 'node:test';
import assert from 'node:assert/strict';
import React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import {createServer} from 'vite';
const server=await createServer({server:{middlewareMode: true, hmr: false, ws: false},appType:'custom',logLevel:'silent'});
const {default:Panel,collectionNoticeHasValidDates,isDistinctReview,computeRelatedPartyCutoff,validateFactsEstablishedDate}=await server.ssrLoadModule('/src/CollectionEvidencePanel.jsx');
test.after(async()=>server.close());
const tx={documentID:'invoice-a',journalID:'journal-a',dueDate:'2026-01-01',principalRemainingAmount:50,collectionWorkflowEvents:[{id:'one',kind:'reminder',occurredOn:'2026-01-05'},{id:'two',kind:'dispute',occurredOn:'2026-01-10'}],canVerifyLegacyVATOrigin:true};
const render=(props={})=>renderToStaticMarkup(React.createElement(Panel,{transaction:tx,language:'no',onRecordEvent:()=>{},onVerifyOrigin:()=>{},defaultExpanded:true,...props}));
test('follow-up panel is collapsed by default while retaining its accessible summary',()=>{
 const h=render({defaultExpanded:false}); assert.match(h,/aria-expanded="false"/); assert.match(h,/Registrerte purringer/); assert.doesNotMatch(h,/Registrer hendelse<\/button>/);
});
test('collection notice requires date after original invoice due and at least 14 days from notice',()=>{
 assert.equal(collectionNoticeHasValidDates('2026-01-02','2026-01-16','2026-01-01'),true);
 assert.equal(collectionNoticeHasValidDates('2026-01-02','2026-01-15','2026-01-01'),false);
 assert.equal(collectionNoticeHasValidDates('2026-01-01','2026-02-01','2026-01-01'),false);
 assert.equal(collectionNoticeHasValidDates('2026-02-30','2026-03-20','2026-01-01'),false);
 assert.equal(collectionNoticeHasValidDates('2026-01-02','2026-01-16',''),false);
});
test('requires two distinct named attestations',()=>{
 assert.equal(isDistinctReview(' Anna ', 'anna'),false);
 assert.equal(isDistinctReview('Anna',' '),false);
 assert.equal(isDistinctReview('Anna','Bjørn'),true);
});
test('timeline counts recorded reminders without asserting legal eligibility or sending',()=>{
 const h=render(); assert.match(h,/Registrerte purringer/);assert.match(h,/>1<\/span>/);
 assert.match(h,/Registreringen sender ikke purringer/);assert.match(h,/ikke vilkårene/);
 assert.match(h,/Bekreft opprinnelig MVA-termin/);assert.match(h,/ikke elektronisk identitetskontroll/);
});
test('paid or disputed invoices display restrictions and paid record button is disabled',()=>{
 const h=render({transaction:{...tx,principalRemainingAmount:0,isDisputed:true}});
 assert.match(h,/Aktiv tvist/);assert.match(h,/ikke utestående hovedstol/);assert.match(h,/<button[^>]*disabled=""[^>]*>Registrer hendelse/);
});
test('language variants preserve disclaimer, hide verification for unverifiable origin',()=>{
 const en=render({language:'en',transaction:{...tx,canVerifyLegacyVATOrigin:false}});
 assert.match(en,/Recording does not send/); assert.doesNotMatch(en,/Verify original VAT period/);
 const vi=render({language:'vi'}); assert.match(vi,/không gửi nhắc nợ/);assert.match(vi,/không phải xác thực danh tính điện tử/);
});
test('date-derived VAT origin remains an unverified hint and recorded security appears in the timeline',()=>{
 const h=render({transaction:{...tx,vatOrigin:{year:2026,term:1,provenance:'derivedFromJournalDate'},securityEvents:[{id:'security-1',kind:'established',effectiveOn:'2026-01-02'}]}});
 assert.match(h,/Ikke bekreftet – kun forslag fra bilagsdato/); assert.match(h,/Sikkerhet etablert/);
});
test('CLOSURE-05 related party 24-month rule is a cutoff deadline (avskjæring), never a waiting period, and locks MVA when expired while exempting <=2025 origin',()=>{
 assert.equal(typeof computeRelatedPartyCutoff,'function');
 const active=computeRelatedPartyCutoff('2026-01-10',2026,'2027-06-01',0);
 assert.equal(active.baseCutoffDate,'2028-01-10');
 assert.equal(active.isExpired,false);
 assert.equal(active.mvaBranchPermanentlyLocked,false);
 const near=computeRelatedPartyCutoff('2026-01-10',2026,'2027-11-15',0);
 assert.equal(near.approachingExpiry,true);
 assert.equal(near.isExpired,false);
 const expired=computeRelatedPartyCutoff('2026-01-10',2026,'2028-01-15',0);
 assert.equal(expired.isExpired,true);
 assert.equal(expired.mvaBranchPermanentlyLocked,true);
 const extended=computeRelatedPartyCutoff('2026-01-10',2026,'2028-02-01',30);
 assert.equal(extended.isExpired,false);
 const pre2026=computeRelatedPartyCutoff('2025-11-10',2025,'2028-05-01',0);
 assert.equal(pre2026.transitionExemptPre2026,true);
 assert.equal(pre2026.isExpired,false);
 assert.equal(pre2026.mvaBranchPermanentlyLocked,false);
});
test('factsEstablishedOn validation enforces ground b 6-month + 3-reminder prerequisites on factsEstablishedOn',()=>{
 assert.equal(typeof validateFactsEstablishedDate,'function');
 const tooEarly=validateFactsEstablishedDate('sixMonthsAfterDueWithThreeReminders','2026-06-15','2026-09-01','2026-01-24',['2026-02-10','2026-03-10','2026-04-10']);
 assert.equal(tooEarly.valid,false);
 assert.match(tooEarly.reason,/6 måneder/);
 const tooFewReminders=validateFactsEstablishedDate('sixMonthsAfterDueWithThreeReminders','2026-08-01','2026-09-01','2026-01-24',['2026-02-10','2026-03-10','2026-08-15']);
 assert.equal(tooFewReminders.valid,false);
 assert.match(tooFewReminders.reason,/3 dokumenterte purringer/);
 const validB=validateFactsEstablishedDate('sixMonthsAfterDueWithThreeReminders','2026-08-01','2026-09-01','2026-01-24',['2026-02-10','2026-03-10','2026-04-10']);
 assert.equal(validB.valid,true);
});
test('K2 conclusion panel renders FMVA § 4-7-1 a-d grounds, three independent assessments, evaluate/preview/commit separation, and existing case recovery/reversal controls',()=>{
 const h=render({
  defaultK2Open:true,
  transaction:{
   ...tx,
   isDisputed:false,
   relatedPartyCutoff:{invoicedOn:'2026-01-01',baseCutoffDate:'2028-01-01',effectiveCutoffDate:'2028-01-01',extensionDays:0,isExpired:false,approachingExpiry:true,daysRemaining:45,transitionExemptPre2026:false,mvaBranchPermanentlyLocked:false,explanation:'24-månedersfristen nærmer seg utløp'},
   badDebtCases:[{id:'case-1',status:'writtenOff',writtenOffAmount:50,recoveredAmount:0,vatCorrectionAmount:10,writeOffDate:'2026-06-15',isReversed:false,ground:'insolvencyProceedings'}]
  }
 });
 assert.match(h,/FMVA § 4-7-1/);
 assert.match(h,/Vurder vilkår/);
 assert.match(h,/Forhåndsvis føring/);
 assert.match(h,/Bokfør tapsføring/);
 assert.match(h,/Regnskap \(7830\/1580\)/);
 assert.match(h,/Skatt \(sktl\. § 6-2\)/);
 assert.match(h,/MVA \(MVAL § 4-7\)/);
 assert.match(h,/Reverser tapsføring/);
 assert.match(h,/Registrer inngang/);
});
