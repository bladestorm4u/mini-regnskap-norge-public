import React, { useState, useMemo, useRef, useLayoutEffect, useEffect } from 'react';
import { createPortal } from 'react-dom';
import { Search, ChevronDown, Check, Star, BookOpen, Pin } from 'lucide-react';
import {
  coreAccountsByCode,
  buildSelectableAccounts,
  getCustomFavorites,
  toggleCustomFavorite,
  getCustomGroupOrder,
  saveCustomGroupOrder,
} from './fikenAccountsData.js';

export default function AccountSelect({
  value,
  onChange,
  accounts = [],
  kind = 'expense', // 'income' | 'expense' | 'all'
  disabled = false,
  className = '',
  placeholder,
  ariaLabel,
  onOpenGuide,
  companyId = 'default',
  language = 'no',
}) {
  const [isOpen, setIsOpen] = useState(false);
  const [search, setSearch] = useState('');
  const [activeTab, setActiveTab] = useState('favorites'); // 'favorites' | 'all'
  const [position, setPosition] = useState({ left: 12, top: 12, width: 380 });
  const [favVersion, setFavVersion] = useState(0);
  const [groupOrderVersion, setGroupOrderVersion] = useState(0);

  const triggerRef = useRef(null);
  const panelRef = useRef(null);
  const searchInputRef = useRef(null);

  const L = (no, en, vi) => (language === 'vi' ? vi : language === 'en' ? en : no);

  // Sync favorites & group order changes across multiple components
  useEffect(() => {
    const handleFavChange = () => setFavVersion((v) => v + 1);
    const handleOrderChange = () => setGroupOrderVersion((v) => v + 1);
    window.addEventListener('favorite-accounts-changed', handleFavChange);
    window.addEventListener('account-group-order-changed', handleOrderChange);
    return () => {
      window.removeEventListener('favorite-accounts-changed', handleFavChange);
      window.removeEventListener('account-group-order-changed', handleOrderChange);
    };
  }, []);

  // Position calculation and outside click handling
  useLayoutEffect(() => {
    if (!isOpen) return;

    const updatePosition = () => {
      if (!triggerRef.current) return;
      const rect = triggerRef.current.getBoundingClientRect();
      const panelHeight = panelRef.current?.offsetHeight || 440;
      const width = Math.max(rect.width, 380);
      const left = Math.max(12, Math.min(rect.left, window.innerWidth - width - 12));

      // Check if dropdown fits below trigger
      const fitsBelow = rect.bottom + panelHeight + 8 <= window.innerHeight;
      const top = fitsBelow
        ? rect.bottom + 4
        : Math.max(12, rect.top - panelHeight - 4);

      setPosition({ left, top, width });
    };

    updatePosition();

    const handleOutside = (event) => {
      if (
        !triggerRef.current?.contains(event.target) &&
        !panelRef.current?.contains(event.target)
      ) {
        setIsOpen(false);
        setSearch('');
      }
    };

    const handleKey = (event) => {
      if (event.key === 'Escape') {
        event.preventDefault();
        setIsOpen(false);
        setSearch('');
      }
    };

    document.addEventListener('pointerdown', handleOutside, true);
    document.addEventListener('keydown', handleKey, true);
    window.addEventListener('resize', updatePosition);
    window.addEventListener('scroll', updatePosition, true);

    setTimeout(() => {
      searchInputRef.current?.focus();
    }, 40);

    return () => {
      document.removeEventListener('pointerdown', handleOutside, true);
      document.removeEventListener('keydown', handleKey, true);
      window.removeEventListener('resize', updatePosition);
      window.removeEventListener('scroll', updatePosition, true);
    };
  }, [isOpen, search, activeTab]);

  // Keep the company's account names in every language.
  const eligibleAccounts = useMemo(() => {
    const customFavSet = getCustomFavorites(companyId, kind === 'income' ? 'salg' : kind === 'expense' ? 'kjop' : 'all');
    return buildSelectableAccounts(accounts, kind).map((a) => ({
      ...a,
      isFavorite: customFavSet.has(String(a.code)),
    }));
  }, [kind, companyId, favVersion, accounts]);

  // Favorite accounts list
  const favoritesList = useMemo(() => {
    return eligibleAccounts.filter((a) => a.isFavorite);
  }, [eligibleAccounts]);

  const selectedAccount = useMemo(() => {
    const meta = eligibleAccounts.find((a) => String(a.code) === String(value));
    if (meta) return { code: value, name: meta.name };
    const companyMeta = (accounts || []).find((a) => String(a.code) === String(value));
    if (companyMeta) return { code: value, name: companyMeta.name || companyMeta.name_no || '' };
    const ref = coreAccountsByCode.get(String(value));
    return { code: value, name: ref?.name || '' };
  }, [eligibleAccounts, value, accounts]);

  const searchResults = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return null;
    return eligibleAccounts.filter(
      (a) =>
        a.code.toLowerCase().includes(q) ||
        a.name.toLowerCase().includes(q) ||
        (a.help_no || '').toLowerCase().includes(q) ||
        (a.help_vi || '').toLowerCase().includes(q) ||
        (a.help_en || '').toLowerCase().includes(q) ||
        (a.group_no || '').toLowerCase().includes(q) ||
        (a.group_vi || '').toLowerCase().includes(q) ||
        (a.group_en || '').toLowerCase().includes(q)
    );
  }, [eligibleAccounts, search]);

  const customGroupOrder = useMemo(
    () => getCustomGroupOrder(companyId),
    [companyId, groupOrderVersion]
  );

  // Group by the first two digits, respecting the user’s group order.
  const groupedAccounts = useMemo(() => {
    const list = searchResults || (activeTab === 'favorites' ? favoritesList : eligibleAccounts);
    const groupsMap = new Map();

    for (const a of list) {
      const gCode = String(a.groupCode || a.group_code || String(a.code || '').slice(0, 2));
      const gTitle = language === 'vi' ? a.group_vi : language === 'en' ? (a.group_en || a.group_no) : a.group_no;
      if (!groupsMap.has(gCode)) {
        groupsMap.set(gCode, {
          groupCode: gCode,
          title: gTitle,
          items: [],
        });
      }
      groupsMap.get(gCode).items.push(a);
    }

    const entries = Array.from(groupsMap.values());
    const orderMap = new Map();
    customGroupOrder.forEach((code, idx) => {
      orderMap.set(String(code), idx);
    });

    entries.sort((a, b) => {
      const idxA = orderMap.has(a.groupCode) ? orderMap.get(a.groupCode) : 9999;
      const idxB = orderMap.has(b.groupCode) ? orderMap.get(b.groupCode) : 9999;
      if (idxA !== idxB) return idxA - idxB;
      return a.groupCode.localeCompare(b.groupCode, undefined, { numeric: true });
    });

    return entries;
  }, [searchResults, activeTab, favoritesList, eligibleAccounts, language, customGroupOrder]);

  const handlePinGroupTop = (e, groupCode) => {
    e.stopPropagation();
    const visibleCodes = groupedAccounts.map((g) => g.groupCode);
    const merged = [...customGroupOrder];
    for (const code of visibleCodes) {
      if (!merged.includes(code)) merged.push(code);
    }
    const nextOrder = [groupCode, ...merged.filter((c) => c !== groupCode)];
    saveCustomGroupOrder(nextOrder, companyId);
  };

  const handleSelect = (code) => {
    onChange(code);
    setIsOpen(false);
    setSearch('');
  };

  const handleToggleFav = (e, code) => {
    e.stopPropagation();
    toggleCustomFavorite(code, companyId, kind === 'income' ? 'salg' : kind === 'expense' ? 'kjop' : 'all');
    setFavVersion((v) => v + 1);
  };

  const getMvaBadge = (mva) => {
    if (!mva || mva === 'Ingen') {
      return (
        <span className="rounded bg-slate-100 border border-slate-200 px-1.5 py-0.5 text-[12px] font-medium text-slate-700">
          {L('Ingen', 'None', 'Không')}
        </span>
      );
    }
    if (mva.includes('25%')) {
      return (
        <span className="rounded bg-blue-50 px-1.5 py-0.5 text-[12px] font-bold text-blue-700 border border-blue-600/30">
          25%
        </span>
      );
    }
    if (mva.includes('15%')) {
      return (
        <span className="rounded bg-emerald-50 px-1.5 py-0.5 text-[12px] font-bold text-emerald-700 border border-emerald-600/30">
          15%
        </span>
      );
    }
    if (mva.includes('12%')) {
      return (
        <span className="rounded bg-amber-50 px-1.5 py-0.5 text-[12px] font-bold text-amber-700 border border-amber-600/30">
          12%
        </span>
      );
    }
    return (
      <span className="rounded bg-slate-100 px-1.5 py-0.5 text-[12px] font-medium text-slate-700 border border-slate-200">
        {mva}
      </span>
    );
  };

  return (
    <div className={`relative min-w-0 ${className}`}>
      {/* Trigger Button */}
      <button
        ref={triggerRef}
        type="button"
        disabled={disabled}
        aria-label={ariaLabel}
        aria-expanded={isOpen}
        onClick={() => setIsOpen((prev) => !prev)}
        className="flex w-full items-center justify-between gap-2 rounded-xl border border-slate-200 bg-surface px-3.5 py-2.5 text-left text-[14px] text-slate-900 transition hover:bg-slate-100 focus:border-blue-500 focus:outline-none focus:ring-4 focus:ring-blue-500/10 disabled:opacity-50 disabled:cursor-not-allowed shadow-xs"
      >
        <span className="truncate">
          {selectedAccount.name ? (
            <span className="flex items-center gap-2">
              <span className="font-mono font-bold text-blue-600">
                {selectedAccount.code}
              </span>
              <span className="text-slate-500">·</span>
              <span className="truncate font-medium text-slate-900">
                {selectedAccount.name}
              </span>
            </span>
          ) : (
            <span className="text-slate-500">
              {placeholder || (kind === 'income' ? L('Velg inntektskonto', 'Select income account', 'Chọn tài khoản doanh thu') : L('Velg kostnadskonto', 'Select expense account', 'Chọn tài khoản chi phí'))}
            </span>
          )}
        </span>
        <ChevronDown size={15} className={`shrink-0 text-slate-500 transition-transform ${isOpen ? 'rotate-180' : ''}`} />
      </button>

      {/* Floating Popover Dropdown Portal (never clipped by cards or dialog overflow) */}
      {isOpen &&
        createPortal(
          <div
            ref={panelRef}
            style={{
              left: `${position.left}px`,
              top: `${position.top}px`,
              width: `${position.width}px`,
              maxHeight: 'min(480px, calc(100vh - 24px))',
            }}
            className="fixed z-[300] flex flex-col overflow-hidden rounded-2xl border border-slate-200 bg-surface shadow-2xl shadow-black/40"
          >
            {/* Search Bar & Mode Switcher */}
            <div className="border-b border-slate-200 p-2.5 bg-surface shrink-0 space-y-2">
              <div className="relative">
                <Search size={14} className="absolute left-2.5 top-1/2 -translate-y-1/2 text-slate-500" />
                <input
                  ref={searchInputRef}
                  type="text"
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                  placeholder={L('Søk på kontonummer, navn eller gruppe', 'Search by account number, name or group', 'Tìm theo mã, tên hoặc nhóm tài khoản')}
                  className="w-full rounded-lg border border-slate-200 bg-slate-50 pl-8 pr-3 py-1.5 text-[13px] text-slate-900 placeholder-slate-500 focus:border-blue-500 focus:outline-none"
                />
              </div>

              {!search && (
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={() => setActiveTab('favorites')}
                    className={`inline-flex items-center gap-1 rounded-lg px-2.5 py-1 text-[12px] font-semibold transition ${
                      activeTab === 'favorites'
                        ? 'bg-amber-50 text-amber-700 border border-amber-600/30'
                        : 'text-slate-600 hover:text-slate-900'
                    }`}
                  >
                    <Star size={12} className="fill-amber-400 text-amber-600" />
                    <span>{L('Favoritter', 'Favorites', 'Yêu thích')} ({favoritesList.length})</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => setActiveTab('all')}
                    className={`inline-flex items-center gap-1 rounded-lg px-2.5 py-1 text-[12px] font-semibold transition ${
                      activeTab === 'all'
                        ? 'bg-blue-50 text-blue-700 border border-blue-600/30'
                        : 'text-slate-600 hover:text-slate-900'
                    }`}
                  >
                    <span>{L('Alle', 'All', 'Tất cả')} {kind === 'expense' ? L('kjøpskontoer', 'purchase accounts', 'tài khoản mua') : kind === 'income' ? L('salgskontoer', 'sales accounts', 'tài khoản bán') : L('kontoer', 'accounts', 'tài khoản')} ({eligibleAccounts.length})</span>
                  </button>
                </div>
              )}
            </div>

            {/* Scrollable Account Groups & List */}
            <div className="flex-1 overflow-y-auto divide-y divide-slate-200 bg-surface">
              {groupedAccounts.length === 0 ? (
                <div className="p-8 text-center text-slate-500 text-[13px]">
                  {activeTab === 'favorites' && !search
                    ? L('Ingen favorittkontoer merket ennå. Klikk på stjernen (☆) ved enhver konto for å lagre den som favoritt.', 'No favorite accounts marked yet. Click the star (☆) next to any account to save it as a favorite.', 'Chưa có tài khoản yêu thích nào. Bấm ngôi sao (☆) cạnh tài khoản để lưu làm yêu thích.')
                    : L('Ingen kontoer matcher søket.', 'No accounts match your search.', 'Không có tài khoản nào khớp với tìm kiếm.')}
                </div>
              ) : (
                groupedAccounts.map((group, groupIdx) => (
                  <div key={group.groupCode || group.title} className="py-1">
                    <div className="sticky top-0 z-10 px-3 py-1.5 text-[12px] font-bold text-slate-900 bg-slate-100 border-y border-slate-200 flex items-center justify-between gap-2">
                      <span className="truncate">{group.title}</span>
                      {groupIdx > 0 && (
                        <button
                          type="button"
                          onClick={(e) => handlePinGroupTop(e, group.groupCode)}
                          title={L('Fest denne gruppen øverst', 'Pin this group to the top', 'Đưa nhóm này lên đầu')}
                          className="inline-flex items-center gap-1 rounded px-1.5 py-0.5 text-[12px] font-semibold text-slate-600 hover:bg-surface hover:text-blue-600 transition-colors shrink-0"
                        >
                          <Pin size={10} />
                          <span>{L('Øverst', 'Top', 'Lên đầu')}</span>
                        </button>
                      )}
                    </div>
                    {group.items.map((a) => {
                      const isSelected = a.code === value;
                      return (
                        <div
                          key={a.code}
                          onClick={() => handleSelect(a.code)}
                          className={`group flex items-start gap-2.5 px-3 py-2 text-left transition cursor-pointer ${
                            isSelected
                              ? 'bg-blue-50'
                              : 'hover:bg-slate-100'
                          }`}
                        >
                          {/* Star toggle button */}
                          <button
                            type="button"
                            onClick={(e) => handleToggleFav(e, a.code)}
                            title={a.isFavorite ? L('Fjern fra favoritter', 'Remove from favorites', 'Bỏ khỏi yêu thích') : L('Merk som favoritt', 'Mark as favorite', 'Đánh dấu yêu thích')}
                            className="mt-0.5 shrink-0 text-slate-400 hover:text-amber-600 transition"
                          >
                            <Star
                              size={14}
                              className={a.isFavorite ? 'fill-amber-400 text-amber-600' : ''}
                            />
                          </button>

                          <div className="min-w-0 flex-1">
                            <div className="flex items-center justify-between gap-2">
                              <div className="flex items-center gap-2 truncate">
                                <span className="font-mono font-bold text-[13px] text-blue-600 shrink-0">
                                  {a.code}
                                </span>
                                <span className="truncate text-[13px] font-medium text-slate-900">
                                  {a.name}
                                </span>
                              </div>
                              <div className="flex items-center gap-1.5 shrink-0">
                                {getMvaBadge(a.mva)}
                                {isSelected && <Check size={14} className="text-blue-600" />}
                              </div>
                            </div>
                            {(language === 'vi' ? a.help_vi : language === 'en' ? (a.help_en || a.help_no) : a.help_no) && (
                              <p className="line-clamp-1 text-[12px] text-slate-600 font-normal mt-0.5">
                                {language === 'vi' ? a.help_vi : language === 'en' ? (a.help_en || a.help_no) : a.help_no}
                              </p>
                            )}
                          </div>
                        </div>
                      );
                    })}
                  </div>
                ))
              )}
            </div>

            {/* Bottom Bar: Link to Kontoplan & Veiledning */}
            <div className="border-t border-slate-200 p-2 bg-slate-50 shrink-0 flex items-center justify-between">
              <button
                type="button"
                onClick={() => {
                  setIsOpen(false);
                  if (onOpenGuide) onOpenGuide(kind);
                  else window.dispatchEvent(new CustomEvent('open-account-guide', { detail: { kind } }));
                }}
                className="flex items-center gap-1.5 text-[12px] font-semibold text-blue-600 hover:underline"
              >
                <BookOpen size={13} />
                <span>{L('Åpne Kontoplan & veiledning', 'Open Chart of accounts & guidance', 'Mở Danh mục tài khoản & hướng dẫn')}</span>
              </button>
            </div>
          </div>,
          document.body
        )}
    </div>
  );
}
