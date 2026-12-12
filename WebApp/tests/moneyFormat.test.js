import { test } from 'node:test';
import assert from 'node:assert/strict';
import { formatMoney } from '../src/moneyFormat.js';

test('compact NOK preserves small positive and negative balances', () => {
  const f = value => formatMoney(value, 'nb-NO', 'NOK').replace(/\s/g, ' ');
  assert.match(f(0.34), /0,34/);
  assert.match(f(-0.34), /[−-]0,34/);
  assert.match(f(0), /0 kr/);
  assert.match(f(1), /1 kr/);
  assert.match(f(1234), /1 234 kr/);
  assert.match(formatMoney(0.34, 'en-GB', 'NOK'), /0\.34/);
  assert.match(formatMoney(0.34, 'vi-VN', 'NOK'), /0,34/);
  assert.match(f(0.5), /1 kr/);
  assert.match(formatMoney(1, 'nb-NO', 'NOK', 2), /1,00/);
});

test('all supported locales retain positive and negative øre without changing the underlying amount', () => {
  for (const locale of ['nb-NO', 'en-GB', 'vi-VN']) {
    for (const value of [0.01, 0.34, -0.01, -0.34]) {
      const text = formatMoney(value, locale, 'NOK');
      assert.match(text, locale === 'en-GB' ? /0\.(01|34)/ : /0,(01|34)/, `${locale}: ${value} -> ${text}`);
      if (value < 0) assert.match(text, /[-−]/, `${locale}: missing minus sign`);
    }
  }
});
