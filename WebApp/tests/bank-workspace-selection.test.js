import test from 'node:test';
import assert from 'node:assert/strict';
import React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import {createServer} from 'vite';

const server = await createServer({server:{middlewareMode: true, hmr: false, ws: false},appType:'custom',logLevel:'silent'});
const {default:BankWorkspace} = await server.ssrLoadModule('/src/BankWorkspace.jsx');
test.after(async()=>server.close());

const banks = [
  {id:'a',name:'DNB',accountNumber:'0000 00 00042',code:'1920',supportsBankStatementReconciliation:true},
  {id:'b',name:'Nordea',accountNumber:'8601 11 22222',code:'1920',supportsBankStatementReconciliation:true},
  {id:'v',name:'Vipps',accountNumber:'merchant',code:'1925',supportsBankStatementReconciliation:false},
];
const statement=(id, bankAccountID)=>({id,bankAccountID,attribution:bankAccountID?'stamped':'unattributed',account:'1920',fileName:id+'.csv',start:'2026-01-01',end:'2026-01-31',lines:[],unmatchedEntries:[],bookBalance:0});
const html=(props)=>renderToStaticMarkup(React.createElement(BankWorkspace,{language:'no',banks,accounts:[{code:'1920',name:'Bankinnskudd'}],statements:[],onAssign:()=>{},...props}));

test('selector displays actual bank identities, separates shared GL, excludes providers',()=>{
  const result=html({initialBankID:'b',statements:[statement('bank-a','a'),statement('bank-b','b')]});
  assert.match(result,/>DNB · 0000.00.00042 \(1920\)</);
  assert.match(result,/<option value="b" selected="">Nordea · 8601.11.22222 \(1920\)<\/option>/);
  assert.doesNotMatch(result,/>Vipps · merchant/);
  assert.match(result,/bank-b\.csv/);
  assert.doesNotMatch(result,/bank-a\.csv/);
});

test('missing explicit bank never falls back to a different identity',()=>{
  const result=html({initialBankID:'missing',statements:[statement('legacy',null)]});
  assert.match(result,/<option value="" selected="">Velg en bankkonto<\/option>/);
  assert.match(result,/legacy\.csv/);
  assert.match(result,/Kontoutskrifter uten banktilhørighet/);
  assert.match(result,/type="file"[^>]*disabled=""/);
});

test('without configured banks import remains disabled and legacy stays available for manual review',()=>{
  const result=html({banks:[],statements:[statement('legacy',null)]});
  assert.match(result,/Legg til en bankkonto i innstillingene/);
  assert.match(result,/Kontoutskrifter uten banktilhørighet/);
  assert.match(result,/type="file"[^>]*disabled=""/);
});

test('conflicted statements remain visible after selected bank changes GL',()=>{
  const conflict={...statement('changed-gl','a'),attribution:'conflicted',account:'1910'};
  const result=html({initialBankID:'a',statements:[conflict]});
  assert.match(result,/Kontoutskrifter med motstridende banktilknytning/);
  assert.match(result,/changed-gl\.csv/);
});


test('orphaned legacy statements remain visible without suggesting an unrelated bank',()=>{
  const orphan={...statement('orphan',null),account:'1910'};
  const result=html({initialBankID:'a',statements:[orphan]});
  assert.match(result,/orphan\.csv/);
  assert.match(result,/Ingen konfigurert bank har denne regnskapskontoen/);
  assert.match(result,/orphan\.csv[^<]* · 1910/);
  assert.match(result,/<button disabled=""[^>]*>Tildel kontoutskrift<\/button>/);
});

test('IBAN-only bank shows its actual identifier',()=>{
  const result=html({banks:[{id:'foreign',name:'Foreign Bank',accountNumber:'',iban:'NO0012345678903',code:'1920:1',supportsBankStatementReconciliation:true}],initialBankID:'foreign'});
  assert.match(result,/Foreign Bank · NO0012345678903 \(1920:1\)/);
});
