// Codes are stable audit identifiers; labels describe a user-selected basis,
// never a determination of eligibility to charge interest or fees.
export const claimReasons = {
  lateInterest: [
    ['unpaid_due', 'Faktura ikke betalt innen forfall'],
    ['partial_late', 'Delbetaling etter forfallsdato'],
    ['paid_late', 'Faktura betalt etter forfallsdato'],
    ['agreed_interest', 'Avtalt forsinkelsesrente'],
  ],
  reminderFee: [['payment_reminder', 'Betalingspåminnelse etter forfall'], ['repeat_reminder', 'Ny betalingspåminnelse']],
  ownCollectionFee: [['collection_notice', 'Inkassovarsel etter manglende betaling'], ['collection_demand', 'Egeninkasso – betalingsoppfordring']],
  supplierCollectionCost: [['supplier_collection_cost', 'Mottatt dokumentert inkassosalær']],
  businessCompensation: [['business_compensation', 'Standardkompensasjon ved forsinket betaling']],
};
export function optionsForClaim(kind) { return [...(claimReasons[kind] || []), ['other', 'Annet – skriv selv']]; }
export function reasonLabel(code, language, fallback) {
  const labels = {
    unpaid_due: ['Invoice unpaid at due date', 'Hóa đơn chưa trả khi đến hạn'],
    partial_late: ['Partial payment after due date', 'Thanh toán một phần sau hạn'],
    paid_late: ['Invoice paid after due date', 'Hóa đơn trả sau hạn'],
    agreed_interest: ['Agreed late-payment interest', 'Lãi trả chậm theo thỏa thuận'],
    payment_reminder: ['Payment reminder after due date', 'Nhắc thanh toán sau hạn'],
    repeat_reminder: ['Additional payment reminder', 'Nhắc thanh toán tiếp theo'],
    collection_notice: ['Collection notice after non-payment', 'Thông báo thu hồi nợ'],
    collection_demand: ['Own collection payment demand', 'Yêu cầu thanh toán tự thu hồi'],
    supplier_collection_cost: ['Documented supplier collection fee', 'Phí thu hồi nợ có chứng từ'],
    business_compensation: ['Business compensation for late payment', 'Bồi thường trả chậm giữa doanh nghiệp'],
    other: ['Other – describe', 'Khác – tự nhập'],
  };
  return language === 'en' ? (labels[code]?.[0] || fallback) : language === 'vi' ? (labels[code]?.[1] || fallback) : fallback;
}
export function defaultClaimReason(kind, transaction = {}) {
  if (kind === 'lateInterest') {
    const due = transaction.dueDate || '';
    const latePayment = due && (transaction.payments || []).some(payment => payment.date > due && Number(payment.principalAmount ?? payment.amount) > 0);
    if (latePayment) return Number(transaction.principalRemainingAmount ?? transaction.remainingAmount) > 0 ? 'partial_late' : 'paid_late';
    if (Number(transaction.principalRemainingAmount ?? transaction.remainingAmount) === 0) return 'other';
    return 'unpaid_due';
  }
  if (kind === 'reminderFee' && (transaction.claims || []).some(c => c.kind === 'reminderFee' && !c.reversed)) return 'repeat_reminder';
  return (claimReasons[kind] || [])[0]?.[0] || 'other';
}
export function claimDescription({kind, reasonCode, customReason, note, transaction = {}}) {
  const custom = String(customReason || '').trim();
  if (reasonCode === 'other' && !custom) return '';
  const label = reasonCode === 'other' ? custom : (claimReasons[kind] || []).find(([code]) => code === reasonCode)?.[1];
  if (!label) return '';
  const number = String(transaction.invoiceNumber || '').trim();
  const due = String(transaction.dueDate || '').trim();
  const details = [number ? `Faktura ${number}` : '', due ? `forfall ${due}` : ''].filter(Boolean).join(' · ');
  return [label + (details ? ` (${details})` : ''), String(note || '').trim()].filter(Boolean).join('. ');
}
