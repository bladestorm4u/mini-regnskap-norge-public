import React from 'react';
import { ArrowLeft, ExternalLink, FileText, Building2, User, Paperclip, CheckCircle2, Clock, Wallet, Link2 } from 'lucide-react';
import PDFPreview from './PDFPreview.jsx';
import CollectionEvidencePanel from './CollectionEvidencePanel.jsx';

export default function TransactionDetailView({
  transaction,
  allTransactions = [],
  // FIX-G (K2-F12): the company's real bank accounts for the K2 recovery form.
  bankAccounts = [],
  suppliers = [],
  customers = [],
  accounts = [],
  language = 'no',
  t,
  dateLabel,
  money,
  cardClass,
  secondaryButtonClass,
  primaryButtonClass,
  focusClass,
  onBack,
  onOpenPurchase,
  onOpenSupplier,
  onOpenExternal,
  onRecordPayment,
  onSupplementaryClaim,
  onNonCash,
  onLinkExisting,
  onUnlinkAllocation,
  onRecordCollectionEvent,
  onRecordSecurityEvent,
  onVerifyLegacyVATOrigin,
}) {
  if (!transaction) return null;

  const postings = transaction.postings || [];
  const files = transaction.files || [];
  const previewFile = files[0];
  const isSaleInvoice =
    ["invoice", "creditNote", "externalSale"].includes(transaction.source) ||
    transaction.type === "income";
  const isUnpaid =
    transaction.status === "pending" ||
    transaction.status === "unpaid" ||
    transaction.status === "overdue" ||
    Number(transaction.remainingAmount || 0) > 0.005;
  const grossAmount = Math.abs(Number(transaction.totalAmount ?? transaction.amount ?? 0));
  const remainingAmount =
    transaction.remainingAmount != null
      ? Math.max(0, Number(transaction.remainingAmount))
      : isUnpaid
      ? grossAmount
      : 0;

  // Calculate account summary (inn / ut / sum)
  const accountSummary = postings.map((p) => {
    const amt = Number(p.amount || 0);
    const inn = amt > 0 ? amt : 0;
    const ut = amt < 0 ? Math.abs(amt) : 0;
    const accObj = accounts.find((a) => a.code === p.account);
    const accName = p.accountName || accObj?.name || p.name || "";
    return {
      account: p.account,
      name: accName,
      inn,
      ut,
      sum: amt,
    };
  });

  // Find related purchase or document if available
  const relatedPurchase = allTransactions.find(
    (tx) => tx.id === transaction.sourceID || tx.journalID === transaction.id || tx.id === transaction.id
  );

  const supplierName =
    transaction.partnerName ||
    relatedPurchase?.partnerName ||
    (relatedPurchase?.name?.startsWith("Kjøp fra ")
      ? relatedPurchase.name.replace(/^Kjøp fra\s+/i, "")
      : relatedPurchase?.name) ||
    "";

  const supplierObj = suppliers.find(
    (s) => s.name?.toLowerCase() === supplierName?.toLowerCase()
  );

  const purchaseRef = relatedPurchase?.reference || relatedPurchase?.invoiceNumber || transaction.reference || "";

  return (
    <div className="space-y-6 pb-16">
      {/* Top Header */}
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex items-center gap-3">
          <button
            onClick={onBack}
            className={`${secondaryButtonClass} ${focusClass} !p-2`}
            title={t("Quay lại")}
          >
            <ArrowLeft size={16} />
          </button>
          <div>
            <h1 className="text-xl font-bold tracking-tight text-slate-900">
              {isSaleInvoice
                ? `${transaction.source === "creditNote" ? "Kreditnota" : "Faktura"} ${transaction.invoiceNumber || transaction.reference || (transaction.number ? `#${transaction.number}` : "")}`
                : `${t("Transaksjon:")} ${transaction.type === "expense" ? t("Kjøp") : transaction.type === "income" ? t("Salg") : t("Bokføring")}`}
            </h1>
            <p className="mt-0.5 text-[13px] text-slate-500">
              {dateLabel(transaction.date)}
              {transaction.dueDate ? ` · Forfall: ${dateLabel(transaction.dueDate)}` : ""}
              {transaction.partnerName || transaction.name ? ` · ${transaction.partnerName || transaction.name}` : ""}
            </p>
          </div>
        </div>
        {onLinkExisting && isUnpaid && Number(transaction.principalRemainingAmount ?? transaction.remainingAmount ?? 0) > 0 && (
          <button
            type="button"
            onClick={() => onLinkExisting(transaction)}
            className={`${secondaryButtonClass} ${focusClass}`}
          >
            <Link2 size={15} />
            <span>{language === 'vi' ? 'Gắn bilag đã có' : language === 'en' ? 'Link existing posting' : 'Koble til eksisterende bilag'}</span>
          </button>
        )}
        {onNonCash && transaction.canCreateSupplementaryClaim && Number(transaction.principalRemainingAmount) > 0 && <button type="button" onClick={() => onNonCash(transaction)} className={secondaryButtonClass + " " + focusClass}>{language === 'vi' ? 'Các cách tất toán khác' : language === 'en' ? 'Other ways to settle' : 'Andre måter å gjøre opp på'}</button>}
        {onSupplementaryClaim && transaction.canCreateSupplementaryClaim && (
          <button type="button" onClick={() => onSupplementaryClaim(transaction)} className={secondaryButtonClass + " " + focusClass}>
            {language === "vi" ? "Ghi nhận lãi / phí" : language === "en" ? "Record interest / fee" : "Registrer renter / gebyr"}
          </button>
        )}
        {isUnpaid && onRecordPayment && (
          <button
            type="button"
            onClick={() => onRecordPayment(transaction)}
            className={`${primaryButtonClass} ${focusClass}`}
          >
            <Wallet size={15} />
            <span>{t("Registrer ny betaling")}</span>
          </button>
        )}
      </div>

      <div className="grid min-w-0 items-start gap-6 lg:grid-cols-[minmax(0,11fr)_minmax(0,10fr)]">
        {/* Main Left Column */}
        <div className="space-y-6 min-w-0">
          {isSaleInvoice && (
            <section className={`${cardClass} p-5 sm:p-6 space-y-4`}>
              <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-100 pb-4">
                <div>
                  <span
                    className={`inline-flex items-center gap-1.5 rounded-md px-2.5 py-1 text-xs font-semibold ${
                      isUnpaid
                        ? "bg-amber-50 text-amber-800 border border-amber-300"
                        : "bg-emerald-50 text-emerald-700 border border-emerald-300"
                    }`}
                  >
                    {isUnpaid ? <Clock size={13} /> : <CheckCircle2 size={13} />}
                    {isUnpaid ? (language === 'vi' ? 'Hóa đơn mở / chưa thanh toán' : language === 'en' ? 'Open / unpaid invoice' : 'Åpen / Ubetalt faktura') : (language === 'vi' ? 'Đã thanh toán và tất toán' : language === 'en' ? 'Paid and settled' : 'Betalt og oppgjort')}
                  </span>
                  <h2 className="mt-2 text-base font-bold text-slate-900">
                    {transaction.partnerName || transaction.name || "Kunde"}
                  </h2>
                  {transaction.memo && (
                    <p className="mt-0.5 text-xs text-slate-500">{transaction.memo}</p>
                  )}
                </div>
                <div className="text-right">
                  <p className="text-xs text-slate-500">Fakturabeløp (inkl. mva)</p>
                  <p className="text-xl font-bold font-mono text-slate-900 tabular-nums">
                    {money(grossAmount, 2)}
                  </p>
                  {isUnpaid && (
                    <p className="mt-0.5 text-xs font-semibold text-amber-600 font-mono">
                      Gjenstår å betale: {money(remainingAmount, 2)}
                    </p>
                  )}
                </div>
              </div>
              {Array.isArray(transaction.lines) && transaction.lines.length > 0 && (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-[13px]">
                    <thead>
                      <tr className="border-b border-slate-200 text-slate-400 font-normal">
                        <th className="py-2 pr-3">Beskrivelse</th>
                        <th className="py-2 px-3">Konto</th>
                        <th className="py-2 px-3 text-right">MVA</th>
                        <th className="py-2 pl-3 text-right">Beløp</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {transaction.lines.map((line, i) => (
                        <tr key={line.id || i}>
                          <td className="py-2.5 pr-3 font-medium text-slate-800">
                            {line.description || "Fakturalinje"}
                          </td>
                          <td className="py-2.5 px-3 font-mono text-blue-600">
                            {line.account || transaction.account || "3000"}
                          </td>
                          <td className="py-2.5 px-3 text-right text-slate-500">
                            {line.vatRate ?? 0}%
                          </td>
                          <td className="py-2.5 pl-3 text-right font-semibold tabular-nums text-slate-900">
                            {money(
                              Number(line.amount ?? (Number(line.quantity || 1) * Number(line.unitPrice || 0))),
                              2
                            )}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </section>
          )}

          {/* Tilknyttede kildeposteringer (LINK_EXISTING) */}
          {Array.isArray(transaction.openItemAllocations) && transaction.openItemAllocations.length > 0 && (
            <section className={`${cardClass} p-5 sm:p-6 space-y-3`}>
              <h2 className="text-[15px] font-semibold text-slate-900">
                {language === 'vi' ? 'Bút toán đã phân bổ (LINK_EXISTING)' : language === 'en' ? 'Allocated postings (LINK_EXISTING)' : 'Tilknyttede kildeposteringer (LINK_EXISTING)'}
              </h2>
              <div className="divide-y divide-slate-100">
                {transaction.openItemAllocations.map(alloc => (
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

          {/* Oppsummering - beløp inn og ut fra kontoer */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <h2 className="text-[16px] font-semibold text-slate-900 mb-3">
              {t("Oppsummering - beløp inn og ut fra kontoer")}
            </h2>

            <div className="overflow-x-auto">
              <table className="w-full text-left border-collapse text-[13px]">
                <thead>
                  <tr className="border-b border-slate-200 text-slate-400 font-normal">
                    <th className="py-2.5 pr-4">{t("Konto")}</th>
                    <th className="py-2.5 px-4 text-right">{t("Inn på konto")}</th>
                    <th className="py-2.5 px-4 text-right">{t("Ut fra konto")}</th>
                    <th className="py-2.5 pl-4 text-right">{t("Sum")}</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {accountSummary.map((row, idx) => (
                    <tr key={idx} className="hover:bg-slate-50/70">
                      <td className="py-3 pr-4 font-medium text-slate-900">
                        <span className="font-mono text-blue-600 mr-2">{row.account}</span>
                        <span>{row.name}</span>
                      </td>
                      <td className="py-3 px-4 text-right tabular-nums text-slate-600">
                        {row.inn ? money(row.inn, 2) : ""}
                      </td>
                      <td className="py-3 px-4 text-right tabular-nums text-slate-600">
                        {row.ut ? money(row.ut, 2) : ""}
                      </td>
                      <td className="py-3 pl-4 text-right font-semibold tabular-nums text-slate-900">
                        {money(row.sum, 2)}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </section>

          {/* Detailed Posting Lines Card */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <div className="border-b border-slate-100 pb-3 mb-4">
              <h2 className="text-[15px] font-semibold text-slate-900">
                {dateLabel(transaction.date)} – {transaction.memo || transaction.name || t("Bokføring")}
              </h2>
            </div>

            <div className="overflow-x-auto">
              <table className="w-full text-left border-collapse text-[13px]">
                <thead>
                  <tr className="border-b border-slate-200 text-slate-400 font-normal">
                    <th className="py-2 pr-3">#</th>
                    <th className="py-2 px-3">{t("Konto")}</th>
                    <th className="py-2 px-3">{t("Navn")}</th>
                    <th className="py-2 px-3">{t("Mva-kode")}</th>
                    <th className="py-2 pl-3 text-right">{t("Beløp")}</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {postings.map((p, idx) => {
                    const accObj = accounts.find((a) => a.code === p.account);
                    return (
                      <tr key={idx}>
                        <td className="py-2.5 pr-3 text-slate-400 tabular-nums">{idx + 1}</td>
                        <td className="py-2.5 px-3 font-mono text-blue-600 font-semibold">{p.account}</td>
                        <td className="py-2.5 px-3 font-medium text-slate-800">{p.accountName || accObj?.name || ""}</td>
                        <td className="py-2.5 px-3 text-slate-500 text-[12px]">{p.vatCode || "0"}</td>
                        <td className="py-2.5 pl-3 text-right font-semibold tabular-nums text-slate-900">
                          {money(p.amount || 0, 2)}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </section>

          {/* Attached Document Preview */}
          {files.length > 0 && (
            <section className={`${cardClass} p-5 sm:p-6`}>
              <h2 className="text-[15px] font-semibold text-slate-900 mb-3">{t("Dokumentasjon")}</h2>
              {previewFile?.url && (
                <div>
                  <p className="text-[13px] font-medium text-slate-700 mb-2">{previewFile.name}</p>
                  {previewFile.type === "application/pdf" ? (
                    <PDFPreview
                      url={previewFile.url}
                      title={previewFile.name}
                      language={language}
                      className="h-[680px] w-full rounded"
                      onOpenExternal={onOpenExternal ? () => onOpenExternal(previewFile) : undefined}
                    />
                  ) : (
                    <img src={previewFile.url} alt={previewFile.name} className="max-h-64 w-full object-contain rounded" />
                  )}
                </div>
              )}
            </section>
          )}
        </div>

        {/* Right Column: Relevante linker & Description */}
        <div className="space-y-6 min-w-0">
          {/* Relevante linker */}
          <section className={`${cardClass} p-5 sm:p-6 space-y-4`}>
            <h2 className="text-[15px] font-semibold text-slate-900">{t("Relevante linker")}</h2>

            {relatedPurchase && (
              <div className="rounded-xl border border-blue-200 bg-blue-50/70 p-4">
                <p className="text-[12px] font-medium text-blue-800">{t("Dette er bokføring av:")}</p>
                <button
                  type="button"
                  onClick={() => onOpenPurchase?.(relatedPurchase)}
                  className="mt-2 inline-flex items-center gap-1.5 rounded-lg bg-blue-600 px-3 py-1.5 text-[13px] font-medium text-white shadow-sm hover:bg-blue-700 transition"
                >
                  <ExternalLink size={13} />
                  <span>
                    (vis side) → {t("Kjøp")} {purchaseRef} {supplierName ? `– ${supplierName}` : ""}
                  </span>
                </button>
              </div>
            )}

            <div className="space-y-2 text-[13px] divide-y divide-slate-100">
              {relatedPurchase && (
                <div className="pt-2 flex justify-between items-center">
                  <span className="text-slate-500">{t("Bokføring av")}:</span>
                  <button
                    type="button"
                    onClick={() => onOpenPurchase?.(relatedPurchase)}
                    className="font-medium text-blue-600 hover:underline"
                  >
                    {t("Kjøp")} {purchaseRef}
                  </button>
                </div>
              )}

              {supplierName && (
                <div className="pt-2 flex justify-between items-center">
                  <span className="text-slate-500">{t("Nhà cung cấp")}:</span>
                  <button
                    type="button"
                    onClick={() => onOpenSupplier?.(supplierObj || { name: supplierName })}
                    className="font-medium text-blue-600 hover:underline"
                  >
                    {supplierName}
                  </button>
                </div>
              )}
            </div>
          </section>

          {transaction.source === 'invoice' && transaction.documentID && (onRecordCollectionEvent || onVerifyLegacyVATOrigin) && (
            <CollectionEvidencePanel key={transaction.documentID} transaction={transaction} language={language} bankAccounts={bankAccounts}
              cardClass={cardClass} secondaryButtonClass={secondaryButtonClass} primaryButtonClass={primaryButtonClass}
              focusClass={focusClass} onRecordEvent={onRecordCollectionEvent} onRecordSecurity={onRecordSecurityEvent} onVerifyOrigin={onVerifyLegacyVATOrigin} />
          )}

          {/* Description Card */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <h2 className="text-[15px] font-semibold text-slate-900 mb-2">{t("Beskrivelse")}</h2>
            <p className="text-[13px] text-slate-600 leading-relaxed">
              {transaction.memo || transaction.name || t("Ingen beskrivelse")}
            </p>
          </section>
        </div>
      </div>
    </div>
  );
}
