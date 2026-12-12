// Legacy documents have no trusted creation timestamp. Their original voucher
// sequence is a stable fallback, not a fabricated creation date.
export function selectRecentDocuments(items, year, query = '') {
  const term = query.trim().toLocaleLowerCase();
  return items.filter(item => {
    const draft = item.status === 'draft' && ['income', 'expense'].includes(item.type);
    const booked = ['invoice', 'purchase'].includes(item.source);
    return (draft || booked) && item.status !== 'reversed' && item.status !== 'deleted' &&
      String(item.date || item.invoiceDate || '').startsWith(`${year}-`) &&
      `${item.name || ''} ${item.reference || ''} ${item.invoiceNumber || ''}`.toLocaleLowerCase().includes(term);
  }).slice().sort((a, b) => {
    const aTime = Date.parse(a.createdAt || ''), bTime = Date.parse(b.createdAt || '');
    const aKnown = Number.isFinite(aTime), bKnown = Number.isFinite(bTime);
    if (aKnown !== bKnown) return aKnown ? -1 : 1;
    if (aKnown && aTime !== bTime) return bTime - aTime;
    const seq = (Number(b.number) || 0) - (Number(a.number) || 0);
    return seq || String(a.id || '').localeCompare(String(b.id || ''));
  }).slice(0, 5);
}

export function sortJournal(entries, direction = 'newest') {
  const sign = direction === 'oldest' ? 1 : -1;
  return [...entries].sort((a, b) => {
    const date = String(a.date || '').localeCompare(String(b.date || ''));
    const sequence = (Number(a.number) || 0) - (Number(b.number) || 0);
    return sign * (date || sequence || String(a.id || '').localeCompare(String(b.id || '')));
  });
}
