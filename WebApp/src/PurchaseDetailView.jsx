import React, { useState } from 'react';
import { ArrowLeft, Clock, CheckCircle2, Wallet, FileText, Building2, Eye, Download, Pencil, Trash2, ExternalLink, Paperclip, Link2 } from 'lucide-react';
import PDFPreview from './PDFPreview.jsx';

export default function PurchaseDetailView({
  purchase,
  supplier,
  supplierBalance = null,
  language = 'no',
  t,
  dateLabel,
  money,
  cardClass,
  primaryButtonClass,
  secondaryButtonClass,
  focusClass,
  onBack,
  onOpenSupplier,
  onOpenBookkeeping,
  onRecordPayment,
  onSupplementaryClaim,
  onNonCash,
  onLinkExisting,
  onUnlinkAllocation,
  onEditPurchase,
  onReversePurchase,
  onOpenExternal,
}) {
  const [confirmCancel,setConfirmCancel]=useState(false);
  const [cancelReason,setCancelReason]=useState('');
  const [cancelBusy,setCancelBusy]=useState(false);
  const [cancelError,setCancelError]=useState('');
  if (!purchase) return null;

  const supplierName = purchase.partnerName || (purchase.name?.startsWith("Kjøp fra ") ? purchase.name.replace(/^Kjøp fra\s+/i, "") : purchase.name) || supplier?.name || "–";
  const invoiceNum = purchase.reference || purchase.invoiceNumber || (purchase.number ? `#${purchase.number}` : "–");
  const isUnpaid = purchase.status === "pending";
  const isPaid = purchase.status === "approved";
  const isReversed = purchase.status === "reversed";
  const grossAmount = Number(purchase.amount || purchase.totalAmount || 0);

  const lines = purchase.lines?.length
    ? purchase.lines
    : [
        {
          id: 'l1',
          description: purchase.description || t("Varekjøp"),
          account: purchase.account || "4000",
          vatRate: purchase.vatRate ?? 25,
          amount: grossAmount,
        },
      ];

  const files = purchase.files || [];
  const previewFile = files[0];

  return (
    <div className="space-y-6 pb-16">
      {/* Top Header */}
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex items-center gap-3">
          <button
            onClick={onBack}
            className={`${secondaryButtonClass} ${focusClass} !p-2`}
            title={t("Quay lại tổng quan")}
          >
            <ArrowLeft size={16} />
          </button>
          <div>
            <h1 className="text-xl font-bold tracking-tight text-slate-900">
              {t("Kjøp")} {invoiceNum !== "–" ? invoiceNum : ""}
            </h1>
            <p className="mt-0.5 text-[13px] text-slate-500">
              {t("Fakturanr:")} {invoiceNum} · {supplierName} · {dateLabel(purchase.date)}
            </p>
          </div>
        </div>

        <div className="flex items-center gap-2">
          {onLinkExisting && isUnpaid && !isReversed && Number(purchase.principalRemainingAmount ?? purchase.remainingAmount ?? 0) > 0 && (
            <button
              type="button"
              onClick={() => onLinkExisting(purchase)}
              className={`${secondaryButtonClass} ${focusClass}`}
            >
              <Link2 size={15} />
              <span>{language === 'vi' ? 'Gắn bilag đã có' : language === 'en' ? 'Link existing posting' : 'Koble til eksisterende bilag'}</span>
            </button>
          )}
          {onNonCash && purchase.canCreateSupplementaryClaim && !isReversed && Number(purchase.principalRemainingAmount) > 0 && <button type="button" onClick={() => onNonCash(purchase)} className={secondaryButtonClass + " " + focusClass}>{language === 'vi' ? 'Các cách tất toán khác' : language === 'en' ? 'Other ways to settle' : 'Andre måter å gjøre opp på'}</button>}
          {onSupplementaryClaim && purchase.canCreateSupplementaryClaim && !isReversed && (
            <button type="button" onClick={() => onSupplementaryClaim(purchase)} className={secondaryButtonClass + " " + focusClass}>
              {language === "vi" ? "Ghi nhận lãi / phí" : language === "en" ? "Record interest / fee" : "Registrer renter / gebyr"}
            </button>
          )}
          {isUnpaid && (
            <button
              onClick={() => onRecordPayment?.(purchase)}
              className={`${primaryButtonClass} ${focusClass}`}
            >
              <Wallet size={15} />
              {t("Registrer ny betaling")}
            </button>
          )}
        </div>
      </div>

      <div className="grid min-w-0 items-start gap-6 lg:grid-cols-[minmax(0,11fr)_minmax(0,10fr)]">
        {/* Main Left Column */}
        <div className="space-y-6 min-w-0">
          {/* Status Banner */}
          <section
            className={`rounded-xl border p-4 transition-colors ${
              isUnpaid
                ? "border-amber-200 bg-amber-50/90 text-amber-900"
                : isPaid
                  ? "border-emerald-200 bg-emerald-50/90 text-emerald-900"
                  : "border-slate-200 bg-slate-50 text-slate-700"
            }`}
          >
            <div className="flex items-center gap-2.5 font-medium text-[14px]">
              {isUnpaid ? (
                <>
                  <Clock size={17} className="text-amber-600" />
                  <span>{t("Handel er ikke registrert som oppgjort")}</span>
                </>
              ) : isPaid ? (
                <>
                  <CheckCircle2 size={17} className="text-emerald-600" />
                  <span>{t("Handel er oppgjort")}</span>
                </>
              ) : (
                <span>{purchase.status}</span>
              )}
            </div>
          </section>

          {/* Purchase Details Card */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-100 pb-4">
              <div>
                <h2 className="text-[16px] font-semibold text-slate-900">
                  {t("Kjøp")} {invoiceNum}
                </h2>
                <p className="mt-1 text-[13px] text-slate-500">
                  {t("Dato:")} {dateLabel(purchase.date)}
                </p>
              </div>
              <div className="text-right">
                <p className="text-[12px] text-slate-400">{t("Tổng thanh toán")}</p>
                <p className="text-xl font-bold text-slate-900 tabular-nums">
                  {money(grossAmount, 2)}
                </p>
              </div>
            </div>

            {/* Cost Lines Table */}
            <div className="mt-4 overflow-x-auto">
              <table className="w-full text-left border-collapse text-[13px]">
                <thead>
                  <tr className="border-b border-slate-200 text-slate-400 font-normal">
                    <th className="py-2 pr-3">{t("Beskrivelse")}</th>
                    <th className="py-2 px-3 text-right">{t("Nettobeløp")}</th>
                    <th className="py-2 px-3 text-right">{t("Mva")}</th>
                    <th className="py-2 px-3 text-right">{t("Bruttobeløp")}</th>
                    <th className="py-2 pl-3">{t("Konto")}</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {lines.map((line, idx) => {
                    const lGross = Number(line.amount || 0);
                    const vatR = Number(line.vatRate ?? line.vat ?? 25);
                    const lNet = lGross / (1 + vatR / 100);
                    const lVat = lGross - lNet;
                    return (
                      <tr key={line.id || idx}>
                        <td className="py-3 pr-3 font-medium text-slate-800">
                          {line.description || t("Varekjøp")}
                        </td>
                        <td className="py-3 px-3 text-right tabular-nums text-slate-600">
                          {money(lNet, 2)}
                        </td>
                        <td className="py-3 px-3 text-right tabular-nums">
                          {/* FIX3-G: same presentation as the dashboard
                              detail table — the line's VAT rate on its own
                              line above the VAT amount. */}
                          <span className="block text-[11px] leading-4 text-slate-400">{`${vatR}%`}</span>
                          <span className="block text-slate-500">{money(lVat, 2)}</span>
                        </td>
                        <td className="py-3 px-3 text-right tabular-nums font-semibold text-slate-900">
                          {money(lGross, 2)}
                        </td>
                        <td className="py-3 pl-3 font-mono text-[12px] text-blue-600">
                          {line.account || "4000"}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </section>

          {/* Tilknyttede kildeposteringer (LINK_EXISTING) */}
          {Array.isArray(purchase.openItemAllocations) && purchase.openItemAllocations.length > 0 && (
            <section className={`${cardClass} p-5 sm:p-6 space-y-3`}>
              <h2 className="text-[15px] font-semibold text-slate-900">
                {language === 'vi' ? 'Bút toán đã phân bổ (LINK_EXISTING)' : language === 'en' ? 'Allocated postings (LINK_EXISTING)' : 'Tilknyttede kildeposteringer (LINK_EXISTING)'}
              </h2>
              <div className="divide-y divide-slate-100">
                {purchase.openItemAllocations.map(alloc => (
                  <div key={alloc.id} className="py-2.5 flex items-center justify-between text-[13px]">
                    <div>
                      <p className="font-medium text-slate-800">
                        {alloc.date} · {alloc.unlinked ? (
                          <span className="line-through text-slate-400 font-mono">{money(alloc.amount, 2)}</span>
                        ) : (
                          <span className="font-mono font-semibold text-emerald-700">{money(alloc.amount, 2)}</span>
                        )}
                        {alloc.unlinked && (
                          <span className="ml-2 rounded bg-slate-100 px-1.5 py-0.5 text-[12px] text-slate-500">
                            {language === 'vi' ? 'Đã hủy liên kết' : language === 'en' ? 'Unlinked' : 'Fjernet'}
                          </span>
                        )}
                      </p>
                      <p className="text-[12px] text-slate-500 font-mono">
                        Ref: {alloc.sourceReference || alloc.source?.journalID?.slice(0, 8) || 'Kildepost'}
                      </p>
                    </div>
                    {!alloc.unlinked && onUnlinkAllocation && (
                      <button
                        type="button"
                        onClick={() => onUnlinkAllocation(alloc)}
                        className="text-xs font-medium text-rose-600 hover:text-rose-800 transition"
                      >
                        {language === 'vi' ? 'Hủy liên kết' : language === 'en' ? 'Unlink' : 'Angre kobling'}
                      </button>
                    )}
                  </div>
                ))}
              </div>
            </section>
          )}

          {/* Notes Card */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <h2 className="text-[15px] font-semibold text-slate-900 mb-2">{t("Ghi chú")}</h2>
            <p className="text-[13px] text-slate-400 italic">
              {purchase.note || purchase.memo || t("Ingen notater…")}
            </p>
          </section>
        </div>

        {/* Right Column: Balances, Supplier & Docs */}
        <div className="space-y-6 min-w-0">
          {/* Leverandør-saldo */}
          {supplierBalance != null && <section className={`${cardClass} p-5 sm:p-6`}>
            <h2 className="text-[15px] font-semibold text-slate-900 mb-3">{t("Leverandør-saldo")}</h2>
            <div className="rounded-xl border border-slate-100 bg-slate-50/70 p-4">
              <p className="text-[13px] text-slate-600 leading-relaxed">
                {t("Du skylder")}{" "}
                <button
                  type="button"
                  onClick={() => onOpenSupplier?.(supplier || { name: supplierName })}
                  className="font-semibold text-blue-600 hover:underline inline"
                >
                  {supplierName}
                </button>{" "}
                {t("totalt")}{" "}
                <strong className="text-slate-900 tabular-nums">
                  {money(supplierBalance, 2)}
                </strong>
              </p>
            </div>
          </section>}

          {/* Fakturasaldo */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <h2 className="text-[15px] font-semibold text-slate-900 mb-3">{t("Fakturasaldo")}</h2>
            <dl className="divide-y divide-slate-100 text-[13px]">
              <div className="py-2 flex justify-between gap-2">
                <dt className="text-slate-500">{dateLabel(purchase.date)} {t("Faktura fra leverandør")}</dt>
                <dd className="font-medium text-slate-900 tabular-nums">{money(grossAmount, 2)}</dd>
              </div>
              <div className="py-2.5 flex justify-between gap-2 font-semibold text-slate-900 border-t border-slate-200">
                <dt>{t("Sum")}</dt>
                <dd className="tabular-nums">{money(grossAmount, 2)}</dd>
              </div>
            </dl>

            {isUnpaid && (
              <div className="mt-4 pt-3 border-t border-slate-100">
                <button
                  type="button"
                  onClick={() => onRecordPayment?.(purchase)}
                  className={`w-full ${primaryButtonClass} ${focusClass}`}
                >
                  <Wallet size={15} />
                  {t("Registrer ny betaling")}
                </button>
              </div>
            )}
          </section>

          {/* Leverandør Info Card */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <h2 className="text-[15px] font-semibold text-slate-900 mb-3">{t("Nhà cung cấp")}</h2>
            <button
              type="button"
              onClick={() => onOpenSupplier?.(supplier || { name: supplierName })}
              className="text-left font-semibold text-blue-600 hover:underline text-[15px] block mb-2"
            >
              {supplierName}
            </button>
            {supplier?.address && (
              <p className="text-[13px] text-slate-500">
                {supplier.address}
                {supplier.postalCode ? `, ${supplier.postalCode}` : ""}
                {supplier.city ? ` ${supplier.city}` : ""}
              </p>
            )}
          </section>

          {/* Documentation / Attachments */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <h2 className="text-[15px] font-semibold text-slate-900 mb-3">{t("Chứng từ đính kèm (Bilag)")}</h2>
            {files.length === 0 ? (
              <p className="text-[13px] text-slate-400 italic">{t("Ingen dokumentasjon lastet opp.")}</p>
            ) : (
              <div className="space-y-3">
                {files.map((file, idx) => (
                  <div key={file.id || idx} className="rounded-lg border border-slate-200 p-2.5 bg-slate-50/50">
                    <p className="text-[13px] font-medium text-slate-700 truncate" title={file.name}>
                      {file.name}
                    </p>
                    {file.url && (
                      <div className="mt-2">
                        {file.type === "application/pdf" ? (
                          <PDFPreview
                            url={file.url}
                            title={file.name}
                            language={language}
                            className="h-[680px] w-full rounded"
                            onOpenExternal={onOpenExternal ? () => onOpenExternal(file) : undefined}
                          />
                        ) : (
                          <img src={file.url} alt={file.name} className="max-h-48 w-full object-contain rounded" />
                        )}
                      </div>
                    )}
                  </div>
                ))}
              </div>
            )}
          </section>
        </div>
      </div>

      {/* Bottom Action Bar */}
      <div className="fixed bottom-0 left-0 right-0 z-30 border-t border-slate-200 bg-surface/95 px-6 py-3.5 backdrop-blur-md shadow-md">
        <div className="mx-auto flex max-w-7xl flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={onBack}
              className={`${secondaryButtonClass} ${focusClass}`}
            >
              <ArrowLeft size={14} />
              {t("Vis kjøpsoversikt")}
            </button>
            <button
              type="button"
              onClick={() => onEditPurchase?.(purchase)}
              className={`${secondaryButtonClass} ${focusClass}`}
            >
              <Pencil size={14} />
              {t("Korriger kjøp")}
            </button>
            {!isReversed && (
              <button
                type="button"
                onClick={() => {setCancelError('');setConfirmCancel(true);}}
                className={`${secondaryButtonClass} text-rose-600 hover:bg-rose-50 hover:border-rose-200 ${focusClass}`}
              >
                <Trash2 size={14} />
                {t("Angre kjøpsregistrering")}
              </button>
            )}
          </div>

          {confirmCancel && <div role="alertdialog" aria-label={t("Angre kjøpsregistrering")} className="mt-4 rounded-xl border border-rose-200 bg-rose-50 p-4 text-sm text-rose-900">
            <p className="font-semibold">{t("Angre kjøpsregistrering")}?</p>
            <p className="mt-1 leading-6">{t("Originalbilaget beholdes. Et motbilag opprettes når du bekrefter.")}</p>
            <label className="mt-3 block font-medium">{t("Begrunnelse")}<input className="mt-1 block w-full rounded-lg border border-rose-200 bg-surface px-3 py-2 text-slate-800" value={cancelReason} onChange={event=>setCancelReason(event.target.value)} /></label>
            {cancelError && <p role="alert" className="mt-2">{cancelError}</p>}
            <div className="mt-3 flex justify-end gap-2"><button type="button" className={secondaryButtonClass} disabled={cancelBusy} onClick={()=>setConfirmCancel(false)}>{t("Hủy")}</button><button type="button" className="rounded-lg bg-rose-600 px-3 py-2 font-medium text-white disabled:opacity-40" disabled={cancelBusy||!cancelReason.trim()} onClick={async()=>{setCancelBusy(true);setCancelError('');try{await onReversePurchase?.(purchase,cancelReason.trim());setConfirmCancel(false);}catch(error){setCancelError(error.message);}finally{setCancelBusy(false);}}}>{t("Xác nhận")}</button></div>
          </div>}

          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => onOpenBookkeeping?.(purchase)}
              className={`${secondaryButtonClass} border-blue-200 bg-blue-50 text-blue-700 hover:bg-blue-100 ${focusClass}`}
            >
              <FileText size={14} />
              {t("Vis bokføring")}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
