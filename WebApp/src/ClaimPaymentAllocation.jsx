import React from 'react';

export default function ClaimPaymentAllocation({ transaction, amount, account, language, money, claimKindLabel, automatic, manual, setManual, inputClass }) {
  const L = (no, en, vi) => language === 'vi' ? vi : language === 'en' ? en : no;
  const claims = (transaction.claims || []).filter(c => !c.reversed && Number(c.remainingAmount) > 0);
  if (!claims.length) return null;
  const setValue = (key, value) => setManual(current => ({ ...current, [key]: value }));
  return <div className="rounded-xl border border-slate-200 bg-slate-50/80 p-3.5 text-[13px] text-slate-600">
    <p className="mb-1 font-semibold text-slate-800">{L('Fordeling av betaling','Payment allocation','Phân bổ thanh toán')}</p>
    <label className="flex items-center gap-2 py-1">
      <input type="checkbox" checked={manual !== null} onChange={event => setManual(event.target.checked ? {
        principal: automatic.principalAmount,
        ...Object.fromEntries(automatic.claimAllocations.map(item => [item.claimID, item.amount]))
      } : null)}/>
      {L('Fordel beløpet selv','Choose the allocation','Tự phân bổ số tiền')}
    </label>
    {manual === null ? <>
      <p>{L('Hovedstol','Principal','Tiền gốc')}: {money(Number(automatic.principalAmount), 2)}</p>
      {automatic.claimAllocations.map(item => <p key={item.claimID}>{claimKindLabel(item.kind)}: {money(Number(item.amount), 2)}</p>)}
    </> : <div className="space-y-2">
      <label className="flex items-center justify-between gap-2"><span>{L('Hovedstol','Principal','Tiền gốc')} ({money(transaction.principalRemainingAmount || 0, 2)})</span>
        <input aria-label={L('Hovedstol','Principal','Tiền gốc')} type="number" min="0" step="0.01" className={inputClass + ' w-28 font-mono'} value={manual.principal ?? ''} onChange={event => setValue('principal', event.target.value)}/>
      </label>
      {claims.map(claim => <label key={claim.id} className="flex items-center justify-between gap-2"><span>{claimKindLabel(claim.kind)} ({money(claim.remainingAmount, 2)})</span>
        <input aria-label={claimKindLabel(claim.kind)} type="number" min="0" step="0.01" className={inputClass + ' w-28 font-mono'} value={manual[claim.id] ?? ''} onChange={event => setValue(claim.id, event.target.value)}/>
      </label>)}
    </div>}
    <details className="mt-2"><summary className="cursor-pointer font-medium text-blue-600">{L('Vis bokføring','Show journal entry','Xem bút toán')}</summary>
      <p className="mt-1">{transaction.purchaseID ? L('Debet','Debit','Nợ') + ' 2400 · ' + L('Kredit','Credit','Có') + ' ' + account : L('Debet','Debit','Nợ') + ' ' + account + ' · ' + L('Kredit','Credit','Có') + ' 1500'} · {money(Number(amount) || 0, 2)} · {L('Ingen MVA','No VAT','Không MVA')}</p>
    </details>
  </div>;
}
