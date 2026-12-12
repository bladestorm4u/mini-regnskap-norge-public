import React, { useState, useMemo } from 'react';
import { ArrowLeft, Plus, Wallet, FileText, Calendar, Building2, Mail, Phone, MapPin, CheckCircle2, Clock, Eye, AlertCircle, Pencil } from 'lucide-react';

export default function SupplierDetailView({
  supplier,
  allTransactions = [],
  currency = 'NOK',
  currentYear = new Date().getFullYear(),
  t,
  dateLabel,
  money,
  cardClass,
  primaryButtonClass,
  secondaryButtonClass,
  focusClass,
  onBack,
  onOpenPurchase,
  onNewPurchase,
  onEditSupplier,
}) {
  const [activeTab, setActiveTab] = useState('oversikt'); // 'oversikt' | 'kontakt' | 'kjop'
  const [onlyUnpaid, setOnlyUnpaid] = useState(false);

  const supplierName = supplier?.name || '';
  const supplierKey = supplierName.trim().toLowerCase();

  // Find all purchase transactions for this supplier
  const supplierPurchases = useMemo(() => {
    return allTransactions.filter((tx) => {
      if (!supplierKey || tx.type !== 'expense' || !['purchase','purchaseDraft'].includes(tx.source)) return false;
      const txPartner = (tx.partnerName || tx.name || '').trim().toLowerCase();
      return txPartner === supplierKey;
    });
  }, [allTransactions, supplierKey]);

  // Purchases per year
  const purchasesByYear = useMemo(() => {
    const yearMap = {};
    supplierPurchases.forEach((tx) => {
      if (tx.status === 'reversed') return;
      const yr = tx.date ? new Date(tx.date).getFullYear() : currentYear;
      if (!yearMap[yr]) {
        yearMap[yr] = { year: yr, net: 0, gross: 0 };
      }
      const gross = Number(tx.amount || tx.totalAmount || 0);
      const net = tx.netAmount != null ? Number(tx.netAmount) :
        tx.lines?.length ? tx.lines.reduce((total,line)=>total+Number(line.net ?? line.amount ?? 0),0) : gross;
      yearMap[yr].gross += gross;
      yearMap[yr].net += net;
    });

    const list = Object.values(yearMap).sort((a, b) => b.year - a.year);
    const sumGross = list.reduce((acc, row) => acc + row.gross, 0);
    const sumNet = list.reduce((acc, row) => acc + row.net, 0);
    return { list, sumGross, sumNet };
  }, [supplierPurchases, currentYear]);

  // Supplier balance: calculate total unpaid amount
  const supplierBalance = useMemo(() => {
    return supplierPurchases.reduce((acc, tx) => {
      if (tx.status === 'pending') {
        const remaining = tx.remainingAmount != null ? Number(tx.remainingAmount) : Number(tx.amount || 0);
        return acc + remaining;
      }
      return acc;
    }, 0);
  }, [supplierPurchases]);

  const drafts = supplierPurchases.filter((tx) => tx.status === 'draft');
  const recorded = supplierPurchases.filter((tx) => tx.status !== 'draft');
  const displayPurchases = onlyUnpaid ? recorded.filter((tx) => tx.status === 'pending') : recorded;

  return (
    <div className="space-y-6 pb-12">
      {/* Header */}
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
            <div className="flex items-center gap-2">
              <span className="flex size-7 items-center justify-center rounded-lg bg-blue-50 text-blue-600">
                <Building2 size={16} />
              </span>
              <h1 className="text-xl font-bold tracking-tight text-slate-900">{supplierName}</h1>
            </div>
            {supplier?.organizationNumber && (
              <p className="mt-0.5 text-[13px] text-slate-500">
                {t("Mã số DN")}: {supplier.organizationNumber}
              </p>
            )}
          </div>
        </div>

        <div className="flex items-center gap-2">
          {onEditSupplier && (
            <button
              onClick={() => onEditSupplier(supplier)}
              className={`${secondaryButtonClass} ${focusClass}`}
            >
              <Pencil size={15} />
              {t("Chỉnh sửa")}
            </button>
          )}
          <button
            onClick={() => onNewPurchase?.(supplier)}
            className={`${primaryButtonClass} ${focusClass}`}
          >
            <Plus size={15} />
            {t("Mua hàng mới")}
          </button>
        </div>
      </div>

      {/* Tabs */}
      <div className="flex border-b border-slate-200">
        {[
          { id: 'oversikt', label: t('Tổng quan') },
          { id: 'kjop', label: t('Mua hàng') },
          { id: 'kontakt', label: t('Thông tin liên hệ') },
        ].map((tab) => (
          <button
            key={tab.id}
            onClick={() => setActiveTab(tab.id)}
            className={`border-b-2 px-4 py-2.5 text-[14px] font-medium transition ${
              activeTab === tab.id
                ? 'border-blue-600 text-blue-700'
                : 'border-transparent text-slate-500 hover:border-slate-300 hover:text-slate-800'
            }`}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {activeTab === 'kontakt' && (
        <section className={`${cardClass} p-6 space-y-4 max-w-xl`}>
          <h2 className="text-[16px] font-semibold text-slate-900">{t("Thông tin liên hệ")}</h2>
          <dl className="divide-y divide-slate-100 text-[14px]">
            <div className="py-2.5 flex justify-between gap-4">
              <dt className="text-slate-500">{t("Tên nhà cung cấp")}</dt>
              <dd className="font-medium text-slate-900">{supplier.name || "–"}</dd>
            </div>
            <div className="py-2.5 flex justify-between gap-4">
              <dt className="text-slate-500">{t("Mã số tổ chức")}</dt>
              <dd className="font-mono text-slate-800">{supplier.organizationNumber || "–"}</dd>
            </div>
            <div className="py-2.5 flex justify-between gap-4">
              <dt className="text-slate-500">{t("Email")}</dt>
              <dd className="text-slate-800">{supplier.email || "–"}</dd>
            </div>
            <div className="py-2.5 flex justify-between gap-4">
              <dt className="text-slate-500">{t("Điện thoại")}</dt>
              <dd className="text-slate-800">{supplier.phone || "–"}</dd>
            </div>
            <div className="py-2.5 flex justify-between gap-4">
              <dt className="text-slate-500">{t("Địa chỉ")}</dt>
              <dd className="text-right text-slate-800">
                {supplier.address || ""}
                {supplier.postalCode ? `, ${supplier.postalCode}` : ""}
                {supplier.city ? ` ${supplier.city}` : ""}
                {!supplier.address && !supplier.city && "–"}
              </dd>
            </div>
          </dl>
          {onEditSupplier && (
            <div className="pt-2">
              <button
                type="button"
                onClick={() => onEditSupplier(supplier)}
                className={`${secondaryButtonClass} ${focusClass} w-full justify-center`}
              >
                <Pencil size={14} />
                {t("Chỉnh sửa thông tin")}
              </button>
            </div>
          )}
        </section>
      )}

      {activeTab !== 'kontakt' && (
        <div className="grid min-w-0 items-start gap-6 lg:grid-cols-[minmax(0,7fr)_minmax(0,4fr)]">
          {/* Main Left Column */}
          <div className="space-y-6 min-w-0">
            {/* Purchases per year */}
            <section className={`${cardClass} p-5 sm:p-6`}>
              <h2 className="mb-4 text-[16px] font-semibold text-slate-900">
                {t("Kjøp per år")}
              </h2>
              {purchasesByYear.list.length === 0 ? (
                <p className="text-[13px] text-slate-400">{t("Chưa có giao dịch mua hàng nào cho nhà cung cấp này.")}</p>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left border-collapse text-[14px]">
                    <thead>
                      <tr className="border-b border-slate-200 text-[13px] font-medium text-slate-500">
                        <th className="py-2 pr-4">{t("Năm")}</th>
                        <th className="py-2 px-4 text-right">{t("Nettobeløp")}</th>
                        <th className="py-2 pl-4 text-right">{t("Bruttobeløp")}</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {purchasesByYear.list.map((row) => (
                        <tr key={row.year} className="hover:bg-slate-50/70">
                          <td className="py-2.5 pr-4 font-medium text-slate-800">{row.year}</td>
                          <td className="py-2.5 px-4 text-right tabular-nums text-slate-600">
                            {money(row.net, 2)}
                          </td>
                          <td className="py-2.5 pl-4 text-right tabular-nums font-medium text-slate-900">
                            {money(row.gross, 2)}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                    <tfoot>
                      <tr className="border-t border-slate-200 font-semibold text-slate-900">
                        <td className="py-2.5 pr-4">{t("Tổng")}</td>
                        <td className="py-2.5 px-4 text-right tabular-nums">
                          {money(purchasesByYear.sumNet, 2)}
                        </td>
                        <td className="py-2.5 pl-4 text-right tabular-nums">
                          {money(purchasesByYear.sumGross, 2)}
                        </td>
                      </tr>
                    </tfoot>
                  </table>
                </div>
              )}
            </section>

            {/* Drafts */}
            <section className={`${cardClass} p-5 sm:p-6`}>
              <div className="flex items-center justify-between mb-3">
                <h2 className="text-[16px] font-semibold text-slate-900">
                  {t("Bản nháp mua hàng")}
                </h2>
                <button
                  onClick={() => onNewPurchase?.(supplier)}
                  className={`${secondaryButtonClass} ${focusClass} !py-1 !px-2.5 text-[12px]`}
                >
                  <Plus size={13} />
                  {t("Mua hàng mới")}
                </button>
              </div>
              {drafts.length === 0 ? (
                <p className="text-[13px] text-slate-400 italic">{t("Không có bản nháp nào.")}</p>
              ) : (
                <div className="divide-y divide-slate-100">
                  {drafts.map((draft) => (
                    <div
                      key={draft.id}
                      onClick={() => onOpenPurchase?.(draft)}
                      className="py-2.5 flex items-center justify-between cursor-pointer hover:bg-slate-50 px-2 rounded-lg"
                    >
                      <div>
                        <p className="text-[14px] font-medium text-slate-800">
                          {draft.reference || t("Bản nháp")}
                        </p>
                        <p className="text-[12px] text-slate-400">{dateLabel(draft.date)}</p>
                      </div>
                      <span className="font-semibold text-slate-900 tabular-nums">
                        {money(draft.amount || 0)}
                      </span>
                    </div>
                  ))}
                </div>
              )}
            </section>

            {/* Purchases List */}
            <section className={`${cardClass} p-5 sm:p-6`}>
              <div className="flex flex-wrap items-center justify-between gap-4 mb-4">
                <h2 className="text-[16px] font-semibold text-slate-900">
                  {t("Mua hàng")} ({displayPurchases.length})
                </h2>
                <label className="flex items-center gap-2 text-[13px] text-slate-600 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={onlyUnpaid}
                    onChange={(e) => setOnlyUnpaid(e.target.checked)}
                    className="rounded border-slate-300 text-blue-600 focus:ring-blue-500"
                  />
                  <span>{t("Chỉ xem chưa thanh toán (Kun uoppgjorte)")}</span>
                </label>
              </div>

              {displayPurchases.length === 0 ? (
                <p className="text-[13px] text-slate-400">{t("Không tìm thấy khoản mua nào.")}</p>
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left border-collapse text-[14px]">
                    <thead>
                      <tr className="border-b border-slate-200 text-[12px] font-medium text-slate-500 uppercase">
                        <th className="py-2.5 pr-4">{t("Ngày")}</th>
                        <th className="py-2.5 px-4">{t("Nội dung / Số HĐ")}</th>
                        <th className="py-2.5 px-4">{t("Trạng thái")}</th>
                        <th className="py-2.5 pl-4 text-right">{t("Số tiền")}</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {displayPurchases.map((tx) => {
                        const isUnpaid = tx.status === 'pending';
                        const isPaid = tx.status === 'approved';
                        return (
                          <tr
                            key={tx.id}
                            onClick={() => onOpenPurchase?.(tx)}
                            className="hover:bg-slate-50/70 transition-colors cursor-pointer group"
                          >
                            <td className="py-3 pr-4 text-slate-600 tabular-nums whitespace-nowrap">
                              {dateLabel(tx.date)}
                            </td>
                            <td className="py-3 px-4 min-w-[180px]">
                              <p className="font-medium text-slate-900 group-hover:text-blue-600 transition-colors">
                                {tx.reference || tx.invoiceNumber || t("Khoản mua")}
                              </p>
                              {tx.description && (
                                <p className="text-[12px] text-slate-400 truncate max-w-xs">{tx.description}</p>
                              )}
                            </td>
                            <td className="py-3 px-4 whitespace-nowrap">
                              {isUnpaid ? (
                                <span className="inline-flex items-center gap-1 rounded-md bg-amber-50 px-2 py-0.5 text-[12px] font-medium text-amber-800 ring-1 ring-inset ring-amber-600/20">
                                  <Clock size={12} />
                                  {t("Chưa thanh toán")}
                                </span>
                              ) : isPaid ? (
                                <span className="inline-flex items-center gap-1 rounded-md bg-emerald-50 px-2 py-0.5 text-[12px] font-medium text-emerald-700 ring-1 ring-inset ring-emerald-600/20">
                                  <CheckCircle2 size={12} />
                                  {t("Đã thanh toán")}
                                </span>
                              ) : (
                                <span className="inline-flex items-center rounded-md bg-slate-100 px-2 py-0.5 text-[12px] font-medium text-slate-600">
                                  {tx.status}
                                </span>
                              )}
                            </td>
                            <td className="py-3 pl-4 text-right font-semibold text-slate-900 tabular-nums whitespace-nowrap">
                              {money(tx.amount || tx.totalAmount || 0)}
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              )}
            </section>
          </div>

          {/* Right Column: Saldo & Info */}
          <div className="space-y-6 min-w-0">
            {/* Leverandørsaldo */}
            <section className={`${cardClass} p-5 sm:p-6`}>
              <h2 className="text-[15px] font-semibold text-slate-900 mb-3">{t("Leverandør-saldo")}</h2>
              {supplierBalance > 0 ? (
                <div className="rounded-xl border border-amber-200 bg-amber-50/80 p-4">
                  <div className="flex items-center gap-2 text-amber-800 font-semibold text-[14px]">
                    <span className="size-2 rounded-full bg-amber-500" />
                    {t("Số dư nợ cần thanh toán:")}
                  </div>
                  <p className="mt-2 text-2xl font-bold tracking-tight text-amber-950 tabular-nums">
                    {money(supplierBalance)}
                  </p>
                  <p className="mt-1 text-[12px] text-amber-700 leading-relaxed">
                    {t("Bạn đang còn nợ nhà cung cấp {0} số tiền này.", { 0: supplierName })}
                  </p>
                </div>
              ) : (
                <div className="rounded-xl border border-emerald-200 bg-emerald-50/80 p-4">
                  <div className="flex items-center gap-2 text-emerald-800 font-semibold text-[14px]">
                    <CheckCircle2 size={16} />
                    {t("Đã thanh toán hết")}
                  </div>
                  <p className="mt-1 text-[13px] text-emerald-700">
                    {t("Hiện không có khoản nợ nào tồn đọng đối với nhà cung cấp này.")}
                  </p>
                </div>
              )}
            </section>

            {/* Quick Contact Card */}
            <section className={`${cardClass} p-5 sm:p-6 text-[13px] space-y-3`}>
              <h2 className="text-[15px] font-semibold text-slate-900">{t("Liên hệ nhanh")}</h2>
              {supplier.email && (
                <p className="flex items-center gap-2 text-slate-600">
                  <Mail size={14} className="text-slate-400" />
                  <a href={`mailto:${supplier.email}`} className="text-blue-600 hover:underline">{supplier.email}</a>
                </p>
              )}
              {supplier.phone && (
                <p className="flex items-center gap-2 text-slate-600">
                  <Phone size={14} className="text-slate-400" />
                  <span>{supplier.phone}</span>
                </p>
              )}
              {(supplier.address || supplier.city) && (
                <p className="flex items-start gap-2 text-slate-600">
                  <MapPin size={14} className="text-slate-400 shrink-0 mt-0.5" />
                  <span>
                    {supplier.address}
                    {supplier.postalCode ? `, ${supplier.postalCode}` : ""}
                    {supplier.city ? ` ${supplier.city}` : ""}
                  </span>
                </p>
              )}
            </section>
          </div>
        </div>
      )}
    </div>
  );
}
