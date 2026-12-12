import test from 'node:test';
import assert from 'node:assert/strict';
import React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import {createServer} from 'vite';
const server = await createServer({server: {middlewareMode: true, hmr: false, ws: false}, appType: 'custom', logLevel: 'silent'});
const {default: Form, suggestedAllocationDate, allocationDateNeedsWarning, formatAllocationDate} =
  await server.ssrLoadModule('/src/LinkExistingPostingForm.jsx');
test.after(async () => server.close());

const candidate = (earliest, date = '2026-10-15') => ({
  journalID: 'journal-a',
  postingIndex: 1,
  date,
  status: 'eligible',
  availableAmount: 1000,
  earliestAllocatableDate: earliest
});

test('suggests the earliest valid date only when the default date falls before it', () => {
  assert.equal(suggestedAllocationDate(candidate('2026-10-31'), '2026-10-15'), '2026-10-31');
  assert.equal(suggestedAllocationDate(candidate('2026-10-31'), '2026-11-01'), null);
  assert.equal(suggestedAllocationDate(candidate(null), '2026-10-15'), null);
  assert.equal(suggestedAllocationDate(candidate('2026-10-31'), '2026-10-31'), null);
  assert.equal(suggestedAllocationDate(candidate('2026-10-31'), null), '2026-10-31');
});

test('warns only when the chosen date is earlier than the earliest valid date', () => {
  assert.equal(allocationDateNeedsWarning('2026-10-15', candidate('2026-10-31')), true);
  assert.equal(allocationDateNeedsWarning('2026-10-31', candidate('2026-10-31')), false);
  assert.equal(allocationDateNeedsWarning('2026-11-01', candidate('2026-10-31')), false);
  assert.equal(allocationDateNeedsWarning('', candidate('2026-10-31')), false);
  assert.equal(allocationDateNeedsWarning('2026-10-15', null), false);
});

test('formats ISO dates as Norwegian dd.mm.yyyy without touching non-dates', () => {
  assert.equal(formatAllocationDate('2026-10-31'), '31.10.2026');
  assert.equal(formatAllocationDate('2026-08-31'), '31.08.2026');
  assert.equal(formatAllocationDate('garbage'), 'garbage');
  assert.equal(formatAllocationDate(null), null);
});

test('form renders its loading state without crashing', () => {
  const h = renderToStaticMarkup(React.createElement(Form, {
    transaction: {id: 'invoice-a', principalRemainingAmount: 100},
    side: 'sale',
    language: 'no',
    today: '2026-10-31',
    inputClass: 'in',
    secondaryButtonClass: 'sb',
    primaryButtonClass: 'pb',
    focusClass: 'fc',
    money: v => String(v),
    onCandidates: () => Promise.resolve([]),
    onAllocate: () => {},
    onClose: () => {},
    onComplete: () => {},
    onError: () => {},
    onSuccess: () => {}
  }));
  assert.match(h, /Leter etter åpne posteringer/);
});
