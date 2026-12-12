// Keep a non-zero øre balance visible when the compact whole-kr display would hide it.
export function formatMoney(amount, locale, currency, decimals = 0) {
  const value = Number.isFinite(Number(amount)) ? Number(amount) : 0;
  const digits = decimals === 0 && Math.abs(value) >= 0.005 && Math.abs(value) < 0.5 ? 2 : decimals;
  return new Intl.NumberFormat(locale, {
    style: 'currency', currency, minimumFractionDigits: digits, maximumFractionDigits: digits,
  }).format(value);
}
