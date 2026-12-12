import React, { useState, useMemo, useRef } from "react";
import {
  Store,
  Plus,
  Trash2,
  Paperclip,
  AlertTriangle,
  CheckCircle2,
  FileText,
  X,
  Upload,
  Calendar,
  HelpCircle,
} from "lucide-react";
import AccountSelect from "./AccountSelect.jsx";
import { coreDefaultAccounts } from "./defaultAccounts.js";
import { formatMoney } from "./moneyFormat.js";

const PLATFORM_SUGGESTIONS = [
  "Z-rapport",
  "Shopify",
  "Vipps",
  "Stripe",
  "Kassasystem",
  "Square",
  "Wolt",
  "Foodora",
  "Etsy",
];

/**
 * Pure helper: Parse a localized or numeric string into a finite number in NOK.
 * Returns NaN if empty or invalid.
 */
export function parseAmountNumber(raw) {
  if (typeof raw === "number") return Number.isFinite(raw) ? raw : NaN;
  if (typeof raw !== "string") return NaN;
  const cleaned = raw.trim().replace(/\s+/g, "").replace(",", ".");
  if (!cleaned) return NaN;
  const num = Number(cleaned);
  return Number.isFinite(num) ? num : NaN;
}

/**
 * Pure helper: Compute gross sales, refunds, fee, and expected net settlement in øre & NOK.
 * Mirrors Swift's ExternalSaleEditor.expectedSettlement calculation.
 */
export function computeExternalSaleSummary(lines = [], feeRaw = "0") {
  let grossSalesOre = 0;
  let refundsOre = 0;
  let allLinesValid = Array.isArray(lines) && lines.length > 0;

  for (const line of lines || []) {
    const val = parseAmountNumber(line.grossAmount);
    if (!Number.isFinite(val) || val <= 0) {
      allLinesValid = false;
      continue;
    }
    const ore = Math.round(val * 100);
    if (line.isRefund) {
      refundsOre += ore;
    } else {
      grossSalesOre += ore;
    }
  }

  const feeVal = parseAmountNumber(feeRaw === "" ? "0" : feeRaw);
  const feeValid = Number.isFinite(feeVal) && feeVal >= 0;
  const feeOre = feeValid ? Math.round(feeVal * 100) : 0;

  const netBeforeFeeOre = grossSalesOre - refundsOre;
  const expectedSettlementOre = netBeforeFeeOre - feeOre;

  return {
    grossSalesOre,
    refundsOre,
    feeOre,
    expectedSettlementOre,
    grossSales: grossSalesOre / 100,
    refunds: refundsOre / 100,
    fee: feeOre / 100,
    expectedSettlement: allLinesValid && feeValid ? expectedSettlementOre / 100 : null,
    isValid: allLinesValid && feeValid,
  };
}

/**
 * Pure helper: Resolve default output VAT code for a selected revenue account.
 */
export function resolveDefaultOutputVATCode(
  accountCode,
  companyAccounts = [],
  companyVATRegistered = true
) {
  if (!companyVATRegistered) return "none";
  const code = String(accountCode || "").trim();
  const found = (companyAccounts || []).find((a) => String(a.code) === code);
  if (found) {
    const rate = Number(found.defaultVAT ?? (found.mva?.includes("25") ? 25 : found.mva?.includes("15") ? 15 : found.mva?.includes("12") ? 12 : 0));
    if (rate === 25) return "output25";
    if (rate === 15) return "output15";
    if (rate === 12) return "output12";
    if (found.defaultVAT !== undefined) return "none";
  }
  if (code.startsWith("30") || code === "3200") return "output25";
  if (code.startsWith("303") || code.startsWith("33")) return "output15";
  if (code.startsWith("304") || code.startsWith("34")) return "output12";
  return "none";
}

/**
 * Pure helper: Client-side pre-validation before opening confirmation modal.
 */
export function validateExternalSaleForm({
  platform,
  periodStart,
  periodEnd,
  lines,
  feeAmount,
  settlementAccount,
  language = "no",
}) {
  const L = (no, en, vi) => (language === "vi" ? vi : language === "en" ? en : no);

  if (!String(platform || "").trim()) {
    return L(
      "Oppgi system eller plattform (f.eks. Shopify eller Z-rapport).",
      "Enter a system or platform (e.g. Shopify or Z-report).",
      "Vui lòng nhập hệ thống hoặc nền tảng (vd: Shopify hoặc Z-rapport)."
    );
  }
  if (!periodStart || !periodEnd || periodStart > periodEnd) {
    return L(
      "Fra-datoen må være før eller lik til-datoen.",
      "From-date must be on or before to-date.",
      "Ngày bắt đầu phải trước hoặc bằng ngày kết thúc."
    );
  }
  if (!Array.isArray(lines) || lines.length === 0) {
    return L(
      "Oppgi minst én salgs- eller returlinje.",
      "Add at least one sales or refund line.",
      "Cần ít nhất một dòng doanh thu hoặc hoàn trả."
    );
  }
  for (const line of lines) {
    if (!String(line.description || "").trim()) {
      return L(
        "Hver salgslinje må ha en beskrivelse.",
        "Each sales line must have a description.",
        "Mỗi dòng doanh thu phải có mô tả."
      );
    }
    const gross = parseAmountNumber(line.grossAmount);
    if (!Number.isFinite(gross) || gross <= 0) {
      return L(
        "Oppgi et positivt bruttobeløp på hver salgs- eller returlinje.",
        "Enter a positive gross amount on each sales or refund line.",
        "Vui lòng nhập số tiền brutto dương cho mỗi dòng."
      );
    }
    if (!String(line.revenueAccount || "").startsWith("3")) {
      return L(
        "Velg en gyldig salgskonto i klasse 3 på hver linje.",
        "Select a valid class 3 revenue account on each line.",
        "Vui lòng chọn tài khoản doanh thu loại 3 hợp lệ cho mỗi dòng."
      );
    }
  }
  const fee = parseAmountNumber(feeAmount === "" ? "0" : feeAmount);
  if (!Number.isFinite(fee) || fee < 0) {
    return L(
      "Plattformgebyret kan ikke være negativt.",
      "Platform fee cannot be negative.",
      "Phí nền tảng không được âm."
    );
  }
  if (!String(settlementAccount || "").trim()) {
    return L(
      "Velg en oppgjørskonto (f.eks. 1570 eller bankkonto).",
      "Select a settlement account (e.g. 1570 or bank account).",
      "Vui lòng chọn tài khoản đối ứng (vd: 1570 hoặc tài khoản ngân hàng)."
    );
  }
  return null;
}

const primaryButtonClass =
  "inline-flex items-center justify-center gap-2 rounded-lg bg-blue-600 px-4 py-2.5 text-[14px] font-medium text-white transition hover:bg-blue-700 disabled:cursor-not-allowed disabled:opacity-40";
const secondaryButtonClass =
  "inline-flex items-center justify-center gap-2 rounded-lg border border-slate-200 bg-surface px-3 py-2.5 text-[14px] font-medium text-slate-600 transition hover:bg-slate-50 disabled:cursor-not-allowed disabled:opacity-40";
const inputClass =
  "w-full rounded-lg border border-slate-200 bg-surface px-3 py-2 text-[14px] text-slate-800 outline-none transition focus:border-blue-500 focus:ring-4 focus:ring-blue-500/10";
const cardClass =
  "rounded-xl border border-slate-200/90 bg-surface shadow-[0_2px_6px_-3px_rgba(15,23,42,0.08)]";

export default function ExternalSalesView(props) {
  const {
    language = "no",
    currency = "NOK",
    companyVATRegistered = true,
    accounts = [],
    chartOfAccounts = [],
    paymentAccounts = [
      { code: "1920", name: "Bankinnskudd" },
      { code: "1900", name: "Kontanter" },
    ],
    transactions = [],
    onPostExternalSale,
    onOpenTransaction,
  } = props;

  const L = (no, en, vi) => (language === "vi" ? vi : language === "en" ? en : no);
  const locale = language === "vi" ? "vi-VN" : language === "en" ? "en-GB" : "nb-NO";
  const money = (val) => formatMoney(val ?? 0, locale, currency, 2);

  const today = useMemo(() => new Date().toISOString().slice(0, 10), []);

  const companyAccounts = useMemo(() => {
    if (Array.isArray(chartOfAccounts) && chartOfAccounts.length > 0) return chartOfAccounts;
    if (Array.isArray(accounts) && accounts.length > 0) return accounts;
    return coreDefaultAccounts;
  }, [chartOfAccounts, accounts]);

  const defaultRevAccount = "3000";
  const defaultTaxCode = useMemo(
    () => resolveDefaultOutputVATCode(defaultRevAccount, companyAccounts, companyVATRegistered),
    [companyAccounts, companyVATRegistered]
  );

  const createLine = () => ({
    id: Math.random().toString(36).slice(2, 10),
    description: "",
    grossAmount: "",
    revenueAccount: defaultRevAccount,
    taxCode: defaultTaxCode,
    isRefund: false,
  });

  const [activeTab, setActiveTab] = useState("new"); // "new" | "history"
  const [platform, setPlatform] = useState("");
  const [periodStart, setPeriodStart] = useState(today);
  const [periodEnd, setPeriodEnd] = useState(today);
  const [reference, setReference] = useState("");
  const [settlementAccount, setSettlementAccount] = useState("1570");
  const [feeAmount, setFeeAmount] = useState("0");
  const [feeAccount, setFeeAccount] = useState("7770");
  const [lines, setLines] = useState(() => [createLine()]);
  const [files, setFiles] = useState([]);
  const [error, setError] = useState("");
  const [successMsg, setSuccessMsg] = useState("");
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [busy, setBusy] = useState(false);

  const fileInputRef = useRef(null);

  const externalSaleEntries = useMemo(() => {
    return (transactions || [])
      .filter((t) => t.source === "externalSale")
      .sort((a, b) => {
        const d = String(b.date || "").localeCompare(String(a.date || ""));
        if (d !== 0) return d;
        return Number(b.number || 0) - Number(a.number || 0);
      });
  }, [transactions]);

  const settlementOptions = useMemo(() => {
    const opts = [];
    const seen = new Set();
    const addOpt = (code, name) => {
      const c = String(code || "").trim();
      if (!c || seen.has(c)) return;
      seen.add(c);
      opts.push({ code: c, name: name || `Konto ${c}` });
    };
    addOpt(
      "1570",
      L(
        "Andre kortsiktige fordringer (oppgjørskonto plattform)",
        "Other short-term receivables (platform clearing)",
        "Khoản phải thu ngắn hạn khác (tài khoản đối ứng nền tảng)"
      )
    );
    for (const p of paymentAccounts || []) {
      addOpt(p.code, p.name);
    }
    for (const acc of companyAccounts) {
      if (acc.payment || String(acc.code).startsWith("19")) {
        addOpt(acc.code, acc.name);
      }
    }
    return opts;
  }, [paymentAccounts, companyAccounts, language]);

  const taxOptions = useMemo(() => {
    if (!companyVATRegistered) {
      return [{ value: "none", label: L("Ingen MVA (0 %)", "No VAT (0%)", "Không MVA (0%)") }];
    }
    return [
      { value: "none", label: L("Ingen MVA (0 %)", "No VAT (0%)", "Không MVA (0%)") },
      { value: "output25", label: L("25 % (Utgående MVA)", "25% (Output VAT)", "25% (MVA đầu ra)") },
      { value: "output15", label: L("15 % (Utgående MVA, mat)", "15% (Output VAT, food)", "15% (MVA thực phẩm)") },
      { value: "output12", label: L("12 % (Utgående MVA, transport/kultur)", "12% (Output VAT, transport)", "12% (MVA vận tải/văn hóa)") },
    ];
  }, [companyVATRegistered, language]);

  const summary = useMemo(
    () => computeExternalSaleSummary(lines, feeAmount),
    [lines, feeAmount]
  );

  const updateLine = (id, patch) => {
    setLines((prev) =>
      prev.map((item) => {
        if (item.id !== id) return item;
        const updated = { ...item, ...patch };
        if (patch.revenueAccount !== undefined && patch.taxCode === undefined) {
          updated.taxCode = resolveDefaultOutputVATCode(
            patch.revenueAccount,
            companyAccounts,
            companyVATRegistered
          );
        }
        return updated;
      })
    );
    setError("");
    setSuccessMsg("");
  };

  const removeLine = (id) => {
    setLines((prev) => (prev.length > 1 ? prev.filter((item) => item.id !== id) : prev));
    setError("");
  };

  const addLine = () => {
    setLines((prev) => [...prev, createLine()]);
    setError("");
  };

  const handleFilesSelected = (fileList) => {
    if (!fileList || fileList.length === 0) return;
    const incoming = Array.from(fileList).map((f) => ({
      id: `${f.name}-${f.size}-${Math.random().toString(36).slice(2, 7)}`,
      name: f.name,
      size: f.size,
      file: f,
    }));
    setFiles((prev) => [...prev, ...incoming]);
    setError("");
  };

  const handleDrop = (e) => {
    e.preventDefault();
    e.stopPropagation();
    if (e.dataTransfer?.files?.length) {
      handleFilesSelected(e.dataTransfer.files);
    }
  };

  const resetForm = () => {
    setPlatform("");
    setPeriodStart(today);
    setPeriodEnd(today);
    setReference("");
    setSettlementAccount("1570");
    setFeeAmount("0");
    setFeeAccount("7770");
    setLines([createLine()]);
    setFiles([]);
    setError("");
    setConfirmOpen(false);
  };

  const handleReviewAndConfirm = (e) => {
    e?.preventDefault();
    setError("");
    setSuccessMsg("");
    const validationErr = validateExternalSaleForm({
      platform,
      periodStart,
      periodEnd,
      lines,
      feeAmount,
      settlementAccount,
      language,
    });
    if (validationErr) {
      setError(validationErr);
      return;
    }
    setConfirmOpen(true);
  };

  const handleCommit = async () => {
    if (busy) return;
    setBusy(true);
    setError("");
    try {
      if (!onPostExternalSale) {
        throw new Error(
          L(
            "Bokføring krever tilkobling til Mini Regnskap-kjernen.",
            "Posting requires connection to Mini Regnskap core.",
            "Hạch toán yêu cầu kết nối với nhân Mini Regnskap."
          )
        );
      }
      const payload = {
        platform: platform.trim(),
        periodStart,
        periodEnd,
        reference: reference.trim(),
        settlementAccount,
        feeAmount: String(feeAmount || "0").trim(),
        feeAccount,
        lines: lines.map((line) => ({
          description: line.description.trim(),
          grossAmount: String(line.grossAmount).trim(),
          revenueAccount: line.revenueAccount,
          taxCode: companyVATRegistered ? line.taxCode : "none",
          isRefund: Boolean(line.isRefund),
        })),
      };
      const attachmentList = files.map((f) => ({
        name: f.name,
        file: f.file,
        nativePath: f.nativePath,
      }));
      await onPostExternalSale(payload, attachmentList);
      const savedPlatform = platform.trim();
      resetForm();
      setSuccessMsg(
        L(
          `Salgsoppgjør fra ${savedPlatform} er bokført.`,
          `Sales settlement from ${savedPlatform} has been posted.`,
          `Đã hạch toán doanh thu từ ${savedPlatform}.`
        )
      );
    } catch (err) {
      setConfirmOpen(false);
      setError(err?.message || String(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-6">
      {/* Header & Tabs */}
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <div className="flex items-center gap-2.5">
            <span className="flex size-9 items-center justify-center rounded-lg bg-blue-50 text-blue-600">
              <Store size={19} />
            </span>
            <h1 className="text-[22px] font-semibold tracking-tight text-slate-900">
              {L("Registrer annet salg", "Record external sales", "Ghi nhận doanh thu khác")}
            </h1>
          </div>
          <p className="mt-1.5 max-w-2xl text-[14px] leading-6 text-slate-500">
            {L(
              "Samle salg fra Shopify, Z-rapport, kassasystem eller en annen plattform i ett balansert bilag.",
              "Summarize sales from Shopify, Z-reports, POS, or another platform into one balanced voucher.",
              "Tổng hợp doanh thu từ Shopify, Z-rapport, máy POS hoặc nền tảng khác thành một chứng từ cân đối."
            )}
          </p>
        </div>

        <div className="inline-flex rounded-xl border border-slate-200 bg-surface p-1">
          <button
            type="button"
            onClick={() => setActiveTab("new")}
            className={`rounded-lg px-3.5 py-1.5 text-[13px] font-medium transition ${
              activeTab === "new"
                ? "bg-blue-600 text-white shadow-xs"
                : "text-slate-600 hover:text-slate-900"
            }`}
          >
            {L("Nytt salgsoppgjør", "New settlement", "Ghi nhận mới")}
          </button>
          <button
            type="button"
            onClick={() => setActiveTab("history")}
            className={`rounded-lg px-3.5 py-1.5 text-[13px] font-medium transition ${
              activeTab === "history"
                ? "bg-blue-600 text-white shadow-xs"
                : "text-slate-600 hover:text-slate-900"
            }`}
          >
            {L("Bokførte oppgjør", "Posted settlements", "Đã ghi sổ")} ({externalSaleEntries.length})
          </button>
        </div>
      </div>

      {successMsg && (
        <div
          role="status"
          className="flex items-center justify-between gap-3 rounded-xl border border-emerald-200 bg-emerald-50/80 px-4 py-3 text-[14px] text-emerald-800"
        >
          <div className="flex items-center gap-2.5">
            <CheckCircle2 size={18} className="shrink-0 text-emerald-600" />
            <span>{successMsg}</span>
          </div>
          <button
            type="button"
            onClick={() => setActiveTab("history")}
            className="text-[13px] font-semibold text-emerald-700 underline hover:text-emerald-900"
          >
            {L("Se i listen", "View in list", "Xem danh sách")}
          </button>
        </div>
      )}

      {error && (
        <div
          role="alert"
          className="flex items-start gap-2.5 rounded-xl border border-rose-200 bg-rose-50/90 px-4 py-3 text-[14px] text-rose-800"
        >
          <AlertTriangle size={18} className="mt-0.5 shrink-0 text-rose-600" />
          <div className="flex-1">{error}</div>
          <button
            type="button"
            onClick={() => setError("")}
            aria-label={L("Lukk feilmelding", "Dismiss error", "Đóng thông báo lỗi")}
            className="text-rose-500 hover:text-rose-800"
          >
            <X size={16} />
          </button>
        </div>
      )}

      {activeTab === "new" ? (
        <form onSubmit={handleReviewAndConfirm} className="space-y-6">
          {/* 1. Kilde og rapportperiode */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <h2 className="text-[16px] font-semibold text-slate-900">
              {L("Kilde og rapportperiode", "Source and reporting period", "Nguồn và kỳ báo cáo")}
            </h2>
            <p className="mt-1 text-[13px] text-slate-500">
              {L(
                "Velg eller skriv inn navnet på kassasystemet eller salgsplattformen, samt perioden rapporten gjelder for.",
                "Select or enter the POS or sales platform name and the period covered by the report.",
                "Chọn hoặc nhập tên hệ thống POS / nền tảng bán hàng và kỳ báo cáo tương ứng."
              )}
            </p>

            <div className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
              <div className="sm:col-span-2">
                <label className="block text-[13px] font-medium text-slate-700">
                  {L("System eller plattform", "System or platform", "Hệ thống / Nền tảng")}
                </label>
                <input
                  type="text"
                  value={platform}
                  onChange={(e) => {
                    setPlatform(e.target.value);
                    setError("");
                  }}
                  placeholder={L(
                    "f.eks. Shopify, Z-rapport, Vipps, Kassasystem",
                    "e.g. Shopify, Z-report, Vipps, POS",
                    "vd: Shopify, Z-rapport, Vipps, POS"
                  )}
                  className={`${inputClass} mt-1.5`}
                />
                <div className="mt-2 flex flex-wrap gap-1.5">
                  {PLATFORM_SUGGESTIONS.map((item) => (
                    <button
                      key={item}
                      type="button"
                      onClick={() => {
                        setPlatform(item);
                        setError("");
                      }}
                      className={`rounded-md border px-2 py-0.5 text-[12px] transition ${
                        platform === item
                          ? "border-blue-500 bg-blue-50 font-medium text-blue-700"
                          : "border-slate-200 bg-slate-50/70 text-slate-600 hover:bg-slate-100"
                      }`}
                    >
                      {item}
                    </button>
                  ))}
                </div>
              </div>

              <div>
                <label className="block text-[13px] font-medium text-slate-700">
                  {L("Fra dato", "From date", "Từ ngày")}
                </label>
                <input
                  type="date"
                  value={periodStart}
                  onChange={(e) => {
                    setPeriodStart(e.target.value);
                    if (periodEnd && e.target.value > periodEnd) {
                      setPeriodEnd(e.target.value);
                    }
                    setError("");
                  }}
                  className={`${inputClass} mt-1.5 tabular-nums`}
                />
              </div>

              <div>
                <label className="block text-[13px] font-medium text-slate-700">
                  {L("Til dato (bokføringsdato)", "To date (posting date)", "Đến ngày (ngày ghi sổ)")}
                </label>
                <input
                  type="date"
                  value={periodEnd}
                  onChange={(e) => {
                    setPeriodEnd(e.target.value);
                    setError("");
                  }}
                  className={`${inputClass} mt-1.5 tabular-nums`}
                />
              </div>

              <div className="sm:col-span-2 lg:col-span-4">
                <label className="block text-[13px] font-medium text-slate-700">
                  {L("Rapportnummer / referanse (valgfritt)", "Report number / reference (optional)", "Số báo cáo / tham chiếu (tùy chọn)")}
                </label>
                <input
                  type="text"
                  value={reference}
                  onChange={(e) => setReference(e.target.value)}
                  placeholder={L(
                    "f.eks. Z-rapport #104 eller utbetalings-ID",
                    "e.g. Z-report #104 or payout ID",
                    "vd: Z-rapport #104 hoặc mã đối soát"
                  )}
                  className={`${inputClass} mt-1.5`}
                />
              </div>
            </div>
          </section>

          {/* 2. Salg fordelt på konto og MVA */}
          <section className={`${cardClass} p-5 sm:p-6`}>
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div>
                <h2 className="text-[16px] font-semibold text-slate-900">
                  {L(
                    "Salg fordelt på konto og MVA",
                    "Sales distributed by account and VAT",
                    "Doanh thu phân bổ theo tài khoản và MVA"
                  )}
                </h2>
                <p className="mt-0.5 text-[13px] text-slate-500">
                  {L(
                    "Oppgi bruttobeløp (inkludert MVA) for hver linje. Retur/refusjon trekkes fra salget og reverserer MVA.",
                    "Enter gross amounts (including VAT) for each line. Refunds reduce sales and reverse VAT.",
                    "Nhập số tiền brutto (đã gồm MVA) cho từng dòng. Dòng hoàn trả sẽ giảm doanh thu và hoàn MVA."
                  )}
                </p>
              </div>
              <button type="button" onClick={addLine} className={secondaryButtonClass}>
                <Plus size={16} />
                {L("Legg til linje", "Add line", "Thêm dòng")}
              </button>
            </div>

            <div className="mt-4 space-y-3">
              {lines.map((line, index) => (
                <div
                  key={line.id}
                  className="rounded-xl border border-slate-200/90 bg-slate-50/50 p-4 transition"
                >
                  <div className="grid gap-3 sm:grid-cols-12 sm:items-end">
                    <div className="sm:col-span-4">
                      <label className="block text-[12px] font-medium text-slate-600">
                        {L("Beskrivelse", "Description", "Mô tả")} #{index + 1}
                      </label>
                      <input
                        type="text"
                        value={line.description}
                        onChange={(e) => updateLine(line.id, { description: e.target.value })}
                        placeholder={L(
                          "f.eks. Dagsomsetning 25 % eller retur",
                          "e.g. Daily sales 25% or refund",
                          "vd: Doanh thu 25% hoặc hàng trả lại"
                        )}
                        className={`${inputClass} mt-1`}
                      />
                    </div>

                    <div className="sm:col-span-2">
                      <label className="block text-[12px] font-medium text-slate-600">
                        {L("Type", "Type", "Loại")}
                      </label>
                      <select
                        value={line.isRefund ? "refund" : "sale"}
                        onChange={(e) =>
                          updateLine(line.id, { isRefund: e.target.value === "refund" })
                        }
                        className={`${inputClass} mt-1`}
                      >
                        <option value="sale">{L("Salg", "Sale", "Doanh thu")}</option>
                        <option value="refund">
                          {L("Retur / refusjon", "Refund / return", "Hoàn trả")}
                        </option>
                      </select>
                    </div>

                    <div className="sm:col-span-2">
                      <label className="block text-[12px] font-medium text-slate-600">
                        {L("Bruttobeløp (NOK)", "Gross amount (NOK)", "Brutto (NOK)")}
                      </label>
                      <input
                        type="number"
                        step="0.01"
                        min="0"
                        value={line.grossAmount}
                        onChange={(e) => updateLine(line.id, { grossAmount: e.target.value })}
                        placeholder="0.00"
                        className={`${inputClass} mt-1 tabular-nums`}
                      />
                    </div>

                    <div className="sm:col-span-2">
                      <label className="block text-[12px] font-medium text-slate-600">
                        {L("Salgskonto (klasse 3)", "Revenue account", "Tài khoản doanh thu")}
                      </label>
                      <div className="mt-1">
                        <AccountSelect
                          value={line.revenueAccount}
                          onChange={(code) => updateLine(line.id, { revenueAccount: code })}
                          accounts={companyAccounts.filter((a) => String(a.code).startsWith("3"))}
                          kind="income"
                          language={language}
                        />
                      </div>
                    </div>

                    <div className="flex items-end gap-2 sm:col-span-2">
                      <div className="min-w-0 flex-1">
                        <label className="block text-[12px] font-medium text-slate-600">
                          {L("MVA", "VAT", "MVA")}
                        </label>
                        <select
                          value={companyVATRegistered ? line.taxCode : "none"}
                          disabled={!companyVATRegistered}
                          onChange={(e) => updateLine(line.id, { taxCode: e.target.value })}
                          className={`${inputClass} mt-1`}
                        >
                          {taxOptions.map((opt) => (
                            <option key={opt.value} value={opt.value}>
                              {opt.label}
                            </option>
                          ))}
                        </select>
                      </div>

                      <button
                        type="button"
                        disabled={lines.length === 1}
                        onClick={() => removeLine(line.id)}
                        title={L("Fjern linje", "Remove line", "Xóa dòng")}
                        aria-label={L("Fjern linje", "Remove line", "Xóa dòng")}
                        className="mb-0.5 rounded-lg border border-slate-200 bg-surface p-2.5 text-slate-500 transition hover:border-rose-200 hover:bg-rose-50 hover:text-rose-600 disabled:cursor-not-allowed disabled:opacity-30"
                      >
                        <Trash2 size={16} />
                      </button>
                    </div>
                  </div>
                </div>
              ))}
            </div>
          </section>

          {/* 3. Gebyr, oppgjør og rapportbilag */}
          <div className="grid gap-6 lg:grid-cols-12">
            <section className={`${cardClass} p-5 sm:p-6 lg:col-span-7`}>
              <h2 className="text-[16px] font-semibold text-slate-900">
                {L("Gebyr og oppgjør", "Fee and settlement", "Phí và tài khoản đối ứng")}
              </h2>

              <div className="mt-4 grid gap-4 sm:grid-cols-2">
                <div>
                  <label className="block text-[13px] font-medium text-slate-700">
                    {L("Plattformgebyr i NOK", "Platform fee in NOK", "Phí nền tảng (NOK)")}
                  </label>
                  <input
                    type="number"
                    step="0.01"
                    min="0"
                    value={feeAmount}
                    onChange={(e) => {
                      setFeeAmount(e.target.value);
                      setError("");
                    }}
                    placeholder="0.00"
                    className={`${inputClass} mt-1.5 tabular-nums`}
                  />
                </div>

                <div>
                  <label className="block text-[13px] font-medium text-slate-700">
                    {L("Gebyrkonto", "Fee expense account", "Tài khoản chi phí phí")}
                  </label>
                  <div className="mt-1.5">
                    <AccountSelect
                      value={feeAccount}
                      onChange={(code) => setFeeAccount(code)}
                      accounts={companyAccounts}
                      kind="expense"
                      language={language}
                    />
                  </div>
                </div>

                <div className="sm:col-span-2">
                  <label className="block text-[13px] font-medium text-slate-700">
                    {L("Oppgjørskonto", "Settlement account", "Tài khoản đối ứng thanh toán")}
                  </label>
                  <select
                    value={settlementAccount}
                    onChange={(e) => setSettlementAccount(e.target.value)}
                    className={`${inputClass} mt-1.5`}
                  >
                    {settlementOptions.map((opt) => (
                      <option key={opt.code} value={opt.code}>
                        {opt.code} · {opt.name}
                      </option>
                    ))}
                  </select>
                </div>
              </div>

              {/* Expected settlement box */}
              <div className="mt-5 rounded-xl border border-blue-100 bg-blue-50/50 p-4">
                <div className="grid grid-cols-2 gap-2 text-[13px] text-slate-600 sm:grid-cols-4">
                  <div>
                    <span className="block text-[11px] uppercase tracking-wider text-slate-400">
                      {L("Brutto salg", "Gross sales", "Doanh thu gộp")}
                    </span>
                    <span className="mt-0.5 block font-semibold tabular-nums text-slate-800">
                      {money(summary.grossSales)}
                    </span>
                  </div>
                  <div>
                    <span className="block text-[11px] uppercase tracking-wider text-slate-400">
                      {L("Refusjoner", "Refunds", "Hoàn trả")}
                    </span>
                    <span className="mt-0.5 block font-semibold tabular-nums text-rose-700">
                      − {money(summary.refunds)}
                    </span>
                  </div>
                  <div>
                    <span className="block text-[11px] uppercase tracking-wider text-slate-400">
                      {L("Plattformgebyr", "Platform fee", "Phí nền tảng")}
                    </span>
                    <span className="mt-0.5 block font-semibold tabular-nums text-slate-700">
                      − {money(summary.fee)}
                    </span>
                  </div>
                  <div>
                    <span className="block text-[11px] uppercase tracking-wider text-blue-700">
                      {L("Beregnet oppgjør", "Expected settlement", "Số tiền đối ứng dự kiến")}
                    </span>
                    <span className="mt-0.5 block text-[15px] font-bold tabular-nums text-blue-900">
                      {summary.expectedSettlement !== null ? money(summary.expectedSettlement) : "—"}
                    </span>
                  </div>
                </div>
              </div>

              <div className="mt-3 flex items-start gap-2 text-[12px] leading-5 text-slate-500">
                <HelpCircle size={15} className="mt-0.5 shrink-0 text-slate-400" />
                <p>
                  {L(
                    "Bruk konto 1570 hvis plattformen holder tilbake beløpet før utbetaling. Registrer faktisk utbetaling ved bankavstemming. Gebyret bokføres separat som kostnad.",
                    "Use account 1570 if the platform withholds funds before payout. Record the actual payout during bank reconciliation. The fee is booked separately as an expense.",
                    "Sử dụng tài khoản 1570 nếu nền tảng giữ lại tiền trước khi chi trả. Ghi nhận khoản tiền thực nhận khi đối soát ngân hàng. Phí được hạch toán riêng vào chi phí."
                  )}
                </p>
              </div>
            </section>

            {/* Rapportbilag (Attachments) */}
            <section className={`${cardClass} flex flex-col justify-between p-5 sm:p-6 lg:col-span-5`}>
              <div>
                <h2 className="text-[16px] font-semibold text-slate-900">
                  {L("Rapportbilag", "Report attachments", "Chứng từ báo cáo đính kèm")}
                </h2>
                <p className="mt-1 text-[13px] text-slate-500">
                  {L(
                    "Du kan legge ved flere rapportfiler samtidig (PDF eller bilde).",
                    "You can attach multiple report files at once (PDF or image).",
                    "Có thể đính kèm nhiều tệp báo cáo cùng lúc (PDF hoặc hình ảnh)."
                  )}
                </p>

                <div
                  onDragOver={(e) => {
                    e.preventDefault();
                    e.stopPropagation();
                  }}
                  onDrop={handleDrop}
                  onClick={() => fileInputRef.current?.click()}
                  className="mt-4 flex cursor-pointer flex-col items-center justify-center rounded-xl border-2 border-dashed border-slate-200 bg-slate-50/60 px-4 py-6 text-center transition hover:border-blue-400 hover:bg-blue-50/30"
                >
                  <Upload size={22} className="text-slate-400" />
                  <p className="mt-2 text-[13px] font-medium text-slate-700">
                    {L(
                      "Slipp rapportfiler her, eller klikk for å velge",
                      "Drop report files here, or click to browse",
                      "Kéo thả tệp báo cáo vào đây hoặc bấm để chọn"
                    )}
                  </p>
                  <p className="mt-0.5 text-[12px] text-slate-400">PDF, PNG, JPG</p>
                  <input
                    ref={fileInputRef}
                    type="file"
                    multiple
                    accept=".pdf,.png,.jpg,.jpeg,application/pdf,image/*"
                    className="sr-only"
                    onChange={(e) => {
                      handleFilesSelected(e.target.files);
                      e.target.value = "";
                    }}
                  />
                </div>

                {files.length > 0 && (
                  <ul className="mt-3 space-y-1.5">
                    {files.map((item) => (
                      <li
                        key={item.id}
                        className="flex items-center justify-between gap-2 rounded-lg border border-slate-200 bg-surface px-3 py-2 text-[13px]"
                      >
                        <div className="flex min-w-0 items-center gap-2">
                          <Paperclip size={14} className="shrink-0 text-slate-400" />
                          <span className="truncate font-medium text-slate-700">{item.name}</span>
                        </div>
                        <button
                          type="button"
                          onClick={() =>
                            setFiles((prev) => prev.filter((f) => f.id !== item.id))
                          }
                          className="text-[12px] font-medium text-rose-600 hover:text-rose-800"
                        >
                          {L("Fjern", "Remove", "Xóa")}
                        </button>
                      </li>
                    ))}
                  </ul>
                )}
              </div>

              <p className="mt-4 text-[12px] leading-5 text-slate-400">
                {L(
                  "Legg ved PDF eller bilde av rapporten. CSV-import og direkte API-tilkoblinger er ikke aktivert ennå; tallene føres inn manuelt fra rapporten.",
                  "Attach a PDF or image of the report. CSV import and direct API connections are not enabled yet; figures are entered manually from the report.",
                  "Đính kèm PDF hoặc ảnh chụp báo cáo. Nhập CSV và kết nối API trực tiếp chưa bật; số liệu được nhập thủ công từ báo cáo."
                )}
              </p>
            </section>
          </div>

          {/* Footer */}
          <div className="flex items-center justify-end gap-3 border-t border-slate-200 pt-4">
            <button type="button" onClick={resetForm} className={secondaryButtonClass}>
              {L("Nullstill", "Reset", "Đặt lại")}
            </button>
            <button type="submit" disabled={busy} className={primaryButtonClass}>
              {L("Bokfør salgsoppgjør …", "Post sales settlement …", "Hạch toán doanh thu …")}
            </button>
          </div>
        </form>
      ) : (
        /* History List */
        <section className={`${cardClass} overflow-hidden`}>
          {externalSaleEntries.length === 0 ? (
            <div className="p-8 text-center">
              <Store size={28} className="mx-auto text-slate-400" />
              <h3 className="mt-3 text-[15px] font-semibold text-slate-800">
                {L(
                  "Ingen eksterne salgsoppgjør ennå",
                  "No external sales settlements yet",
                  "Chưa có chứng từ doanh thu ngoài nào"
                )}
              </h3>
              <p className="mx-auto mt-1 max-w-lg text-[13px] leading-6 text-slate-500">
                {L(
                  "Bruk «Nytt salgsoppgjør» når du vil bokføre dagsoppgjør (Z-rapport), oppgjør fra nettbutikk eller salg fra andre plattformer uten å opprette enkeltfakturaer.",
                  "Use 'New settlement' to book daily POS Z-reports, online store payouts, or sales from other platforms without issuing individual invoices.",
                  "Sử dụng «Ghi nhận mới» khi cần hạch toán báo cáo cuối ngày (Z-rapport), doanh thu sàn TMĐT hoặc nền tảng khác mà không tạo hóa đơn lẻ."
                )}
              </p>
            </div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-left text-[14px]">
                <thead>
                  <tr className="border-b border-slate-200 bg-slate-50/70 text-[12px] font-semibold uppercase tracking-wider text-slate-500">
                    <th className="px-5 py-3">{L("Dato", "Date", "Ngày")}</th>
                    <th className="px-5 py-3">{L("Beskrivelse / Plattform", "Description / Platform", "Mô tả / Nền tảng")}</th>
                    <th className="px-5 py-3">{L("Referanse", "Reference", "Tham chiếu")}</th>
                    <th className="px-5 py-3 text-right">{L("Beløp", "Amount", "Số tiền")}</th>
                    <th className="px-5 py-3 text-center">{L("Vedlegg", "Attachments", "Đính kèm")}</th>
                    <th className="px-5 py-3 text-right">{L("Status", "Status", "Trạng thái")}</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {externalSaleEntries.map((entry) => {
                    const hasFiles = Array.isArray(entry.files) && entry.files.length > 0;
                    const isReversed = entry.status === "reversed" || entry.isReversed;
                    return (
                      <tr
                        key={entry.id}
                        onClick={() => onOpenTransaction?.(entry)}
                        className="cursor-pointer transition hover:bg-slate-50/80"
                      >
                        <td className="whitespace-nowrap px-5 py-3.5 tabular-nums text-slate-600">
                          {entry.date}
                        </td>
                        <td className="px-5 py-3.5 font-medium text-slate-900">
                          {entry.name || entry.memo}
                        </td>
                        <td className="whitespace-nowrap px-5 py-3.5 text-slate-500">
                          {entry.reference || (entry.number ? `#${entry.number}` : "—")}
                        </td>
                        <td className="whitespace-nowrap px-5 py-3.5 text-right font-semibold tabular-nums text-slate-900">
                          {money(entry.amount)}
                        </td>
                        <td className="px-5 py-3.5 text-center text-slate-500">
                          {hasFiles ? (
                            <span className="inline-flex items-center gap-1 text-[12px]">
                              <Paperclip size={13} />
                              {entry.files.length}
                            </span>
                          ) : (
                            "—"
                          )}
                        </td>
                        <td className="whitespace-nowrap px-5 py-3.5 text-right">
                          <span
                            className={`inline-flex rounded-full px-2.5 py-0.5 text-[12px] font-medium ${
                              isReversed
                                ? "bg-slate-100 text-slate-600"
                                : "bg-emerald-50 text-emerald-700"
                            }`}
                          >
                            {isReversed
                              ? L("Tilbakeført", "Reversed", "Đã đảo")
                              : L("Bokført", "Posted", "Đã ghi sổ")}
                          </span>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </section>
      )}

      {/* Confirmation Dialog */}
      {confirmOpen && (
        <div
          role="dialog"
          aria-modal="true"
          className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/40 p-4 backdrop-blur-[1px]"
        >
          <div className={`${cardClass} w-full max-w-lg p-6`}>
            <h3 className="text-[17px] font-semibold text-slate-900">
              {L("Bokfør salgsoppgjøret?", "Post sales settlement?", "Xác nhận ghi sổ doanh thu?")}
            </h3>
            <p className="mt-2 text-[13px] leading-5 text-slate-600">
              {L(
                "Opprett ett balansert bilag med rapportperiode, salg, MVA, gebyr, oppgjørskonto og vedlagt dokumentasjon.",
                "Create one balanced voucher with reporting period, sales, VAT, fee, settlement account, and attached documentation.",
                "Tạo một chứng từ cân đối gồm kỳ báo cáo, doanh thu, MVA, phí, tài khoản đối ứng và chứng từ đính kèm."
              )}
            </p>

            <dl className="mt-4 space-y-2 rounded-xl border border-slate-200 bg-slate-50/70 p-4 text-[13px]">
              <div className="flex justify-between gap-2">
                <dt className="text-slate-500">{L("Plattform", "Platform", "Nền tảng")}:</dt>
                <dd className="font-medium text-slate-900">{platform}</dd>
              </div>
              <div className="flex justify-between gap-2">
                <dt className="text-slate-500">{L("Periode", "Period", "Kỳ báo cáo")}:</dt>
                <dd className="font-medium tabular-nums text-slate-900">
                  {periodStart} – {periodEnd}
                </dd>
              </div>
              <div className="flex justify-between gap-2">
                <dt className="text-slate-500">{L("Oppgjørskonto", "Settlement account", "Tài khoản đối ứng")}:</dt>
                <dd className="font-medium text-slate-900">{settlementAccount}</dd>
              </div>
              <div className="flex justify-between gap-2 border-t border-slate-200 pt-2">
                <dt className="font-medium text-slate-700">
                  {L("Beregnet oppgjør", "Expected settlement", "Số tiền đối ứng")}:
                </dt>
                <dd className="font-bold tabular-nums text-blue-700">
                  {summary.expectedSettlement !== null ? money(summary.expectedSettlement) : "—"}
                </dd>
              </div>
              <div className="flex justify-between gap-2">
                <dt className="text-slate-500">{L("Vedlegg", "Attachments", "Tệp đính kèm")}:</dt>
                <dd className="font-medium text-slate-900">{files.length}</dd>
              </div>
            </dl>

            <div className="mt-6 flex justify-end gap-2.5">
              <button
                type="button"
                disabled={busy}
                onClick={() => setConfirmOpen(false)}
                className={secondaryButtonClass}
              >
                {L("Avbryt", "Cancel", "Hủy")}
              </button>
              <button
                type="button"
                disabled={busy}
                onClick={handleCommit}
                className={primaryButtonClass}
              >
                {busy
                  ? L("Bokfører …", "Posting …", "Đang ghi sổ …")
                  : L("Bokfør salgsoppgjør", "Post sales settlement", "Ghi sổ doanh thu")}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
