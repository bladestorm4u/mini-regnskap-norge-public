import React, { useState, useEffect, useMemo } from "react";
import { downloadFile } from "./phase1Copy.js";
import { sortJournal } from "./recentDocuments.js";
import {
  FileSpreadsheet,
  TrendingUp,
  Scale,
  BookOpen,
  FileText,
  Users,
  Truck,
  PieChart,
  Download,
  RefreshCw,
  Search,
  ChevronRight,
  ChevronDown,
  CheckCircle2,
  AlertTriangle,
  Calendar,
  Building2,
  Layers,
  Wallet,
} from "lucide-react";

function formatMoney(ore, showCurrency = true) {
  const num = Number(ore || 0) / 100;
  const formatted = new Intl.NumberFormat("nb-NO", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  }).format(num);
  return showCurrency ? `${formatted} kr` : formatted;
}

function formatKr(amount, showCurrency = true) {
  const num = Number(amount || 0);
  const formatted = new Intl.NumberFormat("nb-NO", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  }).format(num);
  return showCurrency ? `${formatted} kr` : formatted;
}

function enrichVoucherAmounts(tx) {
  const sign = tx.source === "creditNote" ? -1 : 1;
  const rawGross = Math.abs(Number(tx.totalAmount ?? tx.amount ?? 0));
  let rawNet = null;
  if (tx.netAmount != null && Number.isFinite(Number(tx.netAmount))) {
    rawNet = Math.abs(Number(tx.netAmount));
  } else if (Array.isArray(tx.lines) && tx.lines.length > 0) {
    rawNet = tx.lines.reduce((sum, l) => {
      const qty = Number(l.quantity ?? 1);
      const price = Number(l.unitPrice ?? l.amount ?? 0);
      const disc = Number(l.discountPercent ?? 0);
      return sum + qty * price * (1 - disc / 100);
    }, 0);
  } else if (Number(tx.vatAmount) > 0) {
    rawNet = Math.max(0, rawGross - Math.abs(Number(tx.vatAmount)));
  } else if (Number(tx.vatRate) > 0) {
    rawNet = rawGross / (1 + Number(tx.vatRate) / 100);
  } else {
    rawNet = rawGross;
  }
  const rawVat = Math.max(0, rawGross - rawNet);
  const rawRemaining =
    tx.remainingAmount != null && Number.isFinite(Number(tx.remainingAmount))
      ? Math.max(0, Number(tx.remainingAmount))
      : tx.status === "pending" || tx.status === "unpaid" || tx.status === "overdue"
      ? rawGross
      : 0;
  return {
    ...tx,
    _brutto: sign * rawGross,
    _netto: sign * rawNet,
    _mva: sign * rawVat,
    _utestaende: tx.status === "paid" || tx.status === "completed" || tx.status === "credited" ? 0 : rawRemaining,
  };
}

export default function ReportsWorkspace({
  companyName = "Eksempelfirma AS",
  orgNumber = "",
  currentYear = 2026,
  language = "no",
  t = (s) => s,
  financialData = { income: 0, expenses: 0, result: 0 },
  allTransactions = [],
  migratedOpenItems = [],
  pendingActions = [],
  vatPeriods = [],
  exportYears = [],
  accounts = [],
  onGetReports,
  onExportReportCSV,
  onExportSAFT,
  onNavigate,
  onViewChange,
  onOpenTransaction,
  initialTab = "hub",
  initialAccountCode = "",
}) {
  const isVi = language === "vi";
  const label = (no, en, vi) => language === 'vi' ? vi : language === 'en' ? en : no;
  const [journalSort, setJournalSort] = useState(() => {
    try { return sessionStorage.getItem('mini-regnskap-journal-sort') === 'oldest' ? 'oldest' : 'newest'; }
    catch { return 'newest'; }
  });
  const changeJournalSort = value => {
    setJournalSort(value);
    try { sessionStorage.setItem('mini-regnskap-journal-sort', value); } catch { /* storage is optional */ }
  };
  const [selectedYear, setSelectedYear] = useState(
    currentYear || new Date().getFullYear()
  );
  const [activeTab, setActiveTab] = useState(initialTab || "hub");
  const [saftNotice, setSaftNotice] = useState("");
  const [exportBusy, setExportBusy] = useState(false);

  useEffect(() => {
    if (initialTab) {
      setActiveTab(initialTab);
    }
  }, [initialTab]);

  useEffect(() => {
    if (initialAccountCode) {
      setSelectedAccountCode(String(initialAccountCode));
      setActiveTab("hovedbok");
    }
  }, [initialAccountCode]);
  const [reportData, setReportData] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [searchQuery, setSearchQuery] = useState("");
  const [selectedClass, setSelectedClass] = useState("all");
  const [selectedAccountCode, setSelectedAccountCode] = useState("ALL");
  const [expandedSections, setExpandedSections] = useState({
    driftsinntekter: true,
    varekostnad: true,
    lonnskostnad: true,
    andreDriftskostnader: true,
    finansinntekter: true,
    finanskostnader: true,
    anleggsmidler: true,
    omlopsmidler: true,
    egenkapital: true,
    langsiktigGjeld: true,
    kortsiktigGjeld: true,
  });

  useEffect(() => {
    if (currentYear) setSelectedYear(currentYear);
  }, [currentYear]);

  useEffect(() => {
    onViewChange?.({ tab: activeTab, year: selectedYear });
  }, [activeTab, selectedYear]);

  const loadReports = async (yearToLoad) => {
    if (!onGetReports) return;
    setBusy(true);
    setError("");
    setReportData(null);
    try {
      const res = await onGetReports({ year: Number(yearToLoad) });
      setReportData(res);
    } catch (err) {
      setError(err?.message || "Kunne ikke laste rapportdata.");
    } finally {
      setBusy(false);
    }
  };

  useEffect(() => {
    loadReports(selectedYear);
  }, [selectedYear]);

  const toggleSection = (key) => {
    setExpandedSections((prev) => ({ ...prev, [key]: !prev[key] }));
  };

  const drilldownToAccount = (code) => {
    setSelectedAccountCode(code);
    setActiveTab("hovedbok");
  };

  const computedFallback = useMemo(() => {
    const bookedAll = allTransactions.filter(
      (tx) =>
        tx.status !== "draft" &&
        tx.status !== "reversed" &&
        ![
          "reversal",
          "paymentReversal",
          "purchaseReversal",
          "purchasePaymentReversal",
        ].includes(tx.source)
    );
    const yearTx = bookedAll.filter((tx) =>
      String(tx.date || "").startsWith(String(selectedYear))
    );
    const salesTx = yearTx
      .filter((tx) =>
        tx.source
          ? ["invoice", "creditNote", "externalSale"].includes(tx.source)
          : tx.type === "income" || tx.kind === "sale" || tx.category === "Salg"
      )
      .map(enrichVoucherAmounts);
    const purchaseTx = yearTx
      .filter((tx) =>
        tx.source
          ? tx.source === "purchase"
          : tx.type === "expense" ||
            tx.kind === "purchase" ||
            tx.category === "Kjøp"
      )
      .map(enrichVoucherAmounts);

    const migrated = migratedOpenItems.filter((item) => !item.settled && Number(item.remainingAmount) > 0).map((item) => ({
      id: item.id,
      name: item.partyName,
      reference: item.invoiceNumber,
      date: item.invoiceDate,
      dueDate: item.dueDate,
      source: item.type === "receivable" ? "migratedCustomerOpenItem" : "migratedSupplierOpenItem",
      status: "pending",
      account: item.type === "receivable" ? "1500" : "2400",
      amount: Number(item.originalAmount) || 0,
      totalAmount: Number(item.originalAmount) || 0,
      remainingAmount: Number(item.remainingAmount) || 0,
      isMigrated: true,
    }));

    const openCustomerTx = [...bookedAll, ...migrated]
      .filter((tx) =>
        tx.source
          ? ["invoice", "externalSale", "migratedCustomerOpenItem"].includes(
              tx.source
            )
          : tx.type === "income" || tx.kind === "sale"
      )
      .map(enrichVoucherAmounts)
      .filter(
        (tx) =>
          tx._utestaende > 0.005 &&
          tx.status !== "paid" &&
          tx.status !== "completed" &&
          tx.status !== "credited"
      );

    const openSupplierTx = [...bookedAll, ...migrated]
      .filter((tx) =>
        tx.source
          ? ["purchase", "migratedSupplierOpenItem"].includes(tx.source)
          : tx.type === "expense" || tx.kind === "purchase"
      )
      .map(enrichVoucherAmounts)
      .filter(
        (tx) =>
          tx._utestaende > 0.005 &&
          tx.status !== "paid" &&
          tx.status !== "completed"
      );

    const pendingMissing = (type, existing) => pendingActions.filter((item) => item.type === type && Number(item.amount) > 0 && !existing.some((tx) => tx.id === item.id || tx.journalID === item.id)).map((item) => ({
      id: item.id, name: item.name, reference: item.reference, dueDate: item.dueDate,
      status: "pending", account: type === "receivable" ? "1500" : "2400",
      remainingAmount: Number(item.amount), _utestaende: Number(item.amount), summaryOnly: true,
    }));
    return {
      yearTx,
      salesTx,
      purchaseTx,
      openCustomerTx: [...openCustomerTx, ...pendingMissing("receivable", openCustomerTx)],
      openSupplierTx: [...openSupplierTx, ...pendingMissing("payable", openSupplierTx)],
    };
  }, [allTransactions, migratedOpenItems, pendingActions, selectedYear]);

  const saldo = reportData?.saldobalanse;
  const resultat = reportData?.resultat;
  const balanse = reportData?.balanse;
  const hovedbok = reportData?.hovedbok;
  const bilagsjournal = reportData?.bilagsjournal || [];
  const availableYears = [...new Set([...exportYears, currentYear, selectedYear].map(Number).filter((year) => Number.isInteger(year) && year >= 2000 && year <= 2199))].sort((a, b) => b - a);
  const csvKinds = new Set(["resultat", "balanse", "saldobalanse", "hovedbok", "bilagsjournal"]);
  const handleDownload = async (action, payload) => {
    if (exportBusy) return;
    setExportBusy(true);
    setError("");
    try {
      if (!action) throw new Error("Eksport er bare tilgjengelig i Mac-appen.");
      const result = await action(payload);
      if (!result?.fileName || !result?.content) throw new Error("Kunne ikke opprette eksportfilen.");
      const saved = await downloadFile(result.fileName, result.content, result.mimeType);
      if (saved) setSaftNotice(`Filen er lagret: ${result.fileName}`);
    } catch (err) {
      setError(err?.message || "Kunne ikke eksportere filen.");
    } finally {
      setExportBusy(false);
    }
  };
  const handleExportSAFT = () => handleDownload(onExportSAFT, { year: selectedYear, version: "1.40" });
  const handleExportCurrentCSV = (kind = activeTab) => {
    if (csvKinds.has(kind)) handleDownload(onExportReportCSV, { year: selectedYear, kind });
  };

  const navTabs = [
    {
      id: "hub",
      label: isVi ? "Tất cả báo cáo (Alle rapporter)" : "Alle rapporter",
      icon: Layers,
    },
    {
      id: "resultat",
      label: isVi ? "KQKD (Resultat)" : "Resultatregnskap",
      icon: TrendingUp,
    },
    {
      id: "balanse",
      label: isVi ? "Bảng cân đối (Balanse)" : "Balanserapport",
      icon: Scale,
    },
    {
      id: "saldobalanse",
      label: "Saldobalanse",
      icon: FileSpreadsheet,
    },
    {
      id: "hovedbok",
      label: isVi ? "Sổ cái (Hovedbok)" : "Hovedbok",
      icon: BookOpen,
    },
    { id: "bilagsjournal", label: "Bilagsjournal", icon: FileText },
    {
      id: "kundereskontro",
      label: "Kundereskontro",
      icon: Users,
    },
    {
      id: "leverandorreskontro",
      label: "Leverandørreskontro",
      icon: Truck,
    },
    {
      id: "fakturajournal",
      label: "Fakturajournal",
      icon: FileText,
    },
    {
      id: "kjopsoversikt",
      label: "Kjøpsoversikt",
      icon: Wallet,
    },
    {
      id: "mva",
      label: "MVA-spesifikasjon",
      icon: PieChart,
    },
  ];

  const filteredSaldoRows = useMemo(() => {
    const rows = saldo?.rows || [];
    return rows.filter((r) => {
      if (
        selectedClass !== "all" &&
        !String(r.accountCode).startsWith(selectedClass)
      ) {
        return false;
      }
      if (searchQuery.trim()) {
        const q = searchQuery.toLowerCase();
        return (
          String(r.accountCode).toLowerCase().includes(q) ||
          String(r.accountName).toLowerCase().includes(q)
        );
      }
      return true;
    });
  }, [saldo, selectedClass, searchQuery]);

  const filteredHovedbokAccounts = useMemo(() => {
    const list = hovedbok?.accounts || [];
    return list.filter((acc) => {
      if (
        selectedAccountCode &&
        selectedAccountCode !== "ALL" &&
        acc.accountCode !== selectedAccountCode
      ) {
        return false;
      }
      if (searchQuery.trim()) {
        const q = searchQuery.toLowerCase();
        const matchHeader =
          acc.accountCode.toLowerCase().includes(q) ||
          acc.accountName.toLowerCase().includes(q);
        const matchLine = acc.lines?.some(
          (l) =>
            String(l.memo || "").toLowerCase().includes(q) ||
            String(l.reference || "").toLowerCase().includes(q) ||
            String(l.voucherNumber || "").includes(q)
        );
        return matchHeader || matchLine;
      }
      return true;
    });
  }, [hovedbok, selectedAccountCode, searchQuery]);

  return (
    <div className="space-y-6">
      {/* Top Header */}
      <div className="rounded-2xl border border-slate-200 bg-surface p-6 shadow-sm">
        <div className="flex flex-wrap items-center justify-between gap-4">
          <div className="flex items-center gap-3.5">
            <div className="flex h-12 w-12 items-center justify-center rounded-xl border border-emerald-600/30 bg-emerald-50 text-emerald-600">
              <FileSpreadsheet size={24} />
            </div>
            <div>
              <div className="flex items-center gap-2.5">
                <h1 className="text-xl font-bold tracking-tight text-slate-900">
                  {isVi
                    ? "Báo cáo & Sổ sách kế toán (Alle rapporter)"
                    : "Alle rapporter & Regnskapsoversikt"}
                </h1>
                <span className="rounded-full border border-emerald-600/30 bg-emerald-50 px-2.5 py-0.5 text-[12px] font-semibold text-emerald-700">
                  Mini Regnskap
                </span>
              </div>
              <p className="mt-1 text-[13px] text-slate-600">
                {companyName} {orgNumber ? `· Org.nr ${orgNumber}` : ""} ·{" "}
                {isVi
                  ? "Bấm vào bất kỳ tài khoản nào để tra cứu chi tiết Sổ cái (Hovedbok) & Chứng từ gốc."
                  : "Bokførte rapporter, bilag og arkiv. Klikk på en konto for å åpne Hovedbok."}
              </p>
            </div>
          </div>

          {/* Year & Action Controls */}
          <div className="flex flex-wrap items-center gap-2.5">
            <div className="flex items-center gap-2 rounded-xl border border-slate-200 bg-slate-50 px-3 py-2">
              <Calendar size={15} className="text-slate-500" />
              <span className="text-xs font-medium text-slate-600">
                {isVi ? "Năm:" : "Regnskapsår:"}
              </span>
              <select
                value={selectedYear}
                onChange={(e) => setSelectedYear(Number(e.target.value))}
                className="bg-transparent text-xs font-bold text-slate-900 focus:outline-none"
              >
                {availableYears.map((y) => (
                  <option key={y} value={y}>
                    {y}
                  </option>
                ))}
              </select>
            </div>

            <button
              type="button"
              onClick={() => loadReports(selectedYear)}
              disabled={busy}
              className="inline-flex items-center gap-1.5 rounded-xl border border-slate-200 bg-slate-100 px-3.5 py-2 text-xs font-semibold text-slate-800 hover:bg-slate-200 transition-colors"
            >
              <RefreshCw
                size={14}
                className={busy ? "animate-spin text-emerald-600" : ""}
              />
              {isVi ? "Làm mới" : "Oppdater"}
            </button>

          </div>
        </div>

        {/* Navigation Sub-tabs */}
        <div className="mt-5 flex flex-wrap gap-1.5 border-t border-slate-200 pt-4">
          {navTabs.map((tab) => {
            const Icon = tab.icon;
            const active = activeTab === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => setActiveTab(tab.id)}
                className={`inline-flex items-center gap-2 rounded-xl px-3.5 py-2 text-xs font-semibold transition-all ${
                  active
                    ? "bg-blue-600 text-white shadow-sm"
                    : "border border-slate-200 bg-slate-100 text-slate-800 hover:border-slate-400"
                }`}
              >
                <Icon size={14} />
                {tab.label}
              </button>
            );
          })}
        </div>
      </div>

      {error && (
        <div className="rounded-xl border border-rose-600/30 bg-rose-50 p-4 text-sm text-rose-700 flex items-center gap-3">
          <AlertTriangle size={18} className="text-rose-600 shrink-0" />
          <span>{error}</span>
        </div>
      )}

      {saftNotice && (
        <div className="rounded-xl border border-emerald-600/30 bg-emerald-50 p-4 text-sm text-emerald-800 flex items-center justify-between gap-3">
          <div className="flex items-center gap-2.5">
            <CheckCircle2 size={18} className="text-emerald-600 shrink-0" />
            <span>{saftNotice}</span>
          </div>
          <button
            type="button"
            onClick={() => setSaftNotice("")}
            className="text-xs font-semibold text-emerald-700 hover:underline"
          >
            Lukk
          </button>
        </div>
      )}

      {/* KPI Summary Strip */}
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <div
          onClick={() => setActiveTab("resultat")}
          className="cursor-pointer rounded-2xl border border-slate-200 bg-surface p-5 hover:border-emerald-600 transition-all"
        >
          <div className="flex items-center justify-between text-xs font-medium text-slate-600">
            <span>
              {isVi ? "Doanh thu (Driftsinntekter)" : "Driftsinntekter"}
            </span>
            <TrendingUp size={16} className="text-emerald-600" />
          </div>
          <div className="mt-2 text-xl font-bold font-mono text-emerald-600 tabular-nums">
            {resultat
              ? formatMoney(resultat.driftsinntekter?.totalOre || 0)
              : formatKr(financialData.income)}
          </div>
          <div className="mt-1 text-[12px] text-slate-500 flex items-center gap-1">
            <span>
              {isVi ? "Xem chi tiết KQKD" : "Åpne Resultatregnskap"}
            </span>
            <ChevronRight size={12} />
          </div>
        </div>

        <div
          onClick={() => setActiveTab("resultat")}
          className="cursor-pointer rounded-2xl border border-slate-200 bg-surface p-5 hover:border-amber-600 transition-all"
        >
          <div className="flex items-center justify-between text-xs font-medium text-slate-600">
            <span>
              {isVi ? "Tổng chi phí (Driftskostnader)" : "Sum driftskostnader"}
            </span>
            <Wallet size={16} className="text-amber-600" />
          </div>
          <div className="mt-2 text-xl font-bold font-mono text-slate-900 tabular-nums">
            {resultat
              ? formatMoney(resultat.sumDriftskostnaderOre || 0)
              : formatKr(financialData.expenses)}
          </div>
          <div className="mt-1 text-[12px] text-slate-500 flex items-center gap-1">
            <span>Varekostnad, lønn og drift</span>
            <ChevronRight size={12} />
          </div>
        </div>

        <div
          onClick={() => setActiveTab("resultat")}
          className="cursor-pointer rounded-2xl border border-slate-200 bg-surface p-5 hover:border-blue-600 transition-all"
        >
          <div className="flex items-center justify-between text-xs font-medium text-slate-600">
            <span>
              {isVi
                ? "Lợi nhuận ròng (Årsresultat)"
                : "Driftsresultat / Årsresultat"}
            </span>
            <Scale size={16} className="text-blue-600" />
          </div>
          <div className="mt-2 text-xl font-bold font-mono text-slate-900 tabular-nums">
            {resultat
              ? formatMoney(resultat.aarsresultatOre || 0)
              : formatKr(financialData.result)}
          </div>
          <div className="mt-1 text-[12px] text-slate-500 flex items-center gap-1">
            <span>Resultat for {selectedYear}</span>
            <ChevronRight size={12} />
          </div>
        </div>

        <div
          onClick={() => setActiveTab("balanse")}
          className="cursor-pointer rounded-2xl border border-slate-200 bg-surface p-5 hover:border-blue-600 transition-all"
        >
          <div className="flex items-center justify-between text-xs font-medium text-slate-600">
            <span>
              {isVi
                ? "Tổng tài sản (Sum eiendeler)"
                : "Sum eiendeler (Balanse)"}
            </span>
            <Building2 size={16} className="text-blue-600" />
          </div>
          <div className="mt-2 text-xl font-bold font-mono text-blue-600 tabular-nums">
            {balanse ? formatMoney(balanse.sumEiendelerOre || 0) : "—"}
          </div>
          <div className="mt-1 text-[12px] text-emerald-600 flex items-center gap-1">
            <CheckCircle2 size={12} />
            <span>
              {reportData?.balanseBalanced !== false
                ? isVi
                  ? "Cân đối kế toán khớp"
                  : "Balanse avstemt"
                : "Ubalanse"}
            </span>
          </div>
        </div>
      </div>

      {/* TAB 1: ALLE RAPPORTER HUB */}
      {activeTab === "hub" && (
        <div className="grid gap-6 lg:grid-cols-2">
          {/* Regnskap */}
          <div className="rounded-2xl border border-slate-200 bg-surface p-6 space-y-4">
            <div className="flex items-center justify-between border-b border-slate-200 pb-3">
              <div>
                <h2 className="text-base font-bold text-slate-900">
                  {isVi
                    ? "1. Báo cáo Kế toán chính (Regnskap)"
                    : "Regnskap og Bokføring"}
                </h2>
                <p className="text-xs text-slate-600">
                  {isVi
                    ? "Các báo cáo tài chính bắt buộc theo Luật kế toán Na Uy (Bokføringsloven)"
                    : "Bokførte regnskapsrapporter med direkte nedbryting til bilag"}
                </p>
              </div>
              <BookOpen size={20} className="text-emerald-600" />
            </div>

            <div className="grid gap-3">
              {[
                {
                  id: "resultat",
                  title: "Resultatregnskap",
                  sub: isVi
                    ? "Doanh thu, giá vốn, chi phí lương, chi phí vận hành và lãi/lỗ trong kỳ."
                    : "Oversikt over driftsinntekter, varekostnad, lønn, driftskostnader og årsresultat.",
                  badge: resultat
                    ? formatMoney(resultat.aarsresultatOre)
                    : formatKr(financialData.result),
                },
                {
                  id: "balanse",
                  title: "Balanserapport",
                  sub: isVi
                    ? "Tài sản cố định, tài sản lưu động, vốn chủ sở hữu và nợ phải trả."
                    : "Viser selskapets finansielle stilling: eiendeler, egenkapital og gjeld.",
                  badge: balanse
                    ? formatMoney(balanse.sumEiendelerOre)
                    : "Balanse",
                },
                {
                  id: "saldobalanse",
                  title: "Saldobalanse",
                  sub: isVi
                    ? "Số dư đầu kỳ (IB), phát sinh Nợ/Có và số dư cuối kỳ (UB) cho từng tài khoản."
                    : "Alle aktive regnskapskontoer med inngående saldo, debet/kredit og utgående saldo.",
                  badge: `${saldo?.rows?.length || 0} kontoer`,
                },
                {
                  id: "hovedbok",
                  title: "Hovedbok",
                  sub: isVi
                    ? "Sổ cái chi tiết toàn bộ bút toán định khoản theo từng tài khoản và số chứng từ."
                    : "Komplett, kontospesifisert transaksjonslogg med løpende saldo og bilagssporing.",
                  badge: `${hovedbok?.accounts?.length || 0} kontoer`,
                },
                {
                  id: "bilagsjournal",
                  title: "Bilagsjournal",
                  sub: "Alle bokførte bilag med kontoposteringer og bilagsnummer i valgt år.",
                  badge: `${bilagsjournal.length} bilag`,
                },
              ].map((item) => (
                <button
                  key={item.id}
                  type="button"
                  onClick={() => setActiveTab(item.id)}
                  className="group flex w-full items-center justify-between gap-4 rounded-xl border border-slate-200 bg-slate-50 p-4 text-left hover:border-blue-600 hover:bg-slate-100 transition-all"
                >
                  <div className="space-y-1">
                    <span className="text-sm font-bold text-slate-900 group-hover:text-blue-600">
                      {item.title}
                    </span>
                    <p className="text-xs text-slate-600 leading-relaxed">
                      {item.sub}
                    </p>
                  </div>
                  <div className="flex items-center gap-2 shrink-0">
                    <span className="rounded-lg border border-slate-200 bg-surface px-2.5 py-1 text-xs font-mono font-semibold text-emerald-600">
                      {item.badge}
                    </span>
                    <ChevronRight
                      size={16}
                      className="text-slate-500 group-hover:text-slate-900"
                    />
                  </div>
                </button>
              ))}
            </div>
          </div>

          {/* Reskontro, Kjøp & Salg */}
          <div className="rounded-2xl border border-slate-200 bg-surface p-6 space-y-4">
            <div className="flex items-center justify-between border-b border-slate-200 pb-3">
              <div>
                <h2 className="text-base font-bold text-slate-900">
                  {isVi
                    ? "2. Công nợ, Mua hàng & Bán hàng (Reskontro)"
                    : "Reskontro, Salg og Kjøp"}
                </h2>
                <p className="text-xs text-slate-600">
                  {isVi
                    ? "Theo dõi hóa đơn chưa thanh toán, công nợ khách hàng và nhà cung cấp"
                    : "Åpne poster for kunder og leverandører, fakturajournal og kjøpsoversikt"}
                </p>
              </div>
              <Users size={20} className="text-blue-600" />
            </div>

            <div className="grid gap-3">
              {[
                {
                  id: "kundereskontro",
                  title: "Kundereskontro (Åpne poster kunder)",
                  sub: isVi
                    ? "Danh sách khách hàng còn nợ tiền hóa đơn (Tài khoản 1500)."
                    : "Utestående kundefordringer (konto 1500) med forfallsdato og restbeløp.",
                  badge: `${computedFallback.openCustomerTx.length} åpne`,
                },
                {
                  id: "leverandorreskontro",
                  title: "Leverandørreskontro (Åpne poster leverandører)",
                  sub: isVi
                    ? "Danh sách hóa đơn nhà cung cấp chưa thanh toán (Tài khoản 2400)."
                    : "Ubetalte leverandørfakturaer og gjeld (konto 2400) per leverandør.",
                  badge: `${computedFallback.openSupplierTx.length} åpne`,
                },
                {
                  id: "fakturajournal",
                  title: "Fakturajournal & Salgsoversikt",
                  sub: isVi
                    ? "Nhật ký toàn bộ hóa đơn bán hàng đã phát hành trong năm."
                    : "Kronologisk journal over utstedte salgsfakturaer og kreditnotaer.",
                  badge: `${computedFallback.salesTx.length} salgsbilag`,
                },
                {
                  id: "kjopsoversikt",
                  title: "Kjøpsoversikt (Bilagsjournal kjøp)",
                  sub: isVi
                    ? "Toàn bộ chứng từ mua hàng, chi phí và hóa đơn đầu vào."
                    : "Komplett liste over registrerte kjøp, kvitteringer og leverandørfakturaer.",
                  badge: `${computedFallback.purchaseTx.length} kjøpsbilag`,
                },
              ].map((item) => (
                <button
                  key={item.id}
                  type="button"
                  onClick={() => setActiveTab(item.id)}
                  className="group flex w-full items-center justify-between gap-4 rounded-xl border border-slate-200 bg-slate-50 p-4 text-left hover:border-blue-600 hover:bg-slate-100 transition-all"
                >
                  <div className="space-y-1">
                    <span className="text-sm font-bold text-slate-900 group-hover:text-blue-600">
                      {item.title}
                    </span>
                    <p className="text-xs text-slate-600 leading-relaxed">
                      {item.sub}
                    </p>
                  </div>
                  <div className="flex items-center gap-2 shrink-0">
                    <span className="rounded-lg border border-slate-200 bg-surface px-2.5 py-1 text-xs font-mono font-semibold text-blue-600">
                      {item.badge}
                    </span>
                    <ChevronRight
                      size={16}
                      className="text-slate-500 group-hover:text-slate-900"
                    />
                  </div>
                </button>
              ))}
            </div>
          </div>

          {/* MVA, Skatt & Eksport */}
          <div className="rounded-2xl border border-slate-200 bg-surface p-6 space-y-4 lg:col-span-2">
            <div className="flex items-center justify-between border-b border-slate-200 pb-3">
              <div>
                <h2 className="text-base font-bold text-slate-900">
                  {isVi
                    ? "3. Thuế GTGT (MVA), Kiểm toán & Xuất dữ liệu (SAF-T)"
                    : "Offentlige oppgaver, MVA og Revisor-eksport (SAF-T)"}
                </h2>
                <p className="text-xs text-slate-600">
                  {isVi
                    ? "Báo cáo thuế MVA theo kỳ 2 tháng và xuất file chuẩn Skatteetaten"
                    : "Grunnlag for mva-melding og eksport av SAF-T Regnskap XML for Skatteetaten / revisor"}
                </p>
              </div>
              <PieChart size={20} className="text-blue-600" />
            </div>

            <div className="grid gap-3 sm:grid-cols-3">
              <button
                type="button"
                onClick={() => setActiveTab("mva")}
                className="group flex flex-col justify-between rounded-xl border border-slate-200 bg-slate-50 p-4 text-left hover:border-blue-600 hover:bg-slate-100 transition-all"
              >
                <div>
                  <span className="text-sm font-bold text-slate-900 group-hover:text-blue-600">
                    MVA-spesifikasjon
                  </span>
                  <p className="mt-1 text-xs text-slate-600">
                    Spesifikasjon av utgående og inngående merverdiavgift per
                    termin.
                  </p>
                </div>
                <div className="mt-3 flex items-center justify-between text-xs font-semibold text-blue-600">
                  <span>Åpne MVA-rapport</span>
                  <ChevronRight size={14} />
                </div>
              </button>

              <button
                type="button"
                onClick={handleExportSAFT}
                className="group flex flex-col justify-between rounded-xl border border-slate-200 bg-slate-50 p-4 text-left hover:border-emerald-600 hover:bg-slate-100 transition-all"
              >
                <div>
                  <span className="text-sm font-bold text-slate-900 group-hover:text-emerald-600">
                    SAF-T Regnskap (XML)
                  </span>
                  <p className="mt-1 text-xs text-slate-600">
                    {`Standard Audit File - Tax (versjon 1.40) for bokettersyn og revisor (${selectedYear}).`}
                  </p>
                </div>
                <div className="mt-3 flex items-center justify-between text-xs font-semibold text-emerald-600">
                  <span>Last ned XML</span>
                  <Download size={14} />
                </div>
              </button>

              <button
                type="button"
                onClick={() => onNavigate?.("export")}
                className="group flex flex-col justify-between rounded-xl border border-slate-200 bg-slate-50 p-4 text-left hover:border-blue-600 hover:bg-slate-100 transition-all"
              >
                <div>
                  <span className="text-sm font-bold text-slate-900 group-hover:text-blue-600">
                    Regnskapsarkiv og dokumenter
                  </span>
                  <p className="mt-1 text-xs text-slate-600">
                    Sikkerhetskopi, faktura-PDF-er, bilag og originale kildearkiver.
                  </p>
                </div>
                <div className="mt-3 flex items-center justify-between text-xs font-semibold text-blue-600">
                  <span>Åpne arkiv</span>
                  <Download size={14} />
                </div>
              </button>
            </div>
          </div>
        </div>
      )}

      {/* TAB 2: RESULTATREGNSKAP */}
      {activeTab === "resultat" && (
        <div className="rounded-2xl border border-slate-200 bg-surface overflow-hidden shadow-sm">
          <div className="border-b border-slate-200 bg-slate-100 p-5 flex flex-wrap items-center justify-between gap-4">
            <div>
              <h2 className="text-lg font-bold text-slate-900">
                Resultatregnskap {selectedYear}
              </h2>
              <p className="text-xs text-slate-600">
                Klikk på en regnskapskonto for å se alle underliggende bilag i
                Hovedbok.
              </p>
            </div>
            <button
              type="button"
              onClick={() => handleExportCurrentCSV()}
              disabled={exportBusy}
              className="inline-flex items-center gap-1.5 rounded-xl bg-blue-600 px-3.5 py-2 text-xs font-semibold text-white hover:bg-blue-700"
            >
              <Download size={14} />
              Last ned CSV
            </button>
          </div>

          {!resultat ? (
            <div className="p-8 text-center text-sm text-slate-500">
              {busy
                ? "Laster resultatregnskap..."
                : "Ingen bokførte resultatposter funnet for valgt år."}
            </div>
          ) : (
            <div className="p-6 space-y-5">
              {[
                {
                  key: "driftsinntekter",
                  label: "Driftsinntekter (Klasse 3)",
                  data: resultat.driftsinntekter,
                  positiveColor: "text-emerald-600",
                },
                {
                  key: "varekostnad",
                  label: "Varekostnad (Klasse 4)",
                  data: resultat.varekostnad,
                  positiveColor: "text-slate-900",
                },
                {
                  key: "lonnskostnad",
                  label: "Lønnskostnad (Klasse 5)",
                  data: resultat.lonnskostnad,
                  positiveColor: "text-slate-900",
                },
                {
                  key: "andreDriftskostnader",
                  label: "Andre driftskostnader (Klasse 6–7)",
                  data: resultat.andreDriftskostnader,
                  positiveColor: "text-slate-900",
                },
              ].map((sec) => {
                const isOpen = expandedSections[sec.key] !== false;
                const rows = sec.data?.rows || [];
                return (
                  <div
                    key={sec.key}
                    className="rounded-xl border border-slate-200 bg-slate-50 overflow-hidden"
                  >
                    <button
                      type="button"
                      onClick={() => toggleSection(sec.key)}
                      className="flex w-full items-center justify-between bg-slate-100 px-4 py-3 text-left font-bold text-slate-900 hover:bg-slate-200/70"
                    >
                      <div className="flex items-center gap-2 text-sm">
                        {isOpen ? (
                          <ChevronDown size={16} />
                        ) : (
                          <ChevronRight size={16} />
                        )}
                        <span>{sec.label}</span>
                        <span className="rounded-md border border-slate-200 bg-surface px-2 py-0.5 text-[12px] font-medium text-slate-700">
                          {rows.length} kontoer
                        </span>
                      </div>
                      <span
                        className={`font-mono text-sm tabular-nums ${sec.positiveColor}`}
                      >
                        {formatMoney(sec.data?.totalOre || 0)}
                      </span>
                    </button>

                    {isOpen && (
                      <div className="divide-y divide-slate-200">
                        {rows.length === 0 ? (
                          <div className="px-4 py-3 text-xs text-slate-500">
                            Ingen posteringer i denne gruppen.
                          </div>
                        ) : (
                          rows.map((r) => (
                            <div
                              key={r.accountCode}
                              onClick={() => drilldownToAccount(r.accountCode)}
                              className="flex cursor-pointer items-center justify-between px-4 py-2.5 text-xs hover:bg-slate-100 transition-colors"
                            >
                              <div className="flex items-center gap-3">
                                <span className="font-mono font-bold text-blue-600">
                                  {r.accountCode}
                                </span>
                                <span className="text-slate-900 font-medium">
                                  {r.accountName}
                                </span>
                              </div>
                              <div className="flex items-center gap-3">
                                <span className="font-mono text-slate-900 tabular-nums">
                                  {formatMoney(Math.abs(r.nettoBevegelseOre))}
                                </span>
                                <ChevronRight
                                  size={14}
                                  className="text-slate-500"
                                />
                              </div>
                            </div>
                          ))
                        )}
                      </div>
                    )}
                  </div>
                );
              })}

              {/* Driftsresultat Banner */}
              <div className="flex items-center justify-between rounded-xl border border-emerald-600/30 bg-emerald-50 px-5 py-4">
                <div>
                  <div className="text-sm font-bold text-slate-900">
                    Driftsresultat (EBIT)
                  </div>
                  <div className="text-xs text-slate-600">
                    Driftsinntekter fratrukket totale driftskostnader (
                    {formatMoney(resultat.sumDriftskostnaderOre)})
                  </div>
                </div>
                <div className="font-mono text-lg font-bold text-emerald-700 tabular-nums">
                  {formatMoney(resultat.driftsresultatOre)}
                </div>
              </div>

              {/* Finansposter */}
              <div className="grid gap-4 md:grid-cols-2">
                {[
                  {
                    key: "finansinntekter",
                    label: "Finansinntekter (80xx)",
                    data: resultat.finansinntekter,
                  },
                  {
                    key: "finanskostnader",
                    label: "Finanskostnader (81xx)",
                    data: resultat.finanskostnader,
                  },
                  {
                    key: "skattekostnad",
                    label: "Skattekostnad (83xx)",
                    data: resultat.skattekostnad,
                  },
                  {
                    key: "ovrigeResultatposter",
                    label: "Øvrige resultat- og disponeringskontoer",
                    data: resultat.ovrigeResultatposter,
                  },
                ].map((sec) => (
                  <div
                    key={sec.key}
                    className="rounded-xl border border-slate-200 bg-slate-50 p-4"
                  >
                    <div className="flex items-center justify-between border-b border-slate-200 pb-2 text-xs font-bold text-slate-900">
                      <span>{sec.label}</span>
                      <span className="font-mono">
                        {formatMoney(sec.data?.totalOre || 0)}
                      </span>
                    </div>
                    <div className="mt-2 space-y-1.5">
                      {(sec.data?.rows || []).map((r) => (
                        <div
                          key={r.accountCode}
                          onClick={() => drilldownToAccount(r.accountCode)}
                          className="flex cursor-pointer items-center justify-between rounded px-2 py-1 text-xs hover:bg-slate-100"
                        >
                          <span className="text-slate-700">
                            <strong className="font-mono text-blue-600">
                              {r.accountCode}
                            </strong>{" "}
                            · {r.accountName}
                          </span>
                          <span className="font-mono text-slate-900">
                            {formatMoney(Math.abs(r.nettoBevegelseOre))}
                          </span>
                        </div>
                      ))}
                    </div>
                  </div>
                ))}
              </div>

              {/* Årsresultat Banner */}
              <div className="flex items-center justify-between rounded-xl border border-blue-600/30 bg-blue-50 px-5 py-4">
                <div>
                  <div className="text-base font-bold text-slate-900">
                    Årsresultat {selectedYear}
                  </div>
                  <div className="text-xs text-slate-600">
                    Ordinært resultat før/etter skatt overført til egenkapital
                  </div>
                </div>
                <div className="font-mono text-xl font-bold text-blue-700 tabular-nums">
                  {formatMoney(resultat.aarsresultatOre)}
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB 3: BALANSERAPPORT */}
      {activeTab === "balanse" && (
        <div className="rounded-2xl border border-slate-200 bg-surface overflow-hidden shadow-sm">
          <div className="border-b border-slate-200 bg-slate-100 p-5 flex flex-wrap items-center justify-between gap-4">
            <div>
              <h2 className="text-lg font-bold text-slate-900">
                Balanserapport per 31.12.{selectedYear}
              </h2>
              <p className="text-xs text-slate-600">
                Eiendeler (Klasse 1) avstemt mot Egenkapital og Gjeld (Klasse
                2). Klikk på en konto for å se Hovedbok.
              </p>
            </div>
            <div className="flex items-center gap-2.5">
              {balanse && (
                <span
                  className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold ${
                    reportData?.balanseBalanced
                      ? "bg-emerald-50 text-emerald-700 border border-emerald-600/30"
                      : "bg-rose-50 text-rose-700 border border-rose-600/30"
                  }`}
                >
                  {reportData?.balanseBalanced ? (
                    <CheckCircle2 size={14} />
                  ) : (
                    <AlertTriangle size={14} />
                  )}
                  {reportData?.balanseBalanced
                    ? "Balansert (Eiendeler = EK + Gjeld)"
                    : "Differanse i balanse"}
                </span>
              )}
              <button
                type="button"
                onClick={() => handleExportCurrentCSV()}
                disabled={exportBusy}
                className="inline-flex items-center gap-1.5 rounded-xl bg-blue-600 px-3.5 py-2 text-xs font-semibold text-white hover:bg-blue-700"
              >
                <Download size={14} />
                Last ned CSV
              </button>
            </div>
          </div>

          {!balanse ? (
            <div className="p-8 text-center text-sm text-slate-500">
              Ingen balanseposter funnet for {selectedYear}.
            </div>
          ) : (
            <div className="grid gap-6 p-6 lg:grid-cols-2">
              {/* EIENDELER */}
              <div className="space-y-4 rounded-xl border border-slate-200 bg-slate-50 p-5">
                <div className="flex items-center justify-between border-b border-slate-200 pb-3">
                  <h3 className="text-base font-bold text-emerald-600">
                    EIENDELER (Klasse 1)
                  </h3>
                  <span className="font-mono text-sm font-bold text-slate-900">
                    {formatMoney(balanse.sumEiendelerOre)}
                  </span>
                </div>

                {[
                  {
                    title: "Anleggsmidler (1000–1399)",
                    grp: balanse.anleggsmidler,
                  },
                  {
                    title: "Omløpsmidler & Bankinnskudd (1400–1999)",
                    grp: balanse.omlopsmidler,
                  },
                ].map((section) => (
                  <div key={section.title} className="space-y-2">
                    <div className="flex justify-between text-xs font-bold uppercase tracking-wider text-slate-600">
                      <span>{section.title}</span>
                      <span className="font-mono text-slate-900">
                        {formatMoney(section.grp?.totalOre || 0)}
                      </span>
                    </div>
                    <div className="divide-y divide-slate-200 rounded-lg border border-slate-200 bg-surface">
                      {(section.grp?.rows || []).length === 0 ? (
                        <div className="p-3 text-xs text-slate-500">
                          Ingen aktive kontoer
                        </div>
                      ) : (
                        section.grp.rows.map((r) => (
                          <div
                            key={r.accountCode}
                            onClick={() => drilldownToAccount(r.accountCode)}
                            className="flex cursor-pointer items-center justify-between px-3 py-2 text-xs hover:bg-slate-100"
                          >
                            <span>
                              <strong className="font-mono text-blue-600">
                                {r.accountCode}
                              </strong>{" "}
                              ·{" "}
                              <span className="text-slate-900">
                                {r.accountName}
                              </span>
                            </span>
                            <span className="font-mono text-slate-900 tabular-nums">
                              {formatMoney(r.utgaendeBalanseOre)}
                            </span>
                          </div>
                        ))
                      )}
                    </div>
                  </div>
                ))}

                <div className="flex items-center justify-between border-t border-slate-200 pt-3 text-sm font-bold text-slate-900">
                  <span>SUM EIENDELER</span>
                  <span className="font-mono text-emerald-600">
                    {formatMoney(balanse.sumEiendelerOre)}
                  </span>
                </div>
              </div>

              {/* EGENKAPITAL OG GJELD */}
              <div className="space-y-4 rounded-xl border border-slate-200 bg-slate-50 p-5">
                <div className="flex items-center justify-between border-b border-slate-200 pb-3">
                  <h3 className="text-base font-bold text-blue-600">
                    EGENKAPITAL OG GJELD (Klasse 2)
                  </h3>
                  <span className="font-mono text-sm font-bold text-slate-900">
                    {formatMoney(balanse.sumEgenkapitalGjeldOre)}
                  </span>
                </div>

                {[
                  {
                    title: "Egenkapital (2000–2099)",
                    grp: balanse.egenkapital,
                  },
                  {
                    title: "Langsiktig gjeld (2100–2299)",
                    grp: balanse.langsiktigGjeld,
                  },
                  {
                    title: "Kortsiktig gjeld (2300–2999)",
                    grp: balanse.kortsiktigGjeld,
                  },
                ].map((section) => (
                  <div key={section.title} className="space-y-2">
                    <div className="flex justify-between text-xs font-bold uppercase tracking-wider text-slate-600">
                      <span>{section.title}</span>
                      <span className="font-mono text-slate-900">
                        {formatMoney(section.grp?.totalOre || 0)}
                      </span>
                    </div>
                    <div className="divide-y divide-slate-200 rounded-lg border border-slate-200 bg-surface">
                      {(section.grp?.rows || []).length === 0 ? (
                        <div className="p-3 text-xs text-slate-500">
                          Ingen aktive kontoer
                        </div>
                      ) : (
                        section.grp.rows.map((r) => (
                          <div
                            key={r.accountCode}
                            onClick={() => drilldownToAccount(r.accountCode)}
                            className="flex cursor-pointer items-center justify-between px-3 py-2 text-xs hover:bg-slate-100"
                          >
                            <span>
                              <strong className="font-mono text-blue-600">
                                {r.accountCode}
                              </strong>{" "}
                              ·{" "}
                              <span className="text-slate-900">
                                {r.accountName}
                              </span>
                            </span>
                            <span className="font-mono text-slate-900 tabular-nums">
                              {formatMoney(-r.utgaendeBalanseOre)}
                            </span>
                          </div>
                        ))
                      )}
                    </div>
                  </div>
                ))}

                <div className="flex items-center justify-between rounded-lg border border-blue-600/30 bg-blue-50 px-3 py-2 text-xs">
                  <span className="font-semibold text-slate-900">
                    Udisponert årsresultat {selectedYear} tilført egenkapital
                  </span>
                  <span className="font-mono font-bold text-blue-700">
                    {formatMoney(balanse.aarsresultatTilfortEgenkapitalOre)}
                  </span>
                </div>

                <div className="flex items-center justify-between border-t border-slate-200 pt-3 text-sm font-bold text-slate-900">
                  <span>SUM EGENKAPITAL OG GJELD</span>
                  <span className="font-mono text-blue-600">
                    {formatMoney(balanse.sumEgenkapitalGjeldOre)}
                  </span>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB 4: SALDOBALANSE */}
      {activeTab === "saldobalanse" && (
        <div className="rounded-2xl border border-slate-200 bg-surface overflow-hidden shadow-sm">
          <div className="border-b border-slate-200 bg-slate-100 p-5 space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-4">
              <div>
                <h2 className="text-lg font-bold text-slate-900">
                  Saldobalanse {selectedYear}
                </h2>
                <p className="text-xs text-slate-600">
                  Klikk på en konto for å åpne kontoens transaksjoner i
                  Hovedbok.
                </p>
              </div>
              <div className="flex items-center gap-2">
                {saldo && (
                  <span
                    className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold ${
                      reportData?.saldobalanseBalanced
                        ? "bg-emerald-50 text-emerald-700 border border-emerald-600/30"
                        : "bg-rose-50 text-rose-700 border border-rose-600/30"
                    }`}
                  >
                    {reportData?.saldobalanseBalanced ? (
                      <CheckCircle2 size={14} />
                    ) : (
                      <AlertTriangle size={14} />
                    )}
                    {reportData?.saldobalanseBalanced
                      ? "Debet = Kredit (Balansert)"
                      : "Ubalanse"}
                  </span>
                )}
                <button
                  type="button"
                  onClick={() => handleExportCurrentCSV()}
                  disabled={exportBusy}
                  className="inline-flex items-center gap-1.5 rounded-xl bg-blue-600 px-3.5 py-2 text-xs font-semibold text-white hover:bg-blue-700"
                >
                  <Download size={14} />
                  Last ned CSV
                </button>
              </div>
            </div>

            {/* Search & Class filter */}
            <div className="flex flex-wrap items-center gap-3">
              <div className="relative flex-1 min-w-[240px]">
                <Search
                  size={15}
                  className="absolute left-3.5 top-1/2 -translate-y-1/2 text-slate-500"
                />
                <input
                  type="text"
                  value={searchQuery}
                  onChange={(e) => setSearchQuery(e.target.value)}
                  placeholder="Søk kontokode (f.eks. 1920, 3000, 4000) eller kontonavn..."
                  className="w-full rounded-xl border border-slate-200 bg-surface pl-10 pr-4 py-2 text-xs text-slate-900 placeholder-slate-500 focus:border-blue-600 focus:outline-none"
                />
              </div>
              <div className="flex flex-wrap gap-1">
                {[
                  ["all", "Alle klasser"],
                  ["1", "1 Eiendeler"],
                  ["2", "2 EK & Gjeld"],
                  ["3", "3 Inntekter"],
                  ["4", "4 Varekost"],
                  ["5", "5 Lønn"],
                  ["6", "6–7 Drift"],
                  ["8", "8 Finans"],
                ].map(([code, label]) => (
                  <button
                    key={code}
                    type="button"
                    onClick={() => setSelectedClass(code)}
                    className={`rounded-lg px-2.5 py-1.5 text-xs font-medium transition-colors ${
                      selectedClass === code
                        ? "bg-blue-600 text-white"
                        : "bg-surface text-slate-800 border border-slate-200 hover:border-slate-400"
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>
            </div>
          </div>

          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="border-b border-slate-200 bg-slate-100 text-slate-700 uppercase">
                <tr>
                  <th className="py-3 px-4 whitespace-nowrap">Konto</th>
                  <th className="py-3 px-4">Kontonavn</th>
                  <th className="py-3 px-4 text-right whitespace-nowrap">Inngående (IB)</th>
                  <th className="py-3 px-4 text-right whitespace-nowrap">Debet i perioden</th>
                  <th className="py-3 px-4 text-right whitespace-nowrap">Kredit i perioden</th>
                  <th className="py-3 px-4 text-right whitespace-nowrap">Netto endring</th>
                  <th className="py-3 px-4 text-right whitespace-nowrap">Utgående (UB)</th>
                  <th className="py-3 px-3"></th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-200 text-slate-900">
                {filteredSaldoRows.length === 0 ? (
                  <tr>
                    <td
                      colSpan={8}
                      className="py-8 text-center text-slate-500"
                    >
                      Ingen kontoer med bevegelse samsvarer med søket.
                    </td>
                  </tr>
                ) : (
                  filteredSaldoRows.map((row) => (
                    <tr
                      key={row.accountCode}
                      onClick={() => drilldownToAccount(row.accountCode)}
                      className="cursor-pointer hover:bg-slate-100 transition-colors"
                    >
                      <td className="py-3 px-4 font-mono font-bold text-blue-600 whitespace-nowrap">
                        {row.accountCode}
                      </td>
                      <td className="py-3 px-4 font-medium text-slate-900">
                        {row.accountName}
                      </td>
                      <td className="py-3 px-4 text-right font-mono tabular-nums text-slate-700 whitespace-nowrap">
                        {formatMoney(row.inngaendeBalanseOre)}
                      </td>
                      <td className="py-3 px-4 text-right font-mono tabular-nums text-emerald-600 whitespace-nowrap">
                        {row.debetBevegelseOre > 0
                          ? formatMoney(row.debetBevegelseOre)
                          : "0,00 kr"}
                      </td>
                      <td className="py-3 px-4 text-right font-mono tabular-nums text-amber-600 whitespace-nowrap">
                        {row.kreditBevegelseOre > 0
                          ? formatMoney(row.kreditBevegelseOre)
                          : "0,00 kr"}
                      </td>
                      <td className="py-3 px-4 text-right font-mono tabular-nums text-slate-800 whitespace-nowrap">
                        {formatMoney(row.nettoBevegelseOre)}
                      </td>
                      <td className="py-3 px-4 text-right font-mono font-bold tabular-nums text-slate-900 whitespace-nowrap">
                        {formatMoney(row.utgaendeBalanseOre)}
                      </td>
                      <td className="py-3 px-3 text-right whitespace-nowrap">
                        <ChevronRight
                          size={14}
                          className="text-slate-500 inline"
                        />
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
              {saldo && (
                <tfoot className="border-t-2 border-slate-200 bg-slate-100 font-bold text-slate-900">
                  <tr>
                    <td colSpan={2} className="py-3.5 px-4 whitespace-nowrap">
                      Totalt ({filteredSaldoRows.length} kontoer)
                    </td>
                    <td className="py-3.5 px-4 text-right font-mono tabular-nums whitespace-nowrap">
                      {formatMoney(
                        saldo.totalInngaendeDebetOre -
                          saldo.totalInngaendeKreditOre
                      )}
                    </td>
                    <td className="py-3.5 px-4 text-right font-mono tabular-nums text-emerald-600 whitespace-nowrap">
                      {formatMoney(saldo.totalDebetBevegelseOre)}
                    </td>
                    <td className="py-3.5 px-4 text-right font-mono tabular-nums text-amber-600 whitespace-nowrap">
                      {formatMoney(saldo.totalKreditBevegelseOre)}
                    </td>
                    <td className="py-3.5 px-4 text-right font-mono tabular-nums whitespace-nowrap">
                      {formatMoney(
                        saldo.totalDebetBevegelseOre -
                          saldo.totalKreditBevegelseOre
                      )}
                    </td>
                    <td className="py-3.5 px-4 text-right font-mono tabular-nums whitespace-nowrap">
                      {formatMoney(
                        saldo.totalUtgaendeDebetOre -
                          saldo.totalUtgaendeKreditOre
                      )}
                    </td>
                    <td></td>
                  </tr>
                </tfoot>
              )}
            </table>
          </div>
        </div>
      )}

      {/* TAB 5: HOVEDBOK */}
      {activeTab === "hovedbok" && (
        <div className="rounded-2xl border border-slate-200 bg-surface overflow-hidden shadow-sm">
          <div className="border-b border-slate-200 bg-slate-100 p-5 space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-4">
              <div>
                <h2 className="text-lg font-bold text-slate-900">
                  Hovedbok {selectedYear}
                </h2>
                <p className="text-xs text-slate-600">
                  Fullstendig transaksjonsspesifikasjon per konto. Klikk på en
                  postering for å åpne selve bilaget.
                </p>
              </div>
              <button
                type="button"
                onClick={() => handleExportCurrentCSV()}
                disabled={exportBusy}
                className="inline-flex items-center gap-1.5 rounded-xl bg-blue-600 px-3.5 py-2 text-xs font-semibold text-white hover:bg-blue-700"
              >
                <Download size={14} />
                Last ned CSV
              </button>
            </div>

            <div className="flex flex-wrap items-center gap-3">
              <select
                value={selectedAccountCode || "ALL"}
                onChange={(e) => setSelectedAccountCode(e.target.value)}
                className="rounded-xl border border-slate-200 bg-surface px-3.5 py-2 text-xs font-semibold text-slate-900 focus:border-blue-600 focus:outline-none"
              >
                <option value="ALL">
                  Vis alle aktive kontoer ({hovedbok?.accounts?.length || 0})
                </option>
                {(hovedbok?.accounts || []).map((acc) => (
                  <option key={acc.accountCode} value={acc.accountCode}>
                    {acc.accountCode} – {acc.accountName} (
                    {acc.lines?.length || 0} posteringer)
                  </option>
                ))}
              </select>

              <div className="relative flex-1 min-w-[220px]">
                <Search
                  size={15}
                  className="absolute left-3.5 top-1/2 -translate-y-1/2 text-slate-500"
                />
                <input
                  type="text"
                  value={searchQuery}
                  onChange={(e) => setSearchQuery(e.target.value)}
                  placeholder="Filtrer på bilagsnr, tekst, fakturanr eller konto..."
                  className="w-full rounded-xl border border-slate-200 bg-surface pl-10 pr-4 py-2 text-xs text-slate-900 placeholder-slate-500 focus:border-blue-600 focus:outline-none"
                />
              </div>
            </div>
          </div>

          <div className="p-6 space-y-6">
            {filteredHovedbokAccounts.length === 0 ? (
              <div className="py-8 text-center text-sm text-slate-500">
                Ingen hovedboksposteringer funnet for valgt filter.
              </div>
            ) : (
              filteredHovedbokAccounts.map((acc) => (
                <div
                  key={acc.accountCode}
                  className="rounded-xl border border-slate-200 bg-slate-50 overflow-hidden"
                >
                  <div className="flex flex-wrap items-center justify-between gap-2 bg-slate-100 px-4 py-3 border-b border-slate-200">
                    <div className="flex items-center gap-2.5">
                      <span className="rounded-lg bg-blue-50 border border-blue-600/30 px-2.5 py-1 font-mono text-xs font-bold text-blue-700">
                        {acc.accountCode}
                      </span>
                      <span className="text-sm font-bold text-slate-900">
                        {acc.accountName}
                      </span>
                    </div>
                    <div className="flex items-center gap-4 text-xs font-mono">
                      <span className="text-slate-700">
                        IB:{" "}
                        <strong>{formatMoney(acc.inngaendeBalanseOre)}</strong>
                      </span>
                      <span className="text-emerald-600">
                        UB:{" "}
                        <strong>{formatMoney(acc.utgaendeBalanseOre)}</strong>
                      </span>
                    </div>
                  </div>

                  <div className="overflow-x-auto">
                    <table className="w-full text-left text-xs">
                      <thead className="border-b border-slate-200 bg-surface text-slate-600">
                        <tr>
                          <th className="py-2.5 px-4 whitespace-nowrap">Dato</th>
                          <th className="py-2.5 px-4 whitespace-nowrap">Bilag</th>
                          <th className="py-2.5 px-4 whitespace-nowrap">Kilde</th>
                          <th className="py-2.5 px-4">Beskrivelse / Tekst</th>
                          <th className="py-2.5 px-4 whitespace-nowrap">Referanse</th>
                          <th className="py-2.5 px-4 text-right whitespace-nowrap">Debet</th>
                          <th className="py-2.5 px-4 text-right whitespace-nowrap">Kredit</th>
                          <th className="py-2.5 px-4 text-right whitespace-nowrap">
                            Løpende saldo
                          </th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-200 text-slate-900">
                        <tr className="bg-slate-100/60 text-slate-600 italic">
                          <td className="py-2 px-4 font-mono whitespace-nowrap">
                            {selectedYear}-01-01
                          </td>
                          <td className="py-2 px-4 whitespace-nowrap">—</td>
                          <td className="py-2 px-4 whitespace-nowrap">IB</td>
                          <td className="py-2 px-4" colSpan={4}>
                            Inngående saldo
                          </td>
                          <td className="py-2 px-4 text-right font-mono font-semibold text-slate-800 whitespace-nowrap">
                            {formatMoney(acc.inngaendeBalanseOre)}
                          </td>
                        </tr>
                        {(acc.lines || []).map((line) => (
                          <tr
                            key={
                              line.id ||
                              `${acc.accountCode}-${line.voucherNumber}-${line.date}`
                            }
                            onClick={() => {
                              const found = allTransactions.find(
                                (tItem) => Number(tItem.number) === Number(line.voucherNumber) && String(tItem.date) === String(line.date)
                              );
                              if (found && onOpenTransaction) {
                                onOpenTransaction(found);
                              }
                            }}
                            className="cursor-pointer hover:bg-slate-100 transition-colors"
                          >
                            <td className="py-2.5 px-4 font-mono text-slate-700 whitespace-nowrap">
                              {line.date}
                            </td>
                            <td className="py-2.5 px-4 whitespace-nowrap">
                              <span className="inline-block whitespace-nowrap rounded bg-slate-100 px-2 py-0.5 font-mono font-semibold text-blue-600 border border-slate-200">
                                #{line.voucherNumber}
                              </span>
                            </td>
                            <td className="py-2.5 px-4 text-slate-600 whitespace-nowrap">
                              {line.source}
                            </td>
                            <td className="py-2.5 px-4 font-medium text-slate-900">
                              {line.memo}
                            </td>
                            <td className="py-2.5 px-4 font-mono text-slate-600 whitespace-nowrap">
                              {line.reference || "—"}
                            </td>
                            <td className="py-2.5 px-4 text-right font-mono text-emerald-600 tabular-nums whitespace-nowrap">
                              {line.debetOre > 0
                                ? formatMoney(line.debetOre)
                                : "—"}
                            </td>
                            <td className="py-2.5 px-4 text-right font-mono text-amber-600 tabular-nums whitespace-nowrap">
                              {line.kreditOre > 0
                                ? formatMoney(line.kreditOre)
                                : "—"}
                            </td>
                            <td className="py-2.5 px-4 text-right font-mono font-semibold text-slate-900 tabular-nums whitespace-nowrap">
                              {formatMoney(line.runningBalanceOre)}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              ))
            )}
          </div>
        </div>
      )}

      {activeTab === "bilagsjournal" && (
        <section className="overflow-hidden rounded-2xl border border-slate-200 bg-surface shadow-sm">
          <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200 bg-slate-100 p-5">
            <div>
              <h2 className="text-lg font-bold text-slate-900">Bilagsjournal {selectedYear}</h2>
              <p className="mt-1 text-xs text-slate-600">{bilagsjournal.length} bokførte bilag · debet og kredit per konto</p>
            </div>
            <div className="flex flex-wrap items-center gap-2"><label className="text-xs text-slate-600">{label('Sortering','Sort order','Sắp xếp')} <select aria-label={label('Sortering','Sort order','Sắp xếp')} value={journalSort} onChange={e => changeJournalSort(e.target.value)} className="ml-2 rounded-lg border border-slate-200 bg-surface px-3 py-2 text-slate-800"><option value="newest">{label('Nyeste først','Newest first','Mới nhất trước')}</option><option value="oldest">{label('Eldste først','Oldest first','Cũ nhất trước')}</option></select></label>
            <button type="button" disabled={exportBusy} onClick={() => handleExportCurrentCSV("bilagsjournal")} className="inline-flex items-center gap-1.5 rounded-xl bg-blue-600 px-3.5 py-2 text-xs font-semibold text-white hover:bg-blue-700 disabled:opacity-50">
              <Download size={14} />Last ned CSV
            </button></div>
          </div>
          <div className="border-b border-slate-200 px-5 py-2"><button type="button" onClick={() => changeJournalSort(journalSort === 'newest' ? 'oldest' : 'newest')} className="text-xs font-medium text-slate-600 hover:text-blue-600">{label('Dato','Date','Ngày')} {journalSort === 'newest' ? '↓' : '↑'}</button></div>
          {bilagsjournal.length === 0 ? <p className="p-8 text-center text-sm text-slate-500">Ingen bokførte bilag i valgt år.</p> : (
            <div className="divide-y divide-slate-200">
              {sortJournal(bilagsjournal, journalSort).map((entry) => {
                const transaction = allTransactions.find((tx) => tx.journalID === entry.id || tx.id === entry.id);
                const debitOre = entry.postings.reduce((sum, p) => sum + Math.max(0, Number(p.amountOre) || 0), 0);
                const creditOre = entry.postings.reduce((sum, p) => sum + Math.max(0, -(Number(p.amountOre) || 0)), 0);
                return <details key={entry.id} className="group p-4 open:bg-slate-50 sm:p-5">
                  <summary className="flex cursor-pointer list-none items-center justify-between gap-3 text-sm">
                    <span className="flex min-w-0 flex-1 items-center gap-3"><span className="shrink-0 font-mono font-semibold text-blue-600">#{entry.number}</span><span className="shrink-0 font-mono text-slate-500">{entry.date}</span><span title={entry.memo} className="min-w-0 truncate font-medium text-slate-900">{entry.memo}</span><ChevronDown size={15} className="shrink-0 text-slate-500" /></span>
                    <span className="shrink-0 whitespace-nowrap tabular-nums text-slate-700" title={label("Sum debet (bilaget balanserer mot kredit)", "Total debit (balanced against credit)", "Tổng nợ (cân bằng với có)")}>{formatMoney(debitOre)}{debitOre !== creditOre && <span className="ml-2 text-rose-600">{label("Ubalanse", "Unbalanced", "Không cân bằng")}</span>}</span>
                  </summary>
                  <div className="mt-4 overflow-x-auto rounded-xl border border-slate-200 bg-surface">
                    <table className="w-full text-left text-xs"><thead className="bg-slate-100 text-slate-600"><tr><th className="px-3 py-2">Konto</th><th className="px-3 py-2">Kontonavn</th><th className="px-3 py-2 text-right">Debet</th><th className="px-3 py-2 text-right">Kredit</th></tr></thead><tbody className="divide-y divide-slate-100">{entry.postings.map((posting, index) => <tr key={`${entry.id}-${index}`}><td className="px-3 py-2 font-mono">{posting.account}</td><td className="px-3 py-2">{posting.accountName}</td><td className="px-3 py-2 text-right font-mono">{Number(posting.amountOre) > 0 ? formatMoney(posting.amountOre) : "—"}</td><td className="px-3 py-2 text-right font-mono">{Number(posting.amountOre) < 0 ? formatMoney(-posting.amountOre) : "—"}</td></tr>)}</tbody></table>
                  </div>
                  <p className="mt-3 break-words text-sm text-slate-700">{entry.memo}</p><div className="mt-3 flex flex-wrap items-center gap-4 text-xs text-slate-600"><span>Kilde: {entry.source}</span>{entry.reference && <span>Referanse: {entry.reference}</span>}<span>{entry.attachmentCount} vedlegg</span>{transaction && onOpenTransaction && <button type="button" onClick={() => onOpenTransaction(transaction)} className="font-semibold text-blue-600 hover:underline">Åpne bilag</button>}</div>
                </details>;
              })}
            </div>
          )}
        </section>
      )}

      {/* Åpne poster og salgs-/kjøpsoversikter */}
      {[
        "kundereskontro",
        "leverandorreskontro",
        "fakturajournal",
        "kjopsoversikt",
      ].includes(activeTab) &&
        (() => {
          const isCustomer =
            activeTab === "kundereskontro" || activeTab === "fakturajournal";
          const isOpenOnly =
            activeTab === "kundereskontro" ||
            activeTab === "leverandorreskontro";
          const rows =
            activeTab === "kundereskontro"
              ? computedFallback.openCustomerTx
              : activeTab === "leverandorreskontro"
              ? computedFallback.openSupplierTx
              : activeTab === "fakturajournal"
              ? computedFallback.salesTx
              : computedFallback.purchaseTx;

          const totalNetto = rows.reduce(
            (sum, item) => sum + Number(item._netto ?? item.amount ?? 0),
            0
          );
          const totalMva = rows.reduce(
            (sum, item) => sum + Number(item._mva ?? 0),
            0
          );
          const totalBrutto = rows.reduce(
            (sum, item) => sum + Number(item._brutto ?? item.amount ?? 0),
            0
          );
          const totalOpen = rows.reduce(
            (sum, item) => sum + Number(item._utestaende ?? item.remainingAmount ?? 0),
            0
          );

          return (
            <div className="rounded-2xl border border-slate-200 bg-surface overflow-hidden shadow-sm">
              <div className="border-b border-slate-200 bg-slate-100 p-5 flex flex-wrap items-center justify-between gap-4">
                <div>
                  <h2 className="text-lg font-bold text-slate-900">
                    {activeTab === "kundereskontro"
                      ? "Kundereskontro – Åpne poster kunder (Konto 1500)"
                      : activeTab === "leverandorreskontro"
                      ? "Leverandørreskontro – Åpne poster leverandører (Konto 2400)"
                      : activeTab === "fakturajournal"
                      ? "Fakturajournal & Salgsoversikt"
                      : "Kjøpsoversikt & Leverandørbilag"}
                  </h2>
                  <p className="text-xs text-slate-600">
                    {isOpenOnly
                      ? "Viser kun åpne/ubetalte fakturaer og regninger (ekskl. betalingstransaksjoner og oppgjorte bilag)."
                      : `Oversikt over ${isCustomer ? "salgsfakturaer og kreditnotaer" : "kjøpsbilag"} i ${selectedYear}. Betalingsføringer og utkast vises ikke her; bruk Bilagsjournal for alle bokførte føringer.`}
                  </p>
                </div>
                <div className="flex flex-wrap items-center gap-2.5">
                  <div className="rounded-xl border border-slate-200 bg-surface px-3 py-2 text-xs">
                    <span className="text-slate-600">Antall: </span>
                    <strong className="font-mono text-slate-900">
                      {rows.length} bilag
                    </strong>
                  </div>
                  {!isOpenOnly && (
                    <>
                      <div className="rounded-xl border border-slate-200 bg-surface px-3 py-2 text-xs">
                        <span className="text-slate-600">Netto (Resultat): </span>
                        <strong className="font-mono text-blue-600">
                          {formatKr(totalNetto)}
                        </strong>
                      </div>
                      <div className="rounded-xl border border-slate-200 bg-surface px-3 py-2 text-xs">
                        <span className="text-slate-600">MVA: </span>
                        <strong className="font-mono text-amber-600">
                          {formatKr(totalMva)}
                        </strong>
                      </div>
                    </>
                  )}
                  <div className="rounded-xl border border-slate-200 bg-surface px-3.5 py-2 text-xs">
                    <span className="text-slate-600">
                      {isOpenOnly ? "Totalt utestående: " : "Brutto (inkl. mva): "}
                    </span>
                    <strong className="font-mono text-emerald-600">
                      {formatKr(isOpenOnly ? totalOpen : totalBrutto)}
                    </strong>
                  </div>
                </div>
              </div>

              <div className="overflow-x-auto">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-slate-200 bg-slate-50 text-slate-700 uppercase">
                    <tr>
                      <th className="py-3 px-4 whitespace-nowrap">Dato</th>
                      <th className="py-3 px-4 whitespace-nowrap">Forfall</th>
                      <th className="py-3 px-4 whitespace-nowrap">
                        {isCustomer ? "Kunde" : "Leverandør"}
                      </th>
                      <th className="py-3 px-4">Faktura / Bilagsref</th>
                      <th className="py-3 px-4 whitespace-nowrap">Konto</th>
                      <th className="py-3 px-4 whitespace-nowrap">Status</th>
                      <th className="py-3 px-4 text-right whitespace-nowrap">Netto (ekskl. mva)</th>
                      <th className="py-3 px-4 text-right whitespace-nowrap">MVA</th>
                      <th className="py-3 px-4 text-right whitespace-nowrap">Brutto (inkl. mva)</th>
                      {isOpenOnly && (
                        <th className="py-3 px-4 text-right whitespace-nowrap">Rest å betale</th>
                      )}
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-200 text-slate-900">
                    {rows.length === 0 ? (
                      <tr>
                        <td
                          colSpan={isOpenOnly ? 10 : 9}
                          className="py-8 text-center text-slate-500"
                        >
                          {isOpenOnly
                            ? "Ingen åpne utestående poster — alt er oppgjort!"
                            : "Ingen posteringer funnet for valgt periode."}
                        </td>
                      </tr>
                    ) : (
                      rows.map((tx, idx) => (
                        <tr
                          key={tx.id || idx}
                          onClick={() => !tx.isMigrated && !tx.summaryOnly && onOpenTransaction?.(tx)}
                          className={tx.isMigrated || tx.summaryOnly ? "" : "cursor-pointer hover:bg-slate-100 transition-colors"}
                        >
                          <td className="py-3 px-4 font-mono text-slate-700 whitespace-nowrap">
                            {tx.date || "—"}
                          </td>
                          <td className="py-3 px-4 font-mono text-slate-700 whitespace-nowrap">
                            {tx.dueDate || "—"}
                          </td>
                          <td className="py-3 px-4 font-semibold text-slate-900 whitespace-nowrap">
                            {tx.name || tx.partnerName || "—"}
                          </td>
                          <td className="py-3 px-4 font-mono text-blue-600">
                            {tx.reference || tx.invoiceNumber || "—"}
                          </td>
                          <td className="py-3 px-4 font-mono text-slate-700 whitespace-nowrap">
                            {tx.account || (isCustomer ? "1500" : "2400")}
                          </td>
                          <td className="py-3 px-4 whitespace-nowrap">
                            <span
                              className={`inline-block whitespace-nowrap rounded-md px-2.5 py-0.5 text-[12px] font-semibold ${
                                tx.status === "paid" ||
                                tx.status === "completed"
                                  ? "bg-emerald-50 text-emerald-700 border border-emerald-600/30"
                                  : tx.status === "credited"
                                  ? "bg-slate-100 text-slate-700 border border-slate-300"
                                  : "bg-amber-50 text-amber-700 border border-amber-600/30"
                              }`}
                            >
                              {tx.status === "paid" || tx.status === "completed"
                                ? "Betalt"
                                : tx.status === "credited"
                                ? "Kreditert"
                                : "Åpen post"}
                            </span>
                          </td>
                          <td className="py-3 px-4 text-right font-mono text-slate-700 tabular-nums whitespace-nowrap">
                            {tx.summaryOnly ? "—" : formatKr(tx._netto ?? tx.amount ?? 0)}
                          </td>
                          <td className="py-3 px-4 text-right font-mono text-slate-600 tabular-nums whitespace-nowrap">
                            {tx.summaryOnly ? "—" : formatKr(tx._mva ?? 0)}
                          </td>
                          <td className="py-3 px-4 text-right font-mono font-bold text-slate-900 tabular-nums whitespace-nowrap">
                            {tx.summaryOnly ? "—" : formatKr(tx._brutto ?? tx.amount ?? 0)}
                          </td>
                          {isOpenOnly && (
                            <td className="py-3 px-4 text-right font-mono font-bold text-amber-600 tabular-nums whitespace-nowrap">
                              {formatKr(tx._utestaende ?? tx.remainingAmount ?? 0)}
                            </td>
                          )}
                        </tr>
                      ))
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          );
        })()}

      {/* TAB 10: MVA-SPESIFIKASJON */}
      {activeTab === "mva" && (
        <div className="rounded-2xl border border-slate-200 bg-surface p-6 space-y-5 shadow-sm">
          <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-200 pb-4">
            <div>
              <h2 className="text-lg font-bold text-slate-900">
                MVA-spesifikasjon & Terminoversikt {selectedYear}
              </h2>
              <p className="text-xs text-slate-600">
                Terminvis oversikt over utgående merverdiavgift (salg) og
                fradragsberettiget inngående merverdiavgift (kjøp).
              </p>
            </div>
            {onNavigate && (
              <button
                type="button"
                onClick={() => onNavigate("mva")}
                className="inline-flex items-center gap-1.5 rounded-xl bg-blue-600 px-4 py-2 text-xs font-semibold text-white hover:bg-blue-700"
              >
                Åpne full MVA-avstemming
                <ChevronRight size={14} />
              </button>
            )}
          </div>

          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {(reportData?.vatPeriods ?? (selectedYear === currentYear ? vatPeriods : [])).map((p) => (
              <div
                key={p.id || p.label}
                className="rounded-xl border border-slate-200 bg-slate-50 p-4 space-y-3"
              >
                <div className="flex items-center justify-between">
                  <span className="text-sm font-bold text-slate-900">
                    {p.label || p.period}
                  </span>
                  <span className="rounded-md border border-slate-200 bg-surface px-2 py-0.5 text-[12px] font-mono text-slate-700">
                    Periode: {p.startDate || "—"}–{p.endDate || "—"}
                  </span>
                </div>
                <div className="space-y-1 text-xs">
                  <div className="flex justify-between text-slate-700">
                    <span>Utgående MVA (Salg):</span>
                    <span className="font-mono text-amber-600">
                      {formatKr(p.outputVAT || 0)}
                    </span>
                  </div>
                  <div className="flex justify-between text-slate-700">
                    <span>Inngående MVA (Fradrag):</span>
                    <span className="font-mono text-emerald-600">
                      {formatKr(p.inputVAT || 0)}
                    </span>
                  </div>
                  <div className="flex justify-between border-t border-slate-200 pt-2 font-bold text-slate-900">
                    <span>Netto å betale / til gode:</span>
                    <span className="font-mono">
                      {formatKr(p.payable ?? ((p.outputVAT || 0) - (p.inputVAT || 0)))}
                    </span>
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}
