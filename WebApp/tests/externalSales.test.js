import test from 'node:test';
import assert from 'node:assert/strict';
import React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import {createServer} from 'vite';

const server = await createServer({server: {middlewareMode: true, hmr: false, ws: false}, appType: 'custom', logLevel: 'silent'});
const {
  default: ExternalSalesView,
  computeExternalSaleSummary,
  resolveDefaultOutputVATCode,
  validateExternalSaleForm,
} = await server.ssrLoadModule('/src/ExternalSalesView.jsx');
test.after(async () => server.close());

test('computeExternalSaleSummary computes expected settlement = gross sales - refunds - fee', () => {
  const lines = [
    { description: 'Salg 25%', grossAmount: '12500.00', revenueAccount: '3000', taxCode: 'output25', isRefund: false },
    { description: 'Salg 15%', grossAmount: '2300.00', revenueAccount: '3030', taxCode: 'output15', isRefund: false },
    { description: 'Retur 25%', grossAmount: '500.00', revenueAccount: '3000', taxCode: 'output25', isRefund: true },
  ];
  const res = computeExternalSaleSummary(lines, '150.50');
  assert.equal(res.isValid, true);
  assert.equal(res.grossSalesOre, 1480000);
  assert.equal(res.refundsOre, 50000);
  assert.equal(res.feeOre, 15050);
  assert.equal(res.expectedSettlementOre, 1414950);
  assert.equal(res.expectedSettlement, 14149.5);
});

test('computeExternalSaleSummary returns null expectedSettlement when a line amount is invalid or non-positive', () => {
  const invalidLines = [
    { description: 'Salg', grossAmount: '0', revenueAccount: '3000', taxCode: 'output25', isRefund: false },
  ];
  const res = computeExternalSaleSummary(invalidLines, '0');
  assert.equal(res.isValid, false);
  assert.equal(res.expectedSettlement, null);
});

test('resolveDefaultOutputVATCode maps class 3 accounts and respects companyVATRegistered', () => {
  const chart = [
    { code: '3000', name: 'Salgsinntekt, avgiftspliktig', defaultVAT: 25 },
    { code: '3030', name: 'Salgsinntekt mat, middels sats', defaultVAT: 15 },
    { code: '3100', name: 'Salgsinntekt, avgiftsfri', defaultVAT: 0 },
  ];
  assert.equal(resolveDefaultOutputVATCode('3000', chart, true), 'output25');
  assert.equal(resolveDefaultOutputVATCode('3030', chart, true), 'output15');
  assert.equal(resolveDefaultOutputVATCode('3100', chart, true), 'none');
  assert.equal(resolveDefaultOutputVATCode('3000', chart, false), 'none');
});

test('validateExternalSaleForm enforces platform, period order, class 3 account, positive line amounts, and non-negative fee', () => {
  const validBase = {
    platform: 'Z-rapport',
    periodStart: '2026-11-01',
    periodEnd: '2026-11-01',
    lines: [{ description: 'Dagsomsetning', grossAmount: '1000', revenueAccount: '3000', taxCode: 'output25', isRefund: false }],
    feeAmount: '25',
    settlementAccount: '1570',
    language: 'no',
  };
  assert.equal(validateExternalSaleForm(validBase), null);
  assert.match(validateExternalSaleForm({ ...validBase, platform: '   ' }), /plattform/i);
  assert.match(validateExternalSaleForm({ ...validBase, periodStart: '2026-11-05', periodEnd: '2026-11-01' }), /Fra-datoen/i);
  assert.match(
    validateExternalSaleForm({
      ...validBase,
      lines: [{ description: 'Feil konto', grossAmount: '1000', revenueAccount: '4000', taxCode: 'none', isRefund: false }],
    }),
    /klasse 3/i
  );
  assert.match(
    validateExternalSaleForm({
      ...validBase,
      lines: [{ description: 'Null', grossAmount: '0', revenueAccount: '3000', taxCode: 'none', isRefund: false }],
    }),
    /positivt bruttobeløp/i
  );
  assert.match(validateExternalSaleForm({ ...validBase, feeAmount: '-10' }), /negativt/i);
});

test('ExternalSalesView renders form and language variants cleanly', () => {
  const htmlNo = renderToStaticMarkup(React.createElement(ExternalSalesView, { language: 'no', transactions: [] }));
  assert.match(htmlNo, /Registrer annet salg/);
  assert.match(htmlNo, /Bruk konto 1570 hvis plattformen holder tilbake beløpet/);

  const htmlVi = renderToStaticMarkup(React.createElement(ExternalSalesView, { language: 'vi', transactions: [] }));
  assert.match(htmlVi, /Ghi nhận doanh thu khác/);
});
