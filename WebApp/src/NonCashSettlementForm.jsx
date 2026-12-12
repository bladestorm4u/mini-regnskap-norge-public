import React, { useEffect, useState } from 'react';
import WorkspaceInput from './WorkspaceInput.jsx';

export default function NonCashSettlementForm({ transaction, side, language, today, inputClass, secondaryButtonClass, primaryButtonClass, focusClass, money, onCandidates, onPreview, onCreate, onPreviewForgiveness, onCreateForgiveness, onClose, onComplete = onClose, onError, onSuccess }) {
  const L = (no, en, vi) => language === 'vi' ? vi : language === 'en' ? en : no;
  const [draft, setDraft] = useState({ operationID: crypto.randomUUID(), kind: side === 'purchase' ? 'ownerPaid' : 'offset', counterpart: '', amount: '', date: today, reason: '', ownerName: '', ownerRepaymentShortTerm: false, offsetAgreementConfirmed: false, relationship: '', taxRiskConfirmed: false, declaredBy: '', reviewedBy: '', files: [], confirmed: false });
  const [candidates, setCandidates] = useState([]);
  const [preview, setPreview] = useState(null);
  const [busy, setBusy] = useState(false);
  const update = patch => { setDraft(old => ({ ...old, ...patch, confirmed: false })); setPreview(null); };
  const id = transaction.purchaseID || transaction.documentID;
  useEffect(() => { let active = true; onCandidates({id}).then(data => { if (active) setCandidates(data); }).catch(error => { if (active) onError(error.message); }); return () => { active = false; }; }, [id]);
  const payload = () => ({ ...draft, purchaseID: side === 'purchase' ? id : draft.counterpart, invoiceID: draft.kind === 'forgiveness' ? id : draft.kind === 'offset' ? (side === 'sale' ? id : draft.counterpart) : '' });
  const label = 'block text-[13px] font-medium text-slate-600';
  const input = inputClass + ' mt-1';
  return <form className="space-y-3.5" onSubmit={async e => { e.preventDefault(); if (!preview || !draft.confirmed) return; setBusy(true); try { await (draft.kind === 'forgiveness' ? onCreateForgiveness : onCreate)(payload()); onComplete(); onSuccess(L('Oppgjøret er bokført.','Settlement recorded.','Đã ghi nhận đối ứng.')); } catch (error) { onError(error.message); } finally { setBusy(false); } }}>
    <p className="rounded-xl border border-slate-200 bg-slate-50/80 p-3.5 text-[12px] text-slate-600">{L('Ingen betaling fra bedriftens bank blir registrert. Oppgjøret må dokumenteres.','No business-bank payment is recorded. Supporting evidence is required.','Không tạo giao dịch ngân hàng của doanh nghiệp. Cần đính kèm chứng từ.')}</p>
    <label className={label}>{L('Hvordan gjøres kravet opp?','How is the claim settled?','Cách tất toán')}
      <select className={input} value={draft.kind} onChange={e => update({ kind: e.target.value, counterpart: '' })}>
        {side === 'purchase' && <option value="ownerPaid">{L('Betalt av eier privat','Paid privately by owner','Chủ doanh nghiệp trả bằng tiền riêng')}</option>}
        <option value="offset">{L('Motregning','Offset','Bù trừ công nợ')}</option>
        {side === 'sale' && onPreviewForgiveness && onCreateForgiveness && <option value="forgiveness">{L('Kommersiell ettergivelse','Commercial waiver','Miễn nợ thương mại')}</option>}
      </select>
    </label>
    {draft.kind === 'offset' ? <>
      <label className={label}>{L('Motstående åpent bilag','Matching open item','Khoản đối ứng')}
        <select required className={input} value={draft.counterpart} onChange={e => update({counterpart:e.target.value})}>
          <option value="">{L('Velg bilag','Select item','Chọn chứng từ')}</option>
          {candidates.map(c => <option key={c.id} value={c.id}>{c.name} · {c.number} · {money(c.remaining, 2)}</option>)}
        </select>
      </label>
      {!candidates.length && <p className="text-[12px] text-amber-700">{L('Ingen åpen motpost med samme organisasjonsnummer ble funnet.','No open item with the same organisation number was found.','Không tìm thấy khoản đối ứng có cùng mã doanh nghiệp.')}</p>}
      <label className="flex items-start gap-2 text-[12px] text-slate-600"><input type="checkbox" required checked={draft.offsetAgreementConfirmed} onChange={e => update({offsetAgreementConfirmed:e.target.checked})}/>{L('Jeg bekrefter dokumentert grunnlag for motregningen.','I confirm the documented basis for offset.','Tôi xác nhận có căn cứ và chứng từ bù trừ.')}</label>
    </> : draft.kind === 'forgiveness' ? <>
      <p className="rounded-xl border border-amber-200 bg-amber-50 p-3 text-[12px] text-amber-900">{L('Dokumentert kommersiell ettergivelse bokføres uten MVA-korreksjon. Skattebehandling må vurderes separat. Akkord som følge av manglende betalingsevne krever egen vurdering.','Documented commercial waivers are posted without VAT adjustment. Tax treatment needs separate review. Compositions due to inability to pay require a separate assessment.','Miễn nợ thương mại có chứng từ được ghi nhận không điều chỉnh MVA. Thuế phải được đánh giá riêng; thỏa thuận do mất khả năng thanh toán cần đánh giá riêng.')}</p>
      <label className={label}>{L('Er partene nærstående?','Are the parties related?','Các bên có liên quan không?')}<select required className={input} value={draft.relationship} onChange={e=>update({relationship:e.target.value,taxRiskConfirmed:false})}><option value="">{L('Velg','Select','Chọn')}</option><option value="unrelated">{L('Nei','No','Không')}</option><option value="related">{L('Ja','Yes','Có')}</option><option value="unknown">{L('Uavklart','Unknown','Chưa rõ')}</option></select></label>
      {draft.relationship && draft.relationship !== 'unrelated' && <><p role="alert" className="rounded-xl border border-amber-200 bg-amber-50 p-3 text-[12px] text-amber-900">{L('Nærstående eller uavklart forhold kan påvirke skattefradrag og kan reise spørsmål om utbytte. Ingen MVA-korreksjon gjøres her. Vurder forholdet før bokføring.','A related or unknown relationship can affect tax deductions and may raise dividend issues. No VAT adjustment is made here. Review the facts before posting.','Quan hệ liên quan hoặc chưa rõ có thể ảnh hưởng khấu trừ thuế và phát sinh vấn đề cổ tức. Không điều chỉnh MVA tại đây; cần đánh giá trước khi ghi sổ.')}</p><label className="flex items-start gap-2 text-[12px] text-slate-600"><input type="checkbox" required checked={draft.taxRiskConfirmed} onChange={e=>update({taxRiskConfirmed:e.target.checked})}/>{L('Jeg har vurdert risikoen og grunnlaget for bokføringen.','I have reviewed the risks and the basis for posting.','Tôi đã xem xét rủi ro và căn cứ ghi sổ.')}</label></>}
      <label className={label}>{L('Oppgitt av','Declared by','Người khai')}<input required className={input} value={draft.declaredBy} onChange={e=>update({declaredBy:e.target.value})}/></label>
      <label className={label}>{L('Kontrollert av','Reviewed by','Người kiểm tra')}<input required className={input} value={draft.reviewedBy} onChange={e=>update({reviewedBy:e.target.value})}/></label>
      <p className="text-[12px] text-slate-500">{L('Navnene er attestasjoner, ikke elektronisk identitetskontroll.','Names are attestations, not authenticated identities.','Tên là lời xác nhận, không phải xác thực danh tính.')}</p>
    </> : <>
      <label className={label}>{L('Hvem betalte?','Who paid?','Người đã trả tiền')}<input required className={input} value={draft.ownerName} onChange={e => update({ownerName:e.target.value})}/></label>
      <label className="flex items-start gap-2 text-[12px] text-slate-600"><input type="checkbox" checked={draft.ownerRepaymentShortTerm} onChange={e => update({ownerRepaymentShortTerm:e.target.checked})}/>{L('For AS: Beløpet er kortsiktig gjeld til eier.','For an AS: This is a short-term liability to the owner.','Với AS: Đây là nợ ngắn hạn đối với chủ sở hữu.')}</label>
    </>}
    <div className="grid grid-cols-2 gap-3">
      <label className={label}>{L('Beløp (kr)','Amount (kr)','Số tiền (kr)')}<input required min="0.01" step="0.01" type="number" className={input + ' font-mono'} value={draft.amount} onChange={e => update({amount:e.target.value})}/></label>
      <label className={label}>{L('Dato','Date','Ngày')}<WorkspaceInput required type="date" language={language} className={input} value={draft.date} onChange={e => update({date:e.target.value})}/></label>
    </div>
    <label className={label}>{L('Begrunnelse','Reason','Lý do')}<input required className={input} value={draft.reason} onChange={e => update({reason:e.target.value})}/></label>
    <label className={label}>{L('Dokumentasjon','Supporting documents','Chứng từ')}<span className="mt-1 flex flex-wrap items-center gap-2"><span className={secondaryButtonClass + ' cursor-pointer'}>{L('Velg filer','Choose files','Chọn tệp')}</span><span>{draft.files.map(f => f.name).join(', ') || L('Ingen filer valgt','No files selected','Chưa chọn tệp')}</span></span><input type="file" multiple accept=".pdf,.png,.jpg,.jpeg" className="sr-only" onChange={e => update({files:Array.from(e.target.files || []).map(file => ({name:file.name,file}))})}/></label>
    <button type="button" disabled={busy} className={secondaryButtonClass + ' ' + focusClass} onClick={async e => { if (!e.currentTarget.form.reportValidity()) return; if (!draft.files.length) { onError(L('Legg ved dokumentasjon.','Attach evidence.','Hãy đính kèm chứng từ.')); return; } setBusy(true); try { setPreview(await (draft.kind === 'forgiveness' ? onPreviewForgiveness : onPreview)({...payload(), files:undefined})); } catch (error) { onError(error.message); } finally { setBusy(false); } }}>{L('Forhåndsvis','Preview','Xem trước')}</button>
    {preview && <><div className="rounded-xl border border-slate-200 bg-slate-50/80 p-3.5 text-[12px] text-slate-600"><strong>{money(preview.amount,2)}</strong><p>{L('Ingen MVA · Ingen bankbetaling','No VAT · No bank payment','Không MVA · Không thanh toán qua ngân hàng')}</p><details className="mt-2"><summary className="cursor-pointer font-medium text-blue-600">{L('Vis bokføring','Show journal entry','Xem bút toán')}</summary><p>{L('Debet','Debit','Nợ')} {preview.debit} · {L('Kredit','Credit','Có')} {preview.credit} · {money(preview.amount,2)}</p><p>{preview.accountName}</p></details></div><label className="flex items-start gap-2 text-[12px] text-slate-600"><input type="checkbox" required checked={draft.confirmed} onChange={e => setDraft(old => ({...old,confirmed:e.target.checked}))}/>{L('Jeg bekrefter oppgjøret.','I confirm the settlement.','Tôi xác nhận đối ứng.')}</label></>}
    <div className="flex justify-end gap-2 border-t border-slate-100 pt-3.5"><button type="button" className={secondaryButtonClass + ' ' + focusClass} onClick={onClose}>{L('Avbryt','Cancel','Hủy')}</button><button type="submit" disabled={!preview || busy || !draft.confirmed} className={primaryButtonClass + ' ' + focusClass}>{L('Bekreft oppgjør','Confirm settlement','Xác nhận đối ứng')}</button></div>
  </form>;
}
