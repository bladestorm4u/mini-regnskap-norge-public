// This module retains its original import path. Only the project's Swift starter
// chart and accounts supplied by the active company feed the guide and picker.
import { coreDefaultAccounts, suggestedVAT } from './defaultAccounts.js';

export const coreAccountsByCode = new Map(coreDefaultAccounts.map(row => [row.code, row]));

export const accountClasses = [...new Set(coreDefaultAccounts.map(a => Number(a.code[0])))].map(id => ({
  id, title_no: `Klasse ${id}`, title_en: `Class ${id}`, title_vi: `Loại ${id}`,
}));

// Imported company accounts normally carry an explicit category. Preview rows
// without one can still be identified by the code families used by the app.
function inferCategory(code) {
  if (code.startsWith('3')) return 'income';
  if (/^([4-7]|81)/.test(code)) return 'expense';
  return null;
}

function describeAccount(code, company, starter) {
  const name = company?.name || company?.name_no || starter?.name || code;
  const category = company?.category ?? company?.kind ?? starter?.category ?? inferCategory(code);
  const defaultVAT = company?.defaultVAT ?? suggestedVAT({ code, name, category });
  const groupCode = code.slice(0, 2);
  const accountStatus = !company ? 'reference' : starter ? 'company' : 'custom';
  return {
    code, name, category, defaultVAT, accountStatus, groupCode,
    classId: Number(code[0]),
    group_no: `Gruppe ${groupCode}`,
    group_en: `Group ${groupCode}`,
    group_vi: `Nhóm ${groupCode}`,
    help_no: company ? 'Konto i foretakets kontoplan.' : 'Fra startutvalget i Mini Regnskap.',
    help_en: company ? 'Account in the company chart.' : 'From the Mini Regnskap starter chart.',
    help_vi: company ? 'Tài khoản của doanh nghiệp.' : 'Thuộc danh sách ban đầu của Mini Regnskap.',
    inKjop: category === 'expense',
    inSalg: category === 'income' && code.startsWith('3'),
    mva: defaultVAT ? `${defaultVAT}%` : '',
  };
}

function companyByCode(companyAccounts) {
  const rows = new Map();
  for (const account of companyAccounts || []) {
    const code = String(account?.code ?? '').trim();
    if (code) rows.set(code, account);
  }
  return rows;
}

const byCode = (a, b) => a.code.localeCompare(b.code, 'en', { numeric: true });

// A starter account absent from the company chart is for information only.
export function buildGuideAccountList(companyAccounts = []) {
  const company = companyByCode(companyAccounts);
  const codes = new Set([...coreAccountsByCode.keys(), ...company.keys()]);
  return Array.from(codes, code => describeAccount(code, company.get(code), coreAccountsByCode.get(code)))
    .sort(byCode);
}

// A picker never offers an account merely because the starter chart contains it.
export function buildSelectableAccounts(companyAccounts = [], kind = 'all') {
  return Array.from(companyByCode(companyAccounts), ([code, row]) =>
    describeAccount(code, row, coreAccountsByCode.get(code)))
    .filter(a => kind === 'income' ? a.inSalg : kind === 'expense' ? a.inKjop : true)
    .sort(byCode);
}

// Company-specific favourites and group order.
const FAV_STORAGE_PREFIX = "miniregnskap_fav_accounts_";

export function getCustomFavorites(companyId = "default", kind = "all") {
  if (typeof window === "undefined" || !window.localStorage) {
    return new Set();
  }
  const key = `${FAV_STORAGE_PREFIX}${companyId || "default"}_${kind}`;
  const stored = window.localStorage.getItem(key);
  if (stored) {
    try {
      const arr = JSON.parse(stored);
      if (Array.isArray(arr)) return new Set(arr);
    } catch (e) {}
  }
  // Default initial seed if user has not customized yet
  if (kind === "salg") {
    return new Set(["3000", "3020", "3030", "3100", "3200", "3600", "3900"]);
  }
  if (kind === "kjop") {
    return new Set([
      "4000", "4030", "4300", "4330", "4500", "4600",
      "6300", "6340", "6400", "6550", "6600",
      "6700", "6800", "6900", "7100", "7140",
      "7320", "7500", "7770", "7790"
    ]);
  }
  return new Set([
    "1500", "1901", "1920", "2400", "2701", "2711",
    "3000", "4000", "4300", "5000", "6300", "6800", "7770"
  ]);
}

export function isCustomFavorite(code, companyId = "default", kind = "all") {
  const favs = getCustomFavorites(companyId, kind);
  return favs.has(code);
}

export function toggleCustomFavorite(code, companyId = "default", kind = "all") {
  if (typeof window === "undefined" || !window.localStorage) return false;
  const favs = getCustomFavorites(companyId, kind);
  let next;
  if (favs.has(code)) {
    favs.delete(code);
    next = false;
  } else {
    favs.add(code);
    next = true;
  }
  const key = `${FAV_STORAGE_PREFIX}${companyId || "default"}_${kind}`;
  window.localStorage.setItem(key, JSON.stringify(Array.from(favs)));
  // Dispatch custom event so all active selectors re-render their stars
  window.dispatchEvent(new CustomEvent("favorite-accounts-changed", { detail: { companyId, kind, code, next } }));
  return next;
}

// Dynamic Account Group Ordering (allows dragging/pinning frequently used groups to the top)
const GROUP_ORDER_STORAGE_PREFIX = "miniregnskap_group_order_";

export function getCustomGroupOrder(companyId = "default") {
  if (typeof window === "undefined" || !window.localStorage) {
    return [];
  }
  const key = `${GROUP_ORDER_STORAGE_PREFIX}${companyId || "default"}`;
  const stored = window.localStorage.getItem(key);
  if (stored) {
    try {
      const arr = JSON.parse(stored);
      if (Array.isArray(arr)) return arr.map(String);
    } catch (e) {}
  }
  return [];
}

export function saveCustomGroupOrder(orderArray, companyId = "default") {
  if (typeof window === "undefined" || !window.localStorage) return;
  const key = `${GROUP_ORDER_STORAGE_PREFIX}${companyId || "default"}`;
  const clean = Array.from(new Set((orderArray || []).map(String)));
  window.localStorage.setItem(key, JSON.stringify(clean));
  window.dispatchEvent(
    new CustomEvent("account-group-order-changed", {
      detail: { companyId, order: clean },
    })
  );
}

export function resetCustomGroupOrder(companyId = "default") {
  if (typeof window === "undefined" || !window.localStorage) return;
  const key = `${GROUP_ORDER_STORAGE_PREFIX}${companyId || "default"}`;
  window.localStorage.removeItem(key);
  window.dispatchEvent(
    new CustomEvent("account-group-order-changed", {
      detail: { companyId, order: [] },
    })
  );
}
