import React, { useState, useMemo, useEffect } from "react";
import {
  Search,
  BookOpen,
  Star,
  Copy,
  Check,
  ArrowLeft,
  ExternalLink,
  GripVertical,
  ArrowUp,
  ArrowDown,
  Pin,
  RotateCcw,
  ChevronDown,
  ChevronRight,
} from "lucide-react";
import {
  buildGuideAccountList,
  accountClasses,
  getCustomFavorites,
  toggleCustomFavorite,
  getCustomGroupOrder,
  saveCustomGroupOrder,
  resetCustomGroupOrder,
} from "./fikenAccountsData.js";

// Persisted Kontoplan view state (full view only): the active tab/class and
// the set of expanded account groups, kept per company in localStorage — the
// same pattern as favorites and group order in fikenAccountsData.js. Groups
// start collapsed; whatever the user expands is still expanded when they
// leave the view and come back.
const GUIDE_VIEW_STORAGE_PREFIX = "miniregnskap_guide_view_";

function loadGuideViewState(companyId = "default") {
  if (typeof window === "undefined" || !window.localStorage) return null;
  try {
    const raw = window.localStorage.getItem(
      `${GUIDE_VIEW_STORAGE_PREFIX}${companyId || "default"}`
    );
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object") return null;
    return {
      tab: typeof parsed.tab === "string" ? parsed.tab : null,
      expanded: Array.isArray(parsed.expanded) ? parsed.expanded.map(String) : [],
    };
  } catch (e) {
    return null;
  }
}

function saveGuideViewState(companyId = "default", state) {
  if (typeof window === "undefined" || !window.localStorage) return;
  try {
    window.localStorage.setItem(
      `${GUIDE_VIEW_STORAGE_PREFIX}${companyId || "default"}`,
      JSON.stringify(state)
    );
  } catch (e) {}
}


export default function AccountGuideView({
  language = "no",
  t = (s) => s,
  onSelectAccount,
  onActionAccount,
  isPickerModal = false,
  onBack,
  initialTab = "all",
  companyId = "default",
  companyAccounts = [],
}) {
  const savedGuideView = useMemo(
    () => (isPickerModal ? null : loadGuideViewState(companyId)),
    []
  );
  const [search, setSearch] = useState("");
  const [activeTab, setActiveTab] = useState(() => savedGuideView?.tab || initialTab);
  const [copiedCode, setCopiedCode] = useState("");
  const [favVersion, setFavVersion] = useState(0);
  const [groupOrderVersion, setGroupOrderVersion] = useState(0);
  const [draggedGroupCode, setDraggedGroupCode] = useState(null);
  const [dragOverGroupCode, setDragOverGroupCode] = useState(null);
  const [expandedGroups, setExpandedGroups] = useState(
    () => new Set(savedGuideView?.expanded || [])
  );

  useEffect(() => {
    if (isPickerModal) return;
    saveGuideViewState(companyId, {
      tab: activeTab,
      expanded: [...expandedGroups],
    });
  }, [activeTab, expandedGroups]);

  useEffect(() => {
    const handleFavChange = () => setFavVersion((v) => v + 1);
    const handleOrderChange = () => setGroupOrderVersion((v) => v + 1);
    window.addEventListener("favorite-accounts-changed", handleFavChange);
    window.addEventListener("account-group-order-changed", handleOrderChange);
    return () => {
      window.removeEventListener("favorite-accounts-changed", handleFavChange);
      window.removeEventListener("account-group-order-changed", handleOrderChange);
    };
  }, []);

  const favSet = useMemo(
    () => getCustomFavorites(companyId),
    [companyId, favVersion]
  );

  const customGroupOrder = useMemo(
    () => getCustomGroupOrder(companyId),
    [companyId, groupOrderVersion]
  );

  const isVi = language === "vi";
  const isEn = language === "en";

  const copy = useMemo(() => {
    if (isVi) {
      return {
        title: "Danh mục tài khoản",
        subtitle:
          "Tra cứu tài khoản của doanh nghiệp và danh sách ban đầu của Mini Regnskap.",
        searchPlaceholder:
          "Tìm theo mã, tên hoặc nhóm tài khoản",
        tabAll: "Tất cả",
        tabPurchase: "Mua hàng / Chi phí",
        tabSale: "Bán hàng / Doanh thu",
        tabFav: "Tài khoản yêu thích",
        copyBtn: "Sao chép mã",
        copied: "Đã chép",
        selectBtn: "Chọn tài khoản này",
        mvaLabel: "MVA mặc định:",
        showing: "Hiển thị",
        accountsUnit: "tài khoản",
        groupsUnit: "nhóm",
        backBtn: "Đóng / Quay lại",
        lawLinkTitle: "Luật Kế toán Na Uy (Bokføringsloven - Lovdata)",
        taxLinkTitle: "Hướng dẫn Thuế & MVA (Skatteetaten)",
        starTitle: "Đánh dấu / Bỏ đánh dấu tài khoản yêu thích",
        pinTop: "Đưa lên đầu",
        moveUp: "Lên 1 bậc",
        moveDown: "Xuống 1 bậc",
        dragHint: "Kéo thả tiêu đề nhóm hoặc dùng nút Đưa lên đầu để ưu tiên nhóm hay dùng",
        resetOrder: "Đặt lại thứ tự mặc định",
        pinnedBadge: "Ưu tiên",
      };
    }
    if (isEn) {
      return {
        title: "Chart of accounts",
        subtitle:
          "Browse your company accounts and the Mini Regnskap starter chart.",
        searchPlaceholder:
          "Search by account number, name or group",
        tabAll: "All",
        tabPurchase: "Purchases / Costs",
        tabSale: "Sales / Income",
        tabFav: "Favourites",
        copyBtn: "Copy code",
        copied: "Copied",
        selectBtn: "Use this account",
        mvaLabel: "Default VAT:",
        showing: "Showing",
        accountsUnit: "accounts",
        groupsUnit: "groups",
        backBtn: "Back",
        lawLinkTitle: "Bookkeeping Act (Lovdata)",
        taxLinkTitle: "Tax & VAT guidance (Skatteetaten)",
        starTitle: "Mark / unmark as favourite account",
        pinTop: "Pin to top",
        moveUp: "Move up",
        moveDown: "Move down",
        dragHint: "Drag and drop account groups to reorder them, or use Pin to top",
        resetOrder: "Reset to default order",
        pinnedBadge: "Pinned",
      };
    }
    return {
      title: "Kontoplan og veiledning",
      subtitle:
        "Se foretakets kontoer og startutvalget i Mini Regnskap.",
      searchPlaceholder:
        "Søk etter kontonummer, navn eller gruppe",
      tabAll: "Alle",
      tabPurchase: "Kjøp & Kostnad",
      tabSale: "Salg & Inntekt",
      tabFav: "Favoritter",
      copyBtn: "Kopier kode",
      copied: "Kopiert",
      selectBtn: "Bruk denne kontoen",
      mvaLabel: "Standard MVA:",
      showing: "Viser",
      accountsUnit: "kontoer",
      groupsUnit: "grupper",
      backBtn: "Tilbake",
      lawLinkTitle: "Bokføringsloven (Lovdata)",
      taxLinkTitle: "Skatteetaten (Regnskap & MVA)",
      starTitle: "Legg til / fjern som favorittkonto",
      pinTop: "Fest øverst",
      moveUp: "Flytt opp",
      moveDown: "Flytt ned",
      dragHint: "Dra og slipp kontogrupper for å endre rekkefølge, eller klikk «Fest øverst»",
      resetOrder: "Tilbakestill rekkefølge",
      pinnedBadge: "Prioritert",
    };
  }, [isVi, isEn]);

  // Keep the company chart authoritative for every account in use.
  const guideAccounts = useMemo(() => {
    const rows = buildGuideAccountList(companyAccounts);
    return isPickerModal ? rows.filter(row => row.accountStatus !== "reference") : rows;
  }, [companyAccounts, isPickerModal]);

  const counts = useMemo(() => {
    const res = {
      all: guideAccounts.length,
      kjop: 0,
      salg: 0,
      fav: 0,
    };
    accountClasses.forEach((c) => {
      res[`c${c.id}`] = 0;
    });
    for (const acc of guideAccounts) {
      const isKjop = Boolean(acc.inKjop ?? acc.is_kjop);
      const isSalg = Boolean(acc.inSalg ?? acc.is_salg);
      const classId = acc.classId ?? acc.class_code ?? String(acc.code || "").slice(0, 1);
      if (isKjop) res.kjop++;
      if (isSalg) res.salg++;
      if (favSet.has(String(acc.code))) res.fav++;
      const cKey = `c${classId}`;
      if (res[cKey] !== undefined) res[cKey]++;
    }
    return res;
  }, [favSet, guideAccounts]);

  const filteredAccounts = useMemo(() => {
    const q = search.trim().toLowerCase();
    return guideAccounts.filter((acc) => {
      const isKjop = Boolean(acc.inKjop ?? acc.is_kjop);
      const isSalg = Boolean(acc.inSalg ?? acc.is_salg);
      const classId = String(acc.classId ?? acc.class_code ?? String(acc.code || "").slice(0, 1));
      if (activeTab === "kjop" && !isKjop) return false;
      if (activeTab === "salg" && !isSalg) return false;
      if (activeTab === "fav" && !favSet.has(String(acc.code))) return false;
      if (activeTab.startsWith("c")) {
        const cl = activeTab.slice(1);
        if (classId !== cl) return false;
      }
      if (!q) return true;
      const nameNo = String(acc.name || acc.name_no || "").toLowerCase();
      const nameVi = String(acc.name_vi || acc.help_vi || "").toLowerCase();
      const nameEn = String(acc.name_en || acc.help_en || "").toLowerCase();
      return (
        String(acc.code || "").toLowerCase().includes(q) ||
        nameNo.includes(q) ||
        nameVi.includes(q) ||
        nameEn.includes(q) ||
        String(acc.help_no || "").toLowerCase().includes(q) ||
        String(acc.help_vi || "").toLowerCase().includes(q) ||
        String(acc.help_en || "").toLowerCase().includes(q) ||
        String(acc.group_no || "").toLowerCase().includes(q) ||
        String(acc.group_vi || "").toLowerCase().includes(q) ||
        String(acc.group_en || "").toLowerCase().includes(q)
      );
    });
  }, [search, activeTab, favSet, guideAccounts]);

  const groupedAccounts = useMemo(() => {
    const map = new Map();
    for (const acc of filteredAccounts) {
      const gCode = String(acc.groupCode || acc.group_code || String(acc.code || "").slice(0, 2));
      const rawNo = acc.group_no || `Gruppe ${gCode}`;
      const rawVi = acc.group_vi || rawNo;
      const rawEn = acc.group_en || rawNo;
      const gTitle = isVi ? `${rawVi} (${rawNo})` : isEn ? rawEn : rawNo;
      if (!map.has(gCode)) {
        map.set(gCode, {
          groupCode: gCode,
          groupTitle: gTitle,
          items: [],
        });
      }
      map.get(gCode).items.push(acc);
    }

    const entries = Array.from(map.values());
    const orderIndexMap = new Map();
    customGroupOrder.forEach((code, idx) => {
      orderIndexMap.set(String(code), idx);
    });

    entries.sort((a, b) => {
      const idxA = orderIndexMap.has(a.groupCode) ? orderIndexMap.get(a.groupCode) : 9999;
      const idxB = orderIndexMap.has(b.groupCode) ? orderIndexMap.get(b.groupCode) : 9999;
      if (idxA !== idxB) return idxA - idxB;
      return a.groupCode.localeCompare(b.groupCode, undefined, { numeric: true });
    });

    return entries;
  }, [filteredAccounts, isVi, isEn, customGroupOrder]);

  const buildCompleteOrder = () => {
    const visibleCodes = groupedAccounts.map((g) => g.groupCode);
    const merged = [...customGroupOrder];
    for (const code of visibleCodes) {
      if (!merged.includes(code)) merged.push(code);
    }
    return merged;
  };

  const handlePinGroupTop = (e, groupCode) => {
    e.stopPropagation();
    const current = buildCompleteOrder().filter((c) => c !== groupCode);
    saveCustomGroupOrder([groupCode, ...current], companyId);
  };

  const handleMoveGroup = (e, groupCode, direction) => {
    e.stopPropagation();
    const visibleCodes = groupedAccounts.map((g) => g.groupCode);
    const idx = visibleCodes.indexOf(groupCode);
    if (idx < 0) return;
    const targetIdx = direction === "up" ? idx - 1 : idx + 1;
    if (targetIdx < 0 || targetIdx >= visibleCodes.length) return;
    const nextVisible = [...visibleCodes];
    const [moved] = nextVisible.splice(idx, 1);
    nextVisible.splice(targetIdx, 0, moved);
    // Preserve any hidden groups from customGroupOrder
    const hiddenCodes = customGroupOrder.filter((c) => !nextVisible.includes(c));
    saveCustomGroupOrder([...nextVisible, ...hiddenCodes], companyId);
  };

  const handleDropGroup = (targetGroupCode) => {
    if (!draggedGroupCode || draggedGroupCode === targetGroupCode) {
      setDraggedGroupCode(null);
      setDragOverGroupCode(null);
      return;
    }
    const visibleCodes = groupedAccounts.map((g) => g.groupCode);
    const fromIdx = visibleCodes.indexOf(draggedGroupCode);
    const toIdx = visibleCodes.indexOf(targetGroupCode);
    if (fromIdx >= 0 && toIdx >= 0) {
      const nextVisible = [...visibleCodes];
      const [moved] = nextVisible.splice(fromIdx, 1);
      nextVisible.splice(toIdx, 0, moved);
      const hiddenCodes = customGroupOrder.filter((c) => !nextVisible.includes(c));
      saveCustomGroupOrder([...nextVisible, ...hiddenCodes], companyId);
    }
    setDraggedGroupCode(null);
    setDragOverGroupCode(null);
  };

  const toggleCollapseGroup = (groupCode) => {
    setExpandedGroups((prev) => {
      const next = new Set(prev);
      if (next.has(groupCode)) next.delete(groupCode);
      else next.add(groupCode);
      return next;
    });
  };

  const handleCopy = (e, code) => {
    e.stopPropagation();
    navigator.clipboard?.writeText(code);
    setCopiedCode(code);
    setTimeout(() => setCopiedCode(""), 1500);
  };

  const handleToggleStar = (e, code) => {
    e.stopPropagation();
    toggleCustomFavorite(code, companyId);
    setFavVersion((v) => v + 1);
  };

  const getMvaBadgeStyle = (mva) => {
    if (!mva || mva === "Ingen") {
      return "bg-slate-100 text-slate-700 border-slate-200";
    }
    if (mva.includes("25%")) {
      return "bg-emerald-50 text-emerald-700 border-emerald-600/30";
    }
    if (mva.includes("15%")) {
      return "bg-amber-50 text-amber-700 border-amber-600/30";
    }
    if (mva.includes("12%")) {
      return "bg-blue-50 text-blue-700 border-blue-600/30";
    }
    return "bg-slate-100 text-slate-700 border-slate-200";
  };

  const getShortClassLabel = (cl) => isVi ? cl.title_vi : isEn ? cl.title_en : cl.title_no;

  return (
    <div className="space-y-5">
      {/* Header Card */}
      <div className="rounded-2xl border border-slate-200 bg-surface p-5 shadow-sm">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div className="space-y-1.5">
            <div className="flex items-center gap-2.5">
              {onBack && (
                <button
                  type="button"
                  onClick={onBack}
                  className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-slate-100 px-3 py-1.5 text-sm font-semibold text-slate-800 hover:bg-slate-200 transition-colors"
                >
                  <ArrowLeft size={14} />
                  {copy.backBtn}
                </button>
              )}
              <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-blue-50 text-blue-600 border border-blue-600/20">
                <BookOpen size={18} />
              </div>
              <h1 className="text-xl font-bold tracking-tight text-slate-900">
                {copy.title}
              </h1>
            </div>
            <p className="text-sm text-slate-600 max-w-3xl leading-relaxed">
              {copy.subtitle}
            </p>
          </div>

          {/* Official Legal & Tax Reference Links (Lovdata & Skatteetaten) */}
          <div className="flex flex-wrap items-center gap-2">
            <a
              href="https://lovdata.no/dokument/NL/lov/2004-11-19-73"
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-slate-100 px-3 py-1.5 text-sm font-medium text-slate-800 hover:border-blue-600 transition-colors"
            >
              <ExternalLink size={13} className="text-blue-600" />
              {copy.lawLinkTitle}
            </a>
            <a
              href="https://www.skatteetaten.no/bedrift-og-organisasjon/starte-og-drive/rutiner-regnskap-og-kassasystem/"
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-slate-100 px-3 py-1.5 text-sm font-medium text-slate-800 hover:border-emerald-600 transition-colors"
            >
              <ExternalLink size={13} className="text-emerald-600" />
              {copy.taxLinkTitle}
            </a>
          </div>
        </div>

        {/* Search Input */}
        <div className="mt-4 relative">
          <Search
            size={16}
            className="absolute left-3.5 top-1/2 -translate-y-1/2 text-slate-500"
          />
          <input
            type="text"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder={copy.searchPlaceholder}
            className="w-full rounded-xl border border-slate-200 bg-slate-50 pl-10 pr-4 py-2.5 text-base text-slate-900 placeholder-slate-500 focus:border-blue-600 focus:outline-none"
          />
        </div>

        {/* Workflow Filter Tabs */}
        <div className="mt-4 flex flex-wrap items-center gap-2">
          {[
            { id: "all", label: `${copy.tabAll} (${counts.all})` },
            { id: "fav", label: `★ ${copy.tabFav} (${counts.fav})` },
            { id: "kjop", label: `${copy.tabPurchase} (${counts.kjop})` },
            { id: "salg", label: `${copy.tabSale} (${counts.salg})` },
          ].map((tab) => {
            const active = activeTab === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => setActiveTab(tab.id)}
                className={`rounded-lg px-3 py-1.5 text-sm font-semibold transition-all ${
                  active
                    ? "bg-blue-600 text-white shadow-sm"
                    : "border border-slate-200 bg-slate-100 text-slate-800 hover:border-slate-400"
                }`}
              >
                {tab.label}
              </button>
            );
          })}
        </div>

        {/* Accounting Class Filter Pills (Kontoklasse 1–8) */}
        <div className="mt-3 flex flex-wrap items-center gap-1.5 border-t border-slate-200 pt-3">
          <span className="mr-1 text-[13px] font-bold uppercase tracking-wider text-slate-500">
            {isVi ? "Phân loại (Klasse):" : isEn ? "Account classes:" : "Kontoklasser:"}
          </span>
          {accountClasses.map((cl) => {
            const tabId = `c${cl.id}`;
            const active = activeTab === tabId;
            const cCount = counts[tabId] || cl.count || 0;
            return (
              <button
                key={cl.id}
                type="button"
                onClick={() => setActiveTab(active ? "all" : tabId)}
                className={`rounded-lg px-2.5 py-1 text-sm font-medium transition-all ${
                  active
                    ? "bg-emerald-600 text-white font-semibold shadow-sm"
                    : "border border-slate-200 bg-slate-100 text-slate-800 hover:border-slate-400"
                }`}
              >
                {`${getShortClassLabel(cl)} (${cCount})`}
              </button>
            );
          })}
        </div>
      </div>

      {/* Summary & Group Reorder Toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-2 px-1 text-sm text-slate-600">
        <div className="flex flex-wrap items-center gap-3">
          <span>
            {copy.showing}{" "}
            <strong className="text-slate-900">{filteredAccounts.length}</strong>{" "}
            {copy.accountsUnit} ·{" "}
            <strong className="text-slate-900">{groupedAccounts.length}</strong>{" "}
            {copy.groupsUnit}
          </span>
          <span className="hidden sm:inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-slate-100 px-2.5 py-1 text-[13px] text-slate-700">
            <GripVertical size={12} className="text-blue-600" />
            {copy.dragHint}
          </span>
          <span className="text-[13px] leading-snug text-slate-500">
            {isVi
              ? "Tên tài khoản được giữ nguyên theo danh mục của doanh nghiệp."
              : isEn
                ? "Company accounts use the names in your own chart."
                : "Foretakets kontoer vises med navnene i din egen kontoplan."}
          </span>
        </div>

        <div className="flex items-center gap-2">
          {customGroupOrder.length > 0 && (
            <button
              type="button"
              onClick={() => resetCustomGroupOrder(companyId)}
              className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-slate-100 px-2.5 py-1 text-[13px] font-semibold text-slate-800 hover:bg-slate-200 transition-colors"
            >
              <RotateCcw size={12} />
              {copy.resetOrder}
            </button>
          )}
        </div>
      </div>

      {/* Grouped Account Sections (Draggable & Reorderable) */}
      <div className="space-y-5">
        {groupedAccounts.map(({ groupCode, groupTitle, items }, groupIdx) => {
          const isPinned = customGroupOrder.indexOf(groupCode) !== -1 && customGroupOrder.indexOf(groupCode) < 5;
          const isCollapsed = search.trim() ? false : !expandedGroups.has(groupCode);
          const isDragOver = dragOverGroupCode === groupCode && draggedGroupCode !== groupCode;

          return (
            <div
              key={groupCode}
              draggable
              onDragStart={(e) => {
                setDraggedGroupCode(groupCode);
                e.dataTransfer.effectAllowed = "move";
              }}
              onDragOver={(e) => {
                e.preventDefault();
                if (dragOverGroupCode !== groupCode) {
                  setDragOverGroupCode(groupCode);
                }
              }}
              onDrop={(e) => {
                e.preventDefault();
                handleDropGroup(groupCode);
              }}
              onDragEnd={() => {
                setDraggedGroupCode(null);
                setDragOverGroupCode(null);
              }}
              className={`rounded-2xl border bg-surface overflow-hidden shadow-sm transition-all ${
                isDragOver
                  ? "border-blue-500 ring-2 ring-blue-500/30"
                  : "border-slate-200"
              } ${draggedGroupCode === groupCode ? "opacity-60" : ""}`}
            >
              {/* Group Header with Drag Handle + Pin to Top + Up/Down Controls */}
              <div
                onClick={() => toggleCollapseGroup(groupCode)}
                className="border-b border-slate-200 bg-slate-100 px-4 py-2.5 flex flex-wrap items-center justify-between gap-2 cursor-pointer select-none"
              >
                <div className="flex items-center gap-2 min-w-0">
                  <span
                    className="cursor-grab active:cursor-grabbing rounded p-1 text-slate-500 hover:bg-slate-200 hover:text-slate-900"
                    title={copy.dragHint}
                    onClick={(e) => e.stopPropagation()}
                  >
                    <GripVertical size={15} />
                  </span>
                  {isCollapsed ? (
                    <ChevronRight size={15} className="text-slate-600 shrink-0" />
                  ) : (
                    <ChevronDown size={15} className="text-slate-600 shrink-0" />
                  )}
                  <h2 className="text-sm font-bold uppercase tracking-wider text-slate-900 truncate">
                    {groupTitle}
                  </h2>
                  {isPinned && (
                    <span className="inline-flex items-center gap-1 rounded-md bg-blue-600/15 border border-blue-500/30 px-2 py-0.5 text-xs font-bold text-blue-600">
                      <Pin size={10} />
                      {copy.pinnedBadge}
                    </span>
                  )}
                </div>

                <div
                  className="flex items-center gap-1.5"
                  onClick={(e) => e.stopPropagation()}
                >
                  {/* The pin slot is always rendered (invisible for the first
                      group) so the up/down buttons and the count badge form
                      straight columns across all group rows. */}
                  <button
                    type="button"
                    onClick={(e) => handlePinGroupTop(e, groupCode)}
                    title={copy.pinTop}
                    aria-hidden={groupIdx === 0}
                    tabIndex={groupIdx === 0 ? -1 : undefined}
                    className={`inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-surface px-2.5 py-1 text-[13px] font-semibold text-slate-800 hover:border-blue-500 hover:text-blue-600 transition-colors ${
                      groupIdx === 0 ? "invisible pointer-events-none" : ""
                    }`}
                  >
                    <Pin size={11} />
                    <span className="hidden sm:inline">{copy.pinTop}</span>
                  </button>
                  <button
                    type="button"
                    disabled={groupIdx === 0}
                    onClick={(e) => handleMoveGroup(e, groupCode, "up")}
                    title={copy.moveUp}
                    className="rounded-lg border border-slate-200 bg-surface p-1 text-slate-700 hover:border-blue-500 hover:text-blue-600 disabled:opacity-35 transition-colors"
                  >
                    <ArrowUp size={13} />
                  </button>
                  <button
                    type="button"
                    disabled={groupIdx === groupedAccounts.length - 1}
                    onClick={(e) => handleMoveGroup(e, groupCode, "down")}
                    title={copy.moveDown}
                    className="rounded-lg border border-slate-200 bg-surface p-1 text-slate-700 hover:border-blue-500 hover:text-blue-600 disabled:opacity-35 transition-colors"
                  >
                    <ArrowDown size={13} />
                  </button>
                  <span className="ml-1 inline-flex min-w-[2.75rem] items-center justify-center rounded-full bg-surface border border-slate-200 px-2 py-0.5 text-[13px] font-semibold text-slate-800 tabular-nums">
                    {items.length}
                  </span>
                </div>
              </div>

              {!isCollapsed && (
                <div className="divide-y divide-slate-200">
                  {items.map((acc) => {
                    const isFav = favSet.has(String(acc.code));
                    const isCopied = copiedCode === acc.code;
                    return (
                      <div
                        key={acc.code}
                        onClick={() => onSelectAccount && onSelectAccount(acc)}
                        className={`p-4 transition-colors hover:bg-slate-50 flex flex-col sm:flex-row sm:flex-wrap sm:items-center justify-between gap-3 ${
                          onSelectAccount ? "cursor-pointer" : ""
                        }`}
                      >
                        <div className="space-y-1.5 flex-1 min-w-0 sm:basis-[28rem]">
                          <div className="flex flex-wrap items-center gap-2">
                            <button
                              type="button"
                              onClick={(e) => handleToggleStar(e, acc.code)}
                              title={copy.starTitle}
                              className={`p-1 rounded-md transition-colors ${
                                isFav
                                  ? "text-amber-700 hover:text-amber-600"
                                  : "text-slate-400 hover:text-amber-600"
                              }`}
                            >
                              <Star
                                size={15}
                                fill={isFav ? "currentColor" : "none"}
                              />
                            </button>

                            <span className="font-mono text-base font-bold text-blue-600 bg-blue-50 border border-blue-600/20 px-2 py-0.5 rounded-md">
                              {acc.code}
                            </span>

                            <span className="text-base font-bold text-slate-900">
                              {acc.name}
                            </span>

                            <span
                              className={`inline-flex items-center rounded-md border px-2 py-0.5 text-[13px] font-semibold ${getMvaBadgeStyle(
                                acc.mva
                              )}`}
                            >
                              {copy.mvaLabel} {acc.mva || (isVi ? "Không" : isEn ? "None" : "Ingen")}
                            </span>

                            {acc.accountStatus && (
                              <span
                                className={`inline-flex items-center rounded-md border px-2 py-0.5 text-[13px] font-semibold ${
                                  acc.accountStatus === "company"
                                    ? "border-emerald-600/20 bg-emerald-50 text-emerald-700"
                                    : acc.accountStatus === "custom"
                                      ? "border-violet-600/20 bg-violet-50 text-violet-700"
                                      : "border-slate-300 bg-slate-50 text-slate-500"
                                }`}
                              >
                                {acc.accountStatus === "company"
                                  ? isVi
                                    ? "Đang dùng"
                                    : isEn
                                      ? "In use"
                                      : "I bruk"
                                  : acc.accountStatus === "custom"
                                    ? isVi
                                      ? "Tài khoản riêng"
                                      : isEn
                                        ? "Custom account"
                                        : "Egendefinert konto"
                                    : isVi
                                      ? "Tham khảo"
                                      : isEn
                                        ? "Reference"
                                        : "Referansekonto"}
                              </span>
                            )}
                          </div>

                          <p className="text-sm text-slate-600 pl-7 leading-relaxed">
                            {isVi
                              ? acc.help_vi || acc.help_no
                              : isEn
                                ? acc.help_en || acc.help_no
                                : acc.help_no}
                          </p>

                          {!isPickerModal && (onActionAccount || onSelectAccount) && acc.accountStatus === "reference" && (
                            <p className="pl-7">
                              <span className="inline-flex items-center rounded-lg border border-slate-200 bg-slate-50 px-2.5 py-1.5 text-sm font-medium text-slate-600">
                                {isVi
                                  ? "Tài khoản tham khảo — thêm vào hệ thống tài khoản của công ty trước khi ghi sổ"
                                  : isEn
                                    ? "Reference account — add it to the company's chart of accounts before it can be used for posting"
                                    : "Referansekonto — legg den til i foretakets kontoplan før den kan brukes til bokføring"}
                              </span>
                            </p>
                          )}
                        </div>

                        <div className="flex flex-wrap items-center gap-2 self-end sm:self-center">
                          <button
                            type="button"
                            onClick={(e) => handleCopy(e, acc.code)}
                            className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-slate-100 px-2.5 py-1.5 text-sm font-semibold text-slate-800 hover:bg-slate-200 transition-colors"
                          >
                            {isCopied ? (
                              <>
                                <Check size={13} className="text-emerald-600" />
                                <span className="text-emerald-600">
                                  {copy.copied}
                                </span>
                              </>
                            ) : (
                              <>
                                <Copy size={13} />
                                <span>{copy.copyBtn}</span>
                              </>
                            )}
                          </button>

                          {isPickerModal && onSelectAccount && (
                            <button
                              type="button"
                              onClick={(e) => {
                                e.stopPropagation();
                                onSelectAccount(acc);
                              }}
                              className="inline-flex items-center gap-1.5 rounded-lg bg-blue-600 px-3 py-1.5 text-sm font-semibold text-white hover:bg-blue-500 transition-colors shadow-sm"
                            >
                              {isVi ? "Chọn tài khoản" : isEn ? "Select account" : "Velg konto"}
                            </button>
                          )}

                          {!isPickerModal && (onActionAccount || onSelectAccount) && (
                            <>
                              {acc.accountStatus !== "reference" && acc.inKjop && (
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    if (onActionAccount) onActionAccount(acc, "purchase");
                                    else if (onSelectAccount) onSelectAccount(acc, "purchase");
                                  }}
                                  className="inline-flex items-center gap-1 rounded-lg bg-blue-600 px-2.5 py-1.5 text-sm font-semibold text-white hover:bg-blue-700 transition-colors shadow-sm"
                                >
                                  {isVi ? "+ Mua hàng" : isEn ? "+ New purchase" : "+ Nytt kjøp"}
                                </button>
                              )}
                              {acc.accountStatus !== "reference" && acc.inSalg && (
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    if (onActionAccount) onActionAccount(acc, "invoice");
                                    else if (onSelectAccount) onSelectAccount(acc, "invoice");
                                  }}
                                  className="inline-flex items-center gap-1 rounded-lg bg-emerald-600 px-2.5 py-1.5 text-sm font-semibold text-white hover:bg-emerald-700 transition-colors shadow-sm"
                                >
                                  {isVi ? "+ Hóa đơn" : isEn ? "+ New invoice" : "+ Ny faktura"}
                                </button>
                              )}
                              <button
                                type="button"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  if (onActionAccount) onActionAccount(acc, "hovedbok");
                                  else if (onSelectAccount) onSelectAccount(acc, "hovedbok");
                                }}
                                className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-surface px-2.5 py-1.5 text-sm font-semibold text-slate-700 hover:border-blue-500 hover:text-blue-600 transition-colors"
                              >
                                <BookOpen size={12} />
                                <span>{isVi ? "Xem Sổ cái" : isEn ? "View in Ledger" : "Se i Hovedbok"}</span>
                              </button>
                            </>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          );
        })}
      </div>
    </div>
  );
}
