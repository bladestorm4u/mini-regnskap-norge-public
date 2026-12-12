import React, { useState } from 'react';
import WorkspaceInput from './WorkspaceInput.jsx';
import {optionsForClaim, defaultClaimReason, claimDescription, reasonLabel} from './claimReasons.js';

export default function SupplementaryClaimForm({ transaction, side, language, today, defaultDue, inputClass, secondaryButtonClass, primaryButtonClass, focusClass, money, onPreview, onCalculate, onIssue, onClose, onComplete = onClose, onError, onSuccess, defaultInterestMethod = "automatic", officialRates = [] }) {
  const L = (no, en, vi) => language === 'vi' ? vi : language === 'en' ? en : no;
  const [draft, setDraft] = useState({ kind: 'lateInterest', reasonCode: defaultClaimReason('lateInterest', transaction), customReason: '', note: '', amount: '', date: today, interestThrough: today, interestMethod: defaultInterestMethod, debtorType: '', businessConfirmed: false, agreedRate: '', agreedEffectiveFrom: '', dueDate: defaultDue, reference: '', files: [], statutoryCollectionCostConfirmed: false, collectionNoticeDate: '', isDisputed: false, claimConfirmed: false });
  const [preview, setPreview] = useState(null);
  const [calculation, setCalculation] = useState(null);
  const [busy, setBusy] = useState(false);
  const update = patch => { setDraft(old => ({ ...old, ...patch, claimConfirmed: false })); setPreview(null); if (['date','kind','interestThrough','interestMethod','debtorType','agreedRate','agreedEffectiveFrom'].some(k => k in patch)) setCalculation(null); };
  const isInterest = side === 'sale' && draft.kind === 'lateInterest';
  const isCalculated = isInterest && draft.interestMethod !== 'manual';
  const id = transaction.purchaseID || transaction.documentID;
  const basis = claimDescription({...draft, transaction});
  const label = 'block text-[13px] font-medium text-slate-600';
  const input = inputClass + ' mt-1';
  return <form className="space-y-3.5" onSubmit={async event => {
    event.preventDefault();
    if (!preview || !onIssue) return;
    setBusy(true);
    try {
      await onIssue({ ...draft, basis, id, side, amount: Number(preview.amount).toFixed(2) });
      onComplete(); onSuccess(L('Tilleggskravet er bokført.', 'Claim recorded.', 'Đã ghi nhận khoản yêu cầu.'));
    } catch (error) { onError(error.message); } finally { setBusy(false); }
  }}>
    <p className="rounded-xl border border-slate-200 bg-slate-50/80 p-3.5 text-[12px] text-slate-600">{L('Beregningen er kun et forslag. Kravet må komme i tillegg til fakturabeløpet og dokumenteres før bokføring. Betaling registreres separat.', 'A calculation is only a proposal. The claim must be additional to the invoice amount and documented before posting. Payment is recorded separately.', 'Tính thử chưa tạo bút toán. Khoản này phải nằm ngoài số tiền hóa đơn và có chứng từ trước khi ghi sổ; thanh toán được ghi riêng.')}</p>
    <label className={label}>{L('Type renter / gebyr', 'Interest / fee type', 'Loại lãi / phí')}
      <select className={input} value={draft.kind} onChange={e => update({ kind: e.target.value, reasonCode: defaultClaimReason(e.target.value, transaction), amount: '' })}>
        <option value="lateInterest">{L('Forsinkelsesrenter','Late-payment interest','Lãi trả chậm')}</option>
        <option value="reminderFee">{L('Purregebyr','Reminder fee','Phí nhắc nợ')}</option>
        {side === 'purchase' ? <option value="supplierCollectionCost">{L('Inkassosalær uten MVA','Collection fee without VAT','Phí thu hồi nợ không MVA')}</option> : <>
          <option value="ownCollectionFee">{L('Egeninkasso','Own collection fee','Phí tự thu hồi nợ')}</option>
          <option value="businessCompensation">{L('Standardkompensasjon B2B','Business compensation','Bồi thường giữa doanh nghiệp')}</option>
        </>}
      </select>
    </label>
    {isInterest && <>
      <p className="text-[12px] text-slate-600">{L('Forfall opprinnelig faktura','Original invoice due date','Hạn hóa đơn gốc')}: {transaction.dueDate}</p>
      <label className={label}>{L('Rentemetode','Interest method','Phương pháp tính lãi')}
        <select className={input} value={draft.interestMethod} onChange={e => update({interestMethod:e.target.value, amount:''})}>
          <option value="automatic">{L('Automatisk – offentlig forsinkelsesrente','Automatic – statutory rate','Tự động – lãi theo luật')}</option>
          <option value="manual">{L('Manuelt rentebeløp','Manual interest amount','Nhập tiền lãi thủ công')}</option>
          <option value="agreed">{L('Avtalt rentesats','Agreed interest rate','Lãi suất thỏa thuận')}</option>
        </select>
      </label>
      {draft.interestMethod === 'automatic' && <p className="text-[12px] text-slate-600">{(() => { const rate = officialRates.find(r => r.from <= draft.interestThrough && draft.interestThrough <= r.through); return rate ? <>{L('Offisiell sats','Official rate','Lãi suất chính thức')}: {rate.percent} % · {rate.from} – {rate.through} · <a className="text-blue-600 underline" href={rate.source} target="_blank" rel="noreferrer">Finanstilsynet</a></> : L('Ingen kontrollert sats for valgt dato.','No verified rate for the selected date.','Chưa có lãi suất được xác minh cho ngày này.'); })()}</p>}
      {draft.interestMethod !== 'automatic' && <label className={label}>{L('Kundetype','Customer type','Loại khách hàng')}
        <select required className={input} value={draft.debtorType} onChange={e => update({debtorType:e.target.value, businessConfirmed:false})}><option value="">{L('Velg kundetype','Select customer type','Chọn loại khách')}</option><option value="business">{L('Virksomhet','Business','Doanh nghiệp')}</option><option value="consumer">{L('Forbruker','Consumer','Người tiêu dùng')}</option></select>
      </label>}
      {draft.interestMethod !== 'automatic' && draft.debtorType === 'business' && <label className="flex items-start gap-2 text-[13px] text-slate-600"><input type="checkbox" required checked={draft.businessConfirmed} onChange={e=>update({businessConfirmed:e.target.checked})}/>{L('Jeg bekrefter at kravet gjelder kundens virksomhet.','I confirm the claim relates to the customer’s business.','Tôi xác nhận khoản nợ thuộc hoạt động kinh doanh của khách.')}</label>}
      {draft.interestMethod === 'agreed' && <div className="grid grid-cols-2 gap-3">
        <label className={label}>{L('Avtalt rente (% per år)','Agreed rate (% per year)','Lãi thỏa thuận (%/năm)')}<input type="number" min="0" max="1000" step="0.01" required className={input} value={draft.agreedRate} onChange={e=>update({agreedRate:e.target.value})}/></label>
        <label className={label}>{L('Avtalt sats gjelder fra','Rate effective from','Ngày hiệu lực')}<WorkspaceInput type="date" required language={language} className={input} value={draft.agreedEffectiveFrom} onChange={e=>update({agreedEffectiveFrom:e.target.value})}/></label>
      </div>}
      {draft.interestMethod === 'agreed' && <p className="text-[12px] text-slate-600">{L('Før avtalt virkningsdato brukes offentlig forsinkelsesrente. Avtalen må dokumenteres.','Before the effective date, the statutory rate applies. The agreement must be documented.','Trước ngày hiệu lực, dùng lãi suất theo luật. Cần có chứng từ thỏa thuận.')}</p>}
      {draft.interestMethod === 'manual' && <p className="text-[12px] text-amber-700">{L('Manuelt beløp må begrunnes og dokumenteres. En sammenligning betyr ikke at beløpet er lovlig.','A manual amount needs a documented basis. A comparison does not establish legality.','Tiền lãi thủ công cần có căn cứ và chứng từ. So sánh không xác nhận tính hợp pháp.')}</p>}
      {draft.interestMethod !== 'automatic' && <p className="text-[12px] text-slate-600">{L('Offentlige satser','Statutory rates','Lãi suất theo luật')}: <a className="text-blue-600 underline" href="https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/" target="_blank" rel="noreferrer">Finanstilsynet</a></p>}
      <label className={label}>{L('Beregn rente til dato','Calculate interest through','Tính lãi đến ngày')}<WorkspaceInput type="date" required language={language} className={input} value={draft.interestThrough} onChange={e=>update({interestThrough:e.target.value})}/></label>
    </>}
    <div className="grid grid-cols-2 gap-3">
      <label className={label}>{L('Beløp (kr)','Amount (kr)','Số tiền (kr)')}
        <input className={input + ' font-mono'} type="number" step="0.01" min="0.01" required={!isCalculated} readOnly={isCalculated} value={draft.amount} onChange={e => update({ amount: e.target.value })} placeholder={isCalculated ? L('Beregn automatisk','Calculate automatically','Tự tính') : ''}/>
      </label>
      <label className={label}>{L('Kravdato','Claim date','Ngày yêu cầu')}
        <WorkspaceInput className={input} type="date" required language={language} value={draft.date} onChange={e => update({ date: e.target.value })}/>
      </label>
    </div>
    {isInterest && <div className="text-[12px] text-slate-600">
      <button type="button" disabled={busy || !onCalculate} className={secondaryButtonClass + ' ' + focusClass}
        onClick={async () => {
          setBusy(true);
          try {
            const result = await onCalculate({ ...draft, id });
            setCalculation(result);
            if (draft.interestMethod !== "manual") setDraft(old => ({ ...old, amount: Number(result.amount).toFixed(2) }));
            setPreview(null);
          } catch (error) { setCalculation(null); onError(error.message); } finally { setBusy(false); }
        }}>{L('Beregn rente','Calculate interest','Tính thử tiền lãi')}</button>
      {calculation && <div className="mt-1"><p>{L('Forslag','Proposal','Dự tính')}: {money(calculation.amount, 2)} · {calculation.firstDay} – {calculation.lastDay}</p><p>{L('Offentlig sammenligning','Statutory comparison','So sánh theo luật')}: {money(calculation.officialAmount,2)}</p>{calculation.rates.map(rate => <p key={rate.from}>{rate.percent} % · {rate.from} – {rate.through} · {rate.source === 'Avtale' ? L('Avtale','Agreement','Thỏa thuận') : <a className="text-blue-600 underline" href={rate.source} target="_blank" rel="noreferrer">Finanstilsynet</a>}</p>)}</div>}
    </div>}
    <label className={label}>{L('Forfallsdato for rentekrav','Interest claim due date','Hạn thanh toán yêu cầu lãi')}
      <WorkspaceInput className={input} type="date" required language={language} value={draft.dueDate} onChange={e => update({ dueDate: e.target.value })}/>
    </label>
    <label className={label}>{L('Bilagsreferanse','Document reference','Số chứng từ / tham chiếu')}
      <input className={input} required value={draft.reference} onChange={e => update({ reference: e.target.value })}/>
    </label>
    <label className={label}>{L('Grunnlag for kravet','Basis for claim','Cơ sở khoản yêu cầu')}
      <select className={input} required value={draft.reasonCode} onChange={e => update({reasonCode:e.target.value})}>
        {optionsForClaim(draft.kind).map(([code,label]) => <option key={code} value={code}>{reasonLabel(code, language, label)}</option>)}
      </select>
    </label>
    {draft.reasonCode === 'other' && <label className={label}>{L('Beskriv grunnlaget','Describe the basis','Mô tả cơ sở')}<textarea className={input} required value={draft.customReason} onChange={e=>update({customReason:e.target.value})}/></label>}
    <label className={label}>{L('Tilleggsopplysninger (valgfritt)','Additional information (optional)','Thông tin bổ sung (không bắt buộc)')}<textarea className={input} value={draft.note} onChange={e=>update({note:e.target.value})}/></label>
    <p className="text-[12px] text-slate-600">{basis}</p>
    <p className="text-[12px] text-slate-500">{L('Valgt grunnlag dokumenterer ikke i seg selv retten til gebyr eller rente.','The selected reason does not itself establish entitlement to fees or interest.','Lý do được chọn không tự chứng minh quyền thu lãi hoặc phí.')}</p>
    {draft.kind === 'ownCollectionFee' && <label className={label}>{L('Dato for skriftlig inkassovarsel','Date of written collection notice','Ngày thông báo thu hồi nợ bằng văn bản')}
      <WorkspaceInput className={input} type="date" required language={language} value={draft.collectionNoticeDate} onChange={e => update({ collectionNoticeDate: e.target.value })}/>
    </label>}
    {draft.kind === 'supplierCollectionCost' && <label className="flex items-start gap-2 text-[13px] text-slate-600">
      <input type="checkbox" required checked={draft.statutoryCollectionCostConfirmed} onChange={e => update({ statutoryCollectionCostConfirmed: e.target.checked })}/>
      <span>{L('Jeg bekrefter lovlig inkassosalær uten MVA, ikke en inkassotjeneste med MVA.','I confirm this is a statutory collection fee without VAT, not a VAT-bearing collection service.','Tôi xác nhận đây là phí thu hồi nợ hợp lệ không có MVA, không phải dịch vụ inkasso có MVA.')}</span>
    </label>}
    <label className="flex items-start gap-2 text-[13px] text-slate-600">
      <input type="checkbox" checked={draft.isDisputed} onChange={e => update({ isDisputed: e.target.checked })}/>
      <span>{L('Kravet er bestridt','The claim is disputed','Khoản này đang bị tranh chấp')}</span>
    </label>
    {draft.isDisputed && <p className="text-[12px] text-amber-700">{L('Et bestridt krav krever særskilt vurdering før bokføring.','A disputed claim needs separate review before posting.','Khoản tranh chấp cần được xem xét riêng trước khi ghi sổ.')}</p>}
    <label className={label}>{L('Dokumentasjon','Supporting document','Chứng từ')}
      <span className="mt-1 flex flex-wrap items-center gap-2">
        <span className={secondaryButtonClass + ' cursor-pointer'}>{L('Velg filer','Choose files','Chọn tệp')}</span>
        <span>{draft.files.length ? draft.files.map(file => file.name).join(', ') : L('Ingen filer valgt','No files selected','Chưa chọn tệp')}</span>
      </span>
      <input className="sr-only" type="file" multiple accept=".pdf,.png,.jpg,.jpeg" onChange={e => update({ files: Array.from(e.target.files || []).map(file => ({ name: file.name, file })) })}/>
    </label>
    <button type="button" disabled={busy || !onPreview} className={secondaryButtonClass + ' ' + focusClass} onClick={async event => {
      if (!event.currentTarget.form.reportValidity()) return;
      if (!draft.files.length || draft.isDisputed || !basis) {
        onError(draft.isDisputed ? L('Bestridte krav krever særskilt vurdering.','Disputed claims require separate review.','Khoản tranh chấp cần được xem xét riêng.') : !basis ? L('Beskriv grunnlaget.','Describe the basis.','Hãy mô tả cơ sở.') : L('Legg ved dokumentasjon.','Attach supporting documentation.','Hãy đính kèm chứng từ.'));
        return;
      }
      setBusy(true);
      try {
        const result = await onPreview({ ...draft, basis, files: undefined, id, side });
        setPreview(result);
        if (isCalculated) if (draft.interestMethod !== "manual") setDraft(old => ({ ...old, amount: Number(result.amount).toFixed(2) }));
      } catch (error) { setPreview(null); onError(error.message); } finally { setBusy(false); }
    }}>{L('Forhåndsvis','Preview','Xem trước')}</button>
    {preview && <div className="rounded-xl border border-slate-200 bg-slate-50/80 p-3.5 text-[12px] text-slate-600">
      <div className="flex justify-between gap-3"><span>{L('Kravbeløp','Claim amount','Khoản sẽ yêu cầu')}</span><strong className="font-mono text-slate-900">{money(preview.amount, 2)}</strong></div>
      <p>{preview.basis}</p>
      {isInterest && preview.officialAmount != null && <p>{L('Offentlig sammenligning','Statutory comparison','So sánh theo luật')}: {money(preview.officialAmount,2)}</p>}
      {isInterest && preview.officialAmount == null && <p className="text-amber-700">{L('Offentlig sammenligning er ikke tilgjengelig for hele perioden. Kontroller grunnlaget særskilt.','Statutory comparison is unavailable for the entire period. Review the basis separately.','Không có số so sánh theo luật cho cả kỳ. Cần kiểm tra riêng căn cứ.')}</p>}
      <p className="mt-1">{L('Ingen MVA · Ingen betaling er registrert','No VAT · No payment recorded','Không MVA · Chưa ghi nhận thanh toán')}</p>
      <details className="mt-2"><summary className="cursor-pointer font-medium text-blue-600">{L('Vis bokføring','Show journal entry','Xem bút toán')}</summary>
        <p className="mt-1">{L('Debet','Debit','Nợ')} {preview.debit} · {L('Kredit','Credit','Có')} {preview.credit} · {money(preview.amount, 2)}</p>
        <p>{preview.account} · {preview.accountName}</p>
      </details>
    </div>}
    {preview && <label className="flex items-start gap-2 text-[13px] text-slate-600">
      <input type="checkbox" required checked={draft.claimConfirmed} onChange={e => setDraft(old => ({ ...old, claimConfirmed: e.target.checked }))}/>
      <span>{side === 'sale' ? L('Kravet er sendt til kunden og er klart for bokføring.','The claim has been sent to the customer and is ready to post.','Yêu cầu đã gửi cho khách và đủ điều kiện ghi sổ.') : L('Kravet er mottatt og godkjent for bokføring.','The claim has been received and approved for posting.','Yêu cầu đã nhận và được chấp nhận để ghi sổ.')}</span>
    </label>}
    <div className="flex justify-end gap-2 border-t border-slate-100 pt-3.5">
      <button type="button" className={secondaryButtonClass + ' ' + focusClass} onClick={onClose}>{L('Avbryt','Cancel','Hủy')}</button>
      <button type="submit" disabled={!preview || busy || !draft.files.length || !onIssue} className={primaryButtonClass + ' ' + focusClass}>{L('Bekreft krav','Confirm claim','Xác nhận yêu cầu')}</button>
    </div>
  </form>;
}
