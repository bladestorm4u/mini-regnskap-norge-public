import { test } from 'node:test';
import assert from 'node:assert/strict';
import { selectRecentDocuments, sortJournal } from '../src/recentDocuments.js';

test('recent documents use creation time, never payment or document date', () => {
  const input = [
    {id:'old',source:'invoice',date:'2026-10-25',number:1,createdAt:'2026-10-01T10:00:00Z',updatedAt:'2026-10-27T00:00:00Z'},
    {id:'new',source:'purchase',date:'2026-01-01',number:2,createdAt:'2026-10-27T10:00:00Z'},
    {id:'payment',source:'payment',date:'2026-10-27',number:3,createdAt:'2026-10-27T11:00:00Z'},
    {id:'claim',source:'supplementaryClaim',date:'2026-10-27',number:4},
    {id:'reversed',source:'purchase',status:'reversed',date:'2026-10-27',number:5},
    {id:'other-year',source:'invoice',date:'2025-01-01',number:6},
    {id:'draft',status:'draft',type:'income',date:'2026-10-01',createdAt:'2026-10-27T10:00:00Z'},
    {id:'legacy',source:'invoice',date:'2026-12-31',number:9},
  ];
  assert.deepEqual(selectRecentDocuments(input, 2026).map(x=>x.id), ['new','draft','old','legacy']);
  assert.equal(selectRecentDocuments(input, 2026).some(x=>x.id==='payment'), false);
  assert.equal(input[0].id, 'old');
  assert.deepEqual(selectRecentDocuments([], 2026), []);
});

test('journal sorts date and sequence without mutating entries', () => {
  const rows=[{id:'payment',date:'2026-02-01',number:8},{id:'claim',date:'2026-01-01',number:6},{id:'reverse',date:'2026-02-01',number:9}];
  assert.deepEqual(sortJournal(rows).map(x=>x.id),['reverse','payment','claim']);
  assert.deepEqual(sortJournal(rows,'oldest').map(x=>x.id),['claim','payment','reverse']);
  assert.deepEqual(rows.map(x=>x.number),[8,6,9]);
});

test('recent limit and ties are deterministic across input order and later payment edits', () => {
  const docs = Array.from({length: 7}, (_, i) => ({
    id: `sale-${i}`, source: i % 2 ? 'purchase' : 'invoice', date: '2026-01-01',
    number: i + 1, createdAt: '2026-10-27T12:00:00Z', amount: 100,
  }));
  const first = selectRecentDocuments(docs, 2026).map(item => item.id);
  assert.deepEqual(first, ['sale-6', 'sale-5', 'sale-4', 'sale-3', 'sale-2']);
  docs[0].updatedAt = '2099-01-01T00:00:00Z';
  docs[0].isSettled = true;
  assert.deepEqual(selectRecentDocuments([...docs].reverse(), 2026).map(item => item.id), first);
});

test('journal ordering follows booking date before posting sequence', () => {
  const entries = [
    {id:'later-entry-old-date', date:'2026-01-01', number:20},
    {id:'earlier-entry-new-date', date:'2026-10-01', number:3},
    {id:'same-day-reversal', date:'2026-10-01', number:21},
  ];
  assert.deepEqual(sortJournal(entries).map(x=>x.id), ['same-day-reversal','earlier-entry-new-date','later-entry-old-date']);
  assert.deepEqual(sortJournal(entries, 'oldest').map(x=>x.id), ['later-entry-old-date','earlier-entry-new-date','same-day-reversal']);
});
