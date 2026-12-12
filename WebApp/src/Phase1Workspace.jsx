import React, { useEffect, useId, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle2,
  ChevronDown,
  FileSpreadsheet,
  FileText,
  FileUp,
  Info,
  Paperclip,
  Plus,
  RefreshCw,
  Scale,
  Search,
  Sparkles,
  Trash2,
  X,
} from 'lucide-react';
import MigrationPanel from './MigrationPanel.jsx';
import WorkspaceInput from './WorkspaceInput.jsx';
import { balancedBadge, card, downloadFile, fill, formatDate, formatKr, inputClass, phase1Copy, primaryButton, secondaryButton, unbalancedBadge } from './phase1Copy.js';
import {
  BOOKKEEPING_TEMPLATES,
  TEMPLATE_GROUPS,
  getAvailableTemplates,
  searchTemplates,
  resolveBookkeepingTemplate,
  calculateInventoryAdjustment,
  calculateDepreciation,
  isValidBankAccountSelection,
} from './bookkeepingTemplates.js';

const toOre = value => {
  const cleaned = String(value ?? '').trim().replace(/\s/g, '').replace(',', '.');
  if (!cleaned) return 0;
  const parsed = Number(cleaned);
  return Number.isFinite(parsed) && parsed > 0 ? Math.round(parsed * 100) : NaN;
};
const kr = (language, ore) => formatKr(language, (ore ?? 0) / 100);
const readAsBase64 = file => new Promise((resolve, reject) => {
  const reader = new FileReader();
  reader.onload = () => resolve(reader.result.split(',')[1]);
  reader.onerror = reject;
  reader.readAsDataURL(file);
});
const blankLine = (debitAcc = '6000', creditAcc = '1920', amount = '') => ({
  id: `${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
  amount,
  debitAccount: debitAcc,
  creditAccount: creditAcc,
});
const blankPostering = (date, defaultDebit = '6000', defaultCredit = '1920') => ({
  id: `postering-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
  text: '',
  date,
  lines: [blankLine(defaultDebit, defaultCredit, '')],
});

function BookkeepingTemplateDropdown({
  L,
  language,
  companyProfile,
  chartOfAccounts,
  selectedTemplateId,
  onSelectTemplate,
  onClearTemplate,
}) {
  const P = L.p;
  const [isOpen, setIsOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState('');
  const [focusedIndex, setFocusedIndex] = useState(-1);
  const [alignRight, setAlignRight] = useState(true);
  const dropdownRef = useRef(null);
  const searchInputRef = useRef(null);

  const companyType = useMemo(() => {
    const raw = companyProfile?.companyType || (companyProfile?.businessForm === 'as' ? 'AS' : 'ENK') || 'ENK';
    return String(raw).toUpperCase() === 'AS' ? 'AS' : 'ENK';
  }, [companyProfile]);

  const availableTemplates = useMemo(() => {
    return getAvailableTemplates(companyType);
  }, [companyType]);

  const filteredTemplates = useMemo(() => {
    return searchTemplates(availableTemplates, searchQuery, language);
  }, [availableTemplates, searchQuery, language]);

  const selectedTemplate = useMemo(() => {
    return BOOKKEEPING_TEMPLATES.find((t) => t.id === selectedTemplateId) || null;
  }, [selectedTemplateId]);

  const groupedTemplates = useMemo(() => {
    return TEMPLATE_GROUPS.map((group) => ({
      ...group,
      items: filteredTemplates.filter((t) => t.group === group.id),
    })).filter((g) => g.items.length > 0);
  }, [filteredTemplates]);

  const flatItems = useMemo(() => {
    return groupedTemplates.flatMap((g) => g.items);
  }, [groupedTemplates]);

  useEffect(() => {
    const handleClickOutside = (e) => {
      if (dropdownRef.current && !dropdownRef.current.contains(e.target)) {
        setIsOpen(false);
      }
    };
    if (isOpen) {
      document.addEventListener('mousedown', handleClickOutside);
    }
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, [isOpen]);

  useEffect(() => {
    if (isOpen) {
      if (dropdownRef.current) {
        const el = dropdownRef.current;
        const rect = el.getBoundingClientRect();
        // The panel must stay inside the scrollable <main> area: any
        // part extending past its left edge is clipped by main's
        // overflow (and slides under the expanded sidebar). The old
        // heuristic (rect.right >= 340) right-aligned almost always,
        // so when the header wraps and the trigger sits at main's
        // left edge, the right-aligned panel overflowed and was cut.
        // Compare in getBoundingClientRect space throughout so the
        // Papir theme's zoom cannot skew the decision: the panel's
        // CSS width is scaled by the trigger's measured zoom factor.
        const main = el.closest('main');
        const bounds = main
          ? main.getBoundingClientRect()
          : { left: 0, right: window.innerWidth };
        const zoom = el.offsetWidth ? rect.width / el.offsetWidth : 1;
        const panelWidth = Math.min(
          (window.innerWidth >= 640 ? 420 : 340) * zoom,
          bounds.right - bounds.left
        );
        const fitsLeft = rect.left + panelWidth <= bounds.right;
        const fitsRight = rect.right - panelWidth >= bounds.left;
        if (fitsRight && !fitsLeft) {
          setAlignRight(true);
        } else if (fitsLeft && !fitsRight) {
          setAlignRight(false);
        } else {
          // Both sides fit (or neither): open toward the roomier side.
          setAlignRight(rect.right - bounds.left >= bounds.right - rect.left);
        }
      }
      setFocusedIndex(-1);
      setTimeout(() => searchInputRef.current?.focus(), 40);
    } else {
      setSearchQuery('');
    }
  }, [isOpen]);

  const handleKeyDown = (e) => {
    if (!isOpen) {
      if (e.key === 'ArrowDown' || e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        setIsOpen(true);
      }
      return;
    }

    if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      setIsOpen(false);
      return;
    }

    if (e.key === 'ArrowDown') {
      e.preventDefault();
      setFocusedIndex((prev) => (prev + 1 < flatItems.length ? prev + 1 : 0));
      return;
    }

    if (e.key === 'ArrowUp') {
      e.preventDefault();
      setFocusedIndex((prev) => (prev - 1 >= 0 ? prev - 1 : flatItems.length - 1));
      return;
    }

    if (e.key === 'Enter') {
      e.preventDefault();
      if (focusedIndex >= 0 && focusedIndex < flatItems.length) {
        chooseItem(flatItems[focusedIndex]);
      }
    }
  };

  const chooseItem = (template) => {
    onSelectTemplate(template);
    setIsOpen(false);
  };

  return (
    <div className="relative inline-block text-left" ref={dropdownRef} onKeyDown={handleKeyDown}>
      <div className="flex items-center gap-1.5">
        <button
          type="button"
          onClick={() => setIsOpen(!isOpen)}
          aria-haspopup="listbox"
          aria-expanded={isOpen}
          className="inline-flex items-center gap-2 rounded-lg border border-slate-300 bg-surface px-3 py-1.5 text-[12px] sm:text-[13px] font-medium text-slate-700 hover:bg-slate-50 transition shadow-sm focus:outline-none focus:ring-2 focus:ring-blue-500"
        >
          <Sparkles size={14} className="text-blue-600 shrink-0" />
          <span className="truncate max-w-[200px] sm:max-w-[260px]">
            {selectedTemplate
              ? (selectedTemplate.label[language] || selectedTemplate.label.no)
              : (P.chooseTemplate || 'Velg bokføringsmal')}
          </span>
          <span className="rounded bg-slate-100 px-1.5 py-0.5 text-[12px] font-bold text-slate-500 uppercase shrink-0">
            {companyType}
          </span>
          <ChevronDown size={13} className={`text-slate-400 transition-transform shrink-0 ${isOpen ? 'rotate-180' : ''}`} />
        </button>

        {selectedTemplate && (
          <button
            type="button"
            onClick={onClearTemplate}
            title={P.clearTemplate || 'Nullstill mal'}
            className="rounded p-1.5 text-slate-400 hover:text-slate-700 hover:bg-slate-100 transition"
          >
            <X size={14} />
          </button>
        )}
      </div>

      {isOpen && (
        <div
          role="listbox"
          className={`absolute mt-1.5 ${
            alignRight ? 'right-0' : 'left-0'
          } w-[340px] sm:w-[420px] max-w-[calc(100vw-2rem)] rounded-xl border border-slate-200 bg-surface shadow-2xl z-50 overflow-hidden text-slate-900`}
        >
          {/* Search box */}
          <div className="p-2.5 border-b border-slate-100 bg-slate-50/70">
            <div className="relative">
              <Search size={14} className="absolute left-2.5 top-1/2 -translate-y-1/2 text-slate-400" />
              <input
                ref={searchInputRef}
                type="text"
                value={searchQuery}
                onChange={(e) => {
                  setSearchQuery(e.target.value);
                  setFocusedIndex(0);
                }}
                placeholder={P.searchTemplate || 'Søk etter mal …'}
                className="w-full rounded-lg border border-slate-200 bg-surface pl-8 pr-3 py-1.5 text-[12px] text-slate-900 placeholder:text-slate-400 focus:outline-none focus:ring-2 focus:ring-blue-500"
              />
            </div>
          </div>

          {/* Scrollable list */}
          <div className="max-h-80 overflow-y-auto p-1 divide-y divide-slate-100">
            {groupedTemplates.length === 0 ? (
              <div className="p-4 text-center text-[12px] text-slate-400">
                {P.noTemplatesFound || 'Ingen maler matcher søket'}
              </div>
            ) : (
              groupedTemplates.map((group) => (
                <div key={group.id} className="py-1">
                  <div className="px-2.5 py-1 text-[12px] font-semibold tracking-wider text-slate-400 uppercase">
                    {group.label[language] || group.label.no}
                  </div>
                  {group.items.map((item) => {
                    const isSelected = selectedTemplateId === item.id;
                    const flatIdx = flatItems.indexOf(item);
                    const isFocused = flatIdx === focusedIndex;

                    return (
                      <button
                        key={item.id}
                        type="button"
                        role="option"
                        aria-selected={isSelected}
                        onClick={() => chooseItem(item)}
                        className={`w-full text-left rounded-lg px-2.5 py-2 text-[12px] transition flex flex-col gap-0.5 ${
                          isSelected
                            ? 'bg-blue-50 text-blue-900 font-medium'
                            : isFocused
                            ? 'bg-slate-100 text-slate-900'
                            : 'hover:bg-slate-50 text-slate-700'
                        }`}
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="font-medium text-slate-800 min-w-0 truncate">
                            {item.label[language] || item.label.no}
                          </span>
                          <span className="font-mono text-[12px] font-semibold text-slate-500 bg-slate-100 px-1.5 py-0.5 rounded shrink-0">
                            {item.debitAccount} / {item.creditAccount}
                          </span>
                        </div>
                        <p className="text-[12px] text-slate-500 line-clamp-1">
                          {item.description[language] || item.description.no}
                        </p>
                      </button>
                    );
                  })}
                </div>
              ))
            )}
          </div>
        </div>
      )}
    </div>
  );
}

function FreePostingPanel({
  L,
  language,
  accounts,
  chartOfAccounts,
  companyProfile,
  accountBalances,
  currentYear,
  onPostFreeEntry,
  onNavigatePurchases,
}) {
  const P = L.p;
  const fileInputRef = useRef(null);
  const amountInputRef = useRef(null);
  const shareholderInputRef = useRef(null);
  const inventoryInputRef = useRef(null);
  const depreciationInputRef = useRef(null);

  const allAccounts = useMemo(() => {
    return chartOfAccounts && chartOfAccounts.length > 0 ? chartOfAccounts : (accounts ?? []);
  }, [chartOfAccounts, accounts]);

  const sortedAccounts = useMemo(() => {
    return [...(allAccounts ?? [])].sort((a, b) => String(a.code).localeCompare(String(b.code)));
  }, [allAccounts]);

  const defaultDate = () => `${currentYear || new Date().getFullYear()}-${new Date().toISOString().slice(5, 10)}`;

  const [description, setDescription] = useState('');
  const [posteringer, setPosteringer] = useState(() => [blankPostering(defaultDate())]);
  const [attachments, setAttachments] = useState([]);
  const [isDragging, setIsDragging] = useState(false);
  const [bokforingTab, setBokforingTab] = useState('detaljer'); // 'detaljer' | 'oppsummering'
  const [isOpenPosting, setIsOpenPosting] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [posted, setPosted] = useState(null);

  // Smart template state
  const [selectedTemplateId, setSelectedTemplateId] = useState(null);
  const [activeNotice, setActiveNotice] = useState(null);
  const [activeWarnings, setActiveWarnings] = useState([]);
  const [shareholderName, setShareholderName] = useState('');
  const [inventoryCountValue, setInventoryCountValue] = useState('');
  const [depreciationAmount, setDepreciationAmount] = useState('');

  const selectedTemplate = useMemo(() => {
    return BOOKKEEPING_TEMPLATES.find((t) => t.id === selectedTemplateId) || null;
  }, [selectedTemplateId]);

  const availableBankAccounts = useMemo(() => {
    const fromProfile = companyProfile?.bankAccounts || [];
    if (fromProfile.length > 0) {
      // Only configured accounts that are actually valid bank accounts are
      // selectable — cash-coded or inactive entries are never offered (F-05).
      return fromProfile
        .filter((b) => b.accountCode && isValidBankAccountSelection(b.accountCode, companyProfile, sortedAccounts))
        .map((b) => ({ code: b.accountCode, name: b.name || 'Bankkonto' }));
    }
    return sortedAccounts.filter((a) => a.payment && String(a.code).startsWith('19') && a.code !== '1900' && a.code !== '1901' && a.code !== '1905');
  }, [companyProfile, sortedAccounts]);

  const applyTemplate = (template) => {
    setError('');
    setPosted(null);
    setSelectedTemplateId(template.id);

    const resolved = resolveBookkeepingTemplate(
      template,
      companyProfile,
      sortedAccounts,
      posteringer[0] || {},
      { language, currentYear }
    );

    setActiveNotice(resolved.notice);
    setActiveWarnings(resolved.warnings);
    setShareholderName('');
    setInventoryCountValue('');
    setDepreciationAmount('');

    let initialDebit = resolved.debitAccount;
    let initialCredit = resolved.creditAccount;

    setPosteringer([
      {
        id: `postering-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
        text: resolved.defaultText,
        date: resolved.date,
        lines: [blankLine(initialDebit, initialCredit, '')],
      },
    ]);

    if (template.kind === 'SIMPLE_AUTO') {
      setTimeout(() => amountInputRef.current?.focus(), 60);
    } else if (resolved.requiresShareholderIdentity) {
      setTimeout(() => shareholderInputRef.current?.focus(), 60);
    } else if (resolved.isGuidedInventory) {
      setTimeout(() => inventoryInputRef.current?.focus(), 60);
    } else if (resolved.isGuidedDepreciation) {
      setTimeout(() => depreciationInputRef.current?.focus(), 60);
    }
  };

  const clearTemplate = () => {
    setSelectedTemplateId(null);
    setActiveNotice(null);
    setActiveWarnings([]);
    setShareholderName('');
    setInventoryCountValue('');
    setDepreciationAmount('');
  };

  const inventoryAssetAccount = useMemo(() => {
    if (!selectedTemplate?.additionalRequirements?.includes('inventory_difference')) return null;
    return selectedTemplate.id === 'inventory-raw-materials'
      ? (sortedAccounts.some((a) => a.code === '1401') ? '1401' : (sortedAccounts.some((a) => a.code === '1400') ? '1400' : '1401'))
      : (sortedAccounts.some((a) => a.code === '1461') ? '1461' : (sortedAccounts.some((a) => a.code === '1460') ? '1460' : '1461'));
  }, [selectedTemplate, sortedAccounts]);

  const inventoryChangeAccount = useMemo(() => {
    if (!selectedTemplate?.additionalRequirements?.includes('inventory_difference')) return null;
    return selectedTemplate.id === 'inventory-raw-materials'
      ? (sortedAccounts.some((a) => a.code === '4090') ? '4090' : (sortedAccounts.some((a) => a.code === '4000') ? '4000' : '4090'))
      : (sortedAccounts.some((a) => a.code === '4390') ? '4390' : (sortedAccounts.some((a) => a.code === '4300') ? '4300' : '4390'));
  }, [selectedTemplate, sortedAccounts]);

  const depreciationAssetAccount = useMemo(() => {
    if (!selectedTemplate?.additionalRequirements?.includes('depreciation_amount')) return null;
    return selectedTemplate.id === 'depreciation-machinery' ? '1200' : '1250';
  }, [selectedTemplate]);

  const depreciationExpenseAccount = useMemo(() => {
    if (!selectedTemplate?.additionalRequirements?.includes('depreciation_amount')) return null;
    return selectedTemplate.id === 'depreciation-machinery'
      ? (sortedAccounts.some((a) => a.code === '6010') ? '6010' : '6000')
      : (sortedAccounts.some((a) => a.code === '6017') ? '6017' : '6000');
  }, [selectedTemplate, sortedAccounts]);

  // F-07: date-specific balances are cached per (company, account, posting
  // date) and every request carries a sequence number for its key. A late
  // response for an old date — or for a previously selected company — can
  // never overwrite the balance that belongs to the current selection.
  const [dateSpecificBalances, setDateSpecificBalances] = useState({});
  const balanceRequestSeq = useRef({});
  const balanceCacheKey = (account, date) =>
    `${companyProfile?.orgNumber || ''}|${account}|${date}`;
  const currentPostingDate = posteringer[0]?.date || new Date().toISOString().slice(0, 10);

  useEffect(() => {
    const targetAccount = inventoryAssetAccount || depreciationAssetAccount;
    if (!targetAccount) return;
    const postingDate = posteringer[0]?.date || new Date().toISOString().slice(0, 10);
    if (window.miniRegnskapBridge?.invoke) {
      const key = balanceCacheKey(targetAccount, postingDate);
      const seq = (balanceRequestSeq.current[key] || 0) + 1;
      balanceRequestSeq.current[key] = seq;
      window.miniRegnskapBridge.invoke('getAccountBalance', { account: targetAccount, date: postingDate })
        .then((res) => {
          if (res && typeof res.balance === 'number' && balanceRequestSeq.current[key] === seq) {
            setDateSpecificBalances((prev) => ({ ...prev, [key]: res.balance }));
          }
        })
        .catch(() => {});
    }
  }, [inventoryAssetAccount, depreciationAssetAccount, posteringer[0]?.date, companyProfile?.orgNumber]);

  const currentInventoryBookedBalance = useMemo(() => {
    if (!inventoryAssetAccount) return 0;
    const keyed = dateSpecificBalances[balanceCacheKey(inventoryAssetAccount, currentPostingDate)];
    if (keyed !== undefined) {
      return keyed;
    }
    return Number(accountBalances?.[inventoryAssetAccount] ?? 0);
  }, [inventoryAssetAccount, dateSpecificBalances, accountBalances, currentPostingDate, companyProfile?.orgNumber]);

  const currentAssetBookedBalance = useMemo(() => {
    if (!depreciationAssetAccount) return 0;
    const keyed = dateSpecificBalances[balanceCacheKey(depreciationAssetAccount, currentPostingDate)];
    if (keyed !== undefined) {
      return keyed;
    }
    return Number(accountBalances?.[depreciationAssetAccount] ?? 0);
  }, [depreciationAssetAccount, dateSpecificBalances, accountBalances, currentPostingDate, companyProfile?.orgNumber]);

  const inventoryDiffPreview = useMemo(() => {
    if (!selectedTemplate?.additionalRequirements?.includes('inventory_difference') || !inventoryAssetAccount || !inventoryChangeAccount) return null;
    if (!inventoryCountValue || isNaN(Number(inventoryCountValue.replace(/\s/g, '').replace(',', '.')))) return null;
    const counted = Number(inventoryCountValue.replace(/\s/g, '').replace(',', '.'));
    return calculateInventoryAdjustment({
      assetAccount: inventoryAssetAccount,
      changeAccount: inventoryChangeAccount,
      bookedBalance: currentInventoryBookedBalance,
      newCountedValue: counted,
    });
  }, [selectedTemplate, inventoryCountValue, currentInventoryBookedBalance, inventoryAssetAccount, inventoryChangeAccount]);

  const handleInventoryCountChange = (val) => {
    // The posting line is derived from the preview by the effect below, so a
    // balance that arrives after the count was typed still corrects the line.
    setInventoryCountValue(val);
  };

  // F-07: the posting line always follows the current inventory preview.
  // Previously the line was only recomputed inside the count input handler,
  // so a balance response that arrived afterwards — or a posting-date change
  // that fetched a different date's balance — left a stale amount in the
  // line while the preview showed the correct difference.
  useEffect(() => {
    if (!selectedTemplate?.additionalRequirements?.includes('inventory_difference')) return;
    const p = posteringer[0];
    const line = p?.lines?.[0];
    if (!p || !line) return;
    if (!inventoryDiffPreview) {
      if (line.amount !== '') updateLine(p.id, line.id, { amount: '' });
      return;
    }
    const next = {
      amount: String(inventoryDiffPreview.amount),
      debitAccount: inventoryDiffPreview.debitAccount,
      creditAccount: inventoryDiffPreview.creditAccount,
    };
    if (line.amount !== next.amount || line.debitAccount !== next.debitAccount || line.creditAccount !== next.creditAccount) {
      updateLine(p.id, line.id, next);
    }
    // Keyed on the preview only: the preview already captures count, balance,
    // account and date changes. updateLine identity changes every render.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [inventoryDiffPreview]);

  const depreciationPreview = useMemo(() => {
    if (!selectedTemplate?.additionalRequirements?.includes('depreciation_amount') || !depreciationAssetAccount || !depreciationExpenseAccount) return null;
    if (!depreciationAmount || isNaN(Number(depreciationAmount.replace(/\s/g, '').replace(',', '.')))) return null;
    const dep = Number(depreciationAmount.replace(/\s/g, '').replace(',', '.'));
    return calculateDepreciation({
      assetAccount: depreciationAssetAccount,
      expenseAccount: depreciationExpenseAccount,
      bookedBalance: currentAssetBookedBalance,
      depreciationAmount: dep,
    });
  }, [selectedTemplate, depreciationAmount, currentAssetBookedBalance, depreciationAssetAccount, depreciationExpenseAccount]);

  const handleDepreciationAmountChange = (val) => {
    // The posting line is derived from the preview by the effect below.
    setDepreciationAmount(val);
  };

  // F-06/F-07: the posting line always follows the current depreciation
  // preview, including when the date-specific book value arrives after the
  // amount was typed.
  useEffect(() => {
    if (!selectedTemplate?.additionalRequirements?.includes('depreciation_amount')) return;
    const p = posteringer[0];
    const line = p?.lines?.[0];
    if (!p || !line) return;
    if (!depreciationPreview) {
      if (line.amount !== '') updateLine(p.id, line.id, { amount: '' });
      return;
    }
    const next = depreciationPreview.valid
      ? {
          amount: String(depreciationPreview.amount),
          debitAccount: depreciationPreview.debitAccount,
          creditAccount: depreciationPreview.creditAccount,
        }
      : { amount: String(depreciationPreview.amount) };
    if (
      line.amount !== next.amount ||
      (next.debitAccount && (line.debitAccount !== next.debitAccount || line.creditAccount !== next.creditAccount))
    ) {
      updateLine(p.id, line.id, next);
    }
    // Keyed on the preview only, for the same reason as the inventory effect.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [depreciationPreview]);

  const handleFilesChosen = (chosenFiles) => {
    if (!chosenFiles?.length) return;
    const valid = Array.from(chosenFiles).filter((f) => {
      const isAllowed = /\.(pdf|png|jpe?g)$/i.test(f.name);
      const isUnderLimit = f.size <= 25 * 1024 * 1024;
      return isAllowed && isUnderLimit;
    });
    setAttachments((prev) => [
      ...prev,
      ...valid.map((file) => ({
        id: `${file.name}-${Date.now()}-${Math.random()}`,
        file,
        name: file.name,
        size: file.size,
      })),
    ]);
  };

  const removeAttachment = (id) => {
    setAttachments((prev) => prev.filter((a) => a.id !== id));
  };

  const updatePostering = (pId, patch) => {
    setPosted(null);
    setPosteringer((curr) => curr.map((p) => (p.id === pId ? { ...p, ...patch } : p)));
  };

  const updateLine = (pId, lineId, patch) => {
    setPosted(null);
    setPosteringer((curr) =>
      curr.map((p) => {
        if (p.id !== pId) return p;
        return {
          ...p,
          lines: p.lines.map((l) => (l.id === lineId ? { ...l, ...patch } : l)),
        };
      })
    );
  };

  const addLine = (pId) => {
    setPosted(null);
    setPosteringer((curr) =>
      curr.map((p) => {
        if (p.id !== pId) return p;
        return {
          ...p,
          lines: [...p.lines, blankLine('6000', '1920', '')],
        };
      })
    );
  };

  const removeLine = (pId, lineId) => {
    setPosted(null);
    setPosteringer((curr) =>
      curr.map((p) => {
        if (p.id !== pId) return p;
        if (p.lines.length <= 1) return p;
        return {
          ...p,
          lines: p.lines.filter((l) => l.id !== lineId),
        };
      })
    );
  };

  const addPostering = () => {
    setPosted(null);
    setPosteringer((curr) => [...curr, blankPostering(defaultDate())]);
  };

  const removePostering = (pId) => {
    setPosted(null);
    if (posteringer.length <= 1) {
      setPosteringer([blankPostering(defaultDate())]);
      return;
    }
    setPosteringer((curr) => curr.filter((p) => p.id !== pId));
  };

  // Convert Fiken-style matched lines into double-entry postings across all posteringer
  const derivedPostings = useMemo(() => {
    const list = [];
    posteringer.forEach((p, pIdx) => {
      p.lines.forEach((l) => {
        const ore = toOre(l.amount);
        if (Number.isFinite(ore) && ore > 0) {
          if (l.debitAccount) {
            list.push({
              posteringId: p.id,
              posteringIndex: pIdx,
              date: p.date,
              account: l.debitAccount,
              debit: String(ore / 100),
              credit: '',
              amountOre: ore,
              lineText: (p.text || description || '').trim(),
            });
          }
          if (l.creditAccount) {
            list.push({
              posteringId: p.id,
              posteringIndex: pIdx,
              date: p.date,
              account: l.creditAccount,
              debit: '',
              credit: String(ore / 100),
              amountOre: -ore,
              lineText: (p.text || description || '').trim(),
            });
          }
        }
      });
    });
    return list;
  }, [posteringer, description]);

  // Totals per postering
  const posteringTotals = useMemo(() => {
    return posteringer.map((p) => {
      let sumTil = 0;
      let sumFra = 0;
      p.lines.forEach((l) => {
        const ore = toOre(l.amount);
        if (Number.isFinite(ore) && ore > 0) {
          if (l.debitAccount) sumTil += ore;
          if (l.creditAccount) sumFra += ore;
        }
      });
      return {
        id: p.id,
        sumTil,
        sumFra,
        balanced: sumTil > 0 && sumTil === sumFra,
      };
    });
  }, [posteringer]);

  const totalSumTil = useMemo(() => posteringTotals.reduce((a, b) => a + b.sumTil, 0), [posteringTotals]);
  const totalSumFra = useMemo(() => posteringTotals.reduce((a, b) => a + b.sumFra, 0), [posteringTotals]);
  const allBalanced = posteringTotals.length > 0 && posteringTotals.every((pt) => pt.balanced);

  // Account summary for bokføring tab
  const accountSummary = useMemo(() => {
    const map = {};
    derivedPostings.forEach((p) => {
      if (!map[p.account]) {
        const accObj = sortedAccounts.find((a) => a.code === p.account);
        map[p.account] = { account: p.account, name: accObj?.name || '', inn: 0, ut: 0, sum: 0 };
      }
      if (p.amountOre > 0) {
        map[p.account].inn += p.amountOre;
      } else {
        map[p.account].ut += Math.abs(p.amountOre);
      }
      map[p.account].sum += p.amountOre;
    });
    return Object.values(map);
  }, [derivedPostings, sortedAccounts]);

  const submit = async () => {
    setError('');
    setPosted(null);

    // Controlled validations
    if (selectedTemplate?.blockedFromDirectPosting) {
      const msg = selectedTemplate.redirectMessage?.[language] || selectedTemplate.redirectMessage?.no || 'Denne handlingen kan ikke bokføres som fri postering.';
      setError(msg);
      return;
    }

    if (selectedTemplate?.additionalRequirements?.includes('shareholder_identity')) {
      if (!shareholderName.trim()) {
        setError(
          language === 'en'
            ? 'Please provide shareholder name or identity.'
            : language === 'vi'
            ? 'Vui lòng nhập tên hoặc thông tin cổ đông.'
            : 'Vennligst oppgi aksjonærens navn eller identitet.'
        );
        return;
      }
    }

    if (selectedTemplate?.additionalRequirements?.includes('second_bank_account')) {
      const line = posteringer[0]?.lines?.[0];
      if (line && line.debitAccount && line.creditAccount && line.debitAccount === line.creditAccount) {
        setError(
          language === 'en'
            ? 'Receiving and sending bank accounts cannot be the same.'
            : language === 'vi'
            ? 'Tài khoản nhận và chuyển không được trùng nhau.'
            : 'Mottakerkonto og avsenderkonto kan ikke være samme bankkonto.'
        );
        return;
      }
    }

    // F-05: a template bank leg must be a real, configured business bank
    // account at submit time — never cash (1900/1901/1905), never an account
    // outside the company's configured bank accounts, never an inactive one.
    // This re-validates the actual line being posted, so a stale resolver
    // result or a manual edit of the bank line cannot slip through.
    if (selectedTemplate && (selectedTemplate.debitAccount === 'BANK' || selectedTemplate.creditAccount === 'BANK')) {
      const line = posteringer[0]?.lines?.[0];
      const bankLegAccount = selectedTemplate.debitAccount === 'BANK' ? line?.debitAccount : line?.creditAccount;
      if (!isValidBankAccountSelection(bankLegAccount, companyProfile, sortedAccounts)) {
        setError(
          language === 'en'
            ? 'Select a valid business bank account. Cash accounts and accounts that are not configured bank accounts cannot be used as the bank in a template.'
            : language === 'vi'
            ? 'Vui lòng chọn tài khoản ngân hàng doanh nghiệp hợp lệ. Tài khoản tiền mặt và tài khoản chưa được cấu hình là ngân hàng không dùng được làm phía ngân hàng trong mẫu.'
            : 'Velg en gyldig bankkonto for foretaket. Kontantkontoer og kontoer som ikke er konfigurert som bankkontoer kan ikke brukes som bank i en mal.'
        );
        return;
      }
    }

    if (selectedTemplate?.additionalRequirements?.includes('inventory_difference')) {
      if (attachments.length === 0) {
        setError(
          language === 'en'
            ? 'Physical stocktaking list is required as attachment for inventory adjustments.'
            : language === 'vi'
            ? 'Biên bản kiểm kê kho là chứng từ bắt buộc đính kèm.'
            : 'Varetellingsliste er påkrevd som bilagsdokumentasjon ved justering av varelager.'
        );
        return;
      }
      const ore = toOre(posteringer[0]?.lines?.[0]?.amount);
      if (!Number.isFinite(ore) || ore <= 0) {
        setError(
          language === 'en'
            ? 'No inventory change to post (difference is 0 NOK).'
            : language === 'vi'
            ? 'Không có chênh lệch tồn kho để ghi sổ (chênh lệch là 0 kr).'
            : 'Ingen beholdningsendring å bokføre (differanse er 0 kr).'
        );
        return;
      }
    }

    if (selectedTemplate?.additionalRequirements?.includes('depreciation_amount')) {
      const depNum = Number(depreciationAmount.replace(/\s/g, '').replace(',', '.'));
      if (currentAssetBookedBalance <= 0) {
        setError(
          language === 'en'
            ? 'Asset is fully depreciated (carrying value is 0 kr).'
            : language === 'vi'
            ? 'Tài sản đã khấu hao hết (giá trị còn lại là 0 kr).'
            : 'Eiendelen er allerede fullt avskrevet (bokført restverdi er 0 kr).'
        );
        return;
      }
      if (depNum > currentAssetBookedBalance) {
        setError(
          language === 'en'
            ? 'Depreciation amount cannot exceed carrying value.'
            : language === 'vi'
            ? 'Số tiền khấu hao không được vượt quá giá trị còn lại.'
            : `Avskrivningsbeløpet kan ikke overstige bokført restverdi (${currentAssetBookedBalance} kr).`
        );
        return;
      }
    }

    // Validate each postering
    for (let i = 0; i < posteringer.length; i++) {
      const p = posteringer[i];
      const pText = (p.text || description || '').trim();
      if (!pText) {
        setError(posteringer.length > 1 ? `Postering ${i + 1}: Vennligst oppgi en tekst.` : (P.needMemo || 'Vennligst oppgi en tekst for posteringen.'));
        return;
      }
      const pTotal = posteringTotals.find((pt) => pt.id === p.id);
      if (!pTotal || !pTotal.balanced) {
        setError(posteringer.length > 1 ? `Postering ${i + 1}: Debet og kredit må være i balanse.` : 'Debet og kredit må være i balanse.');
        return;
      }
    }

    if (!onPostFreeEntry) {
      setError(L.native);
      return;
    }
    setBusy(true);
    try {
      const preparedFiles = await Promise.all(
        attachments.map(async (a) => ({
          name: a.name,
          contentBase64: await readAsBase64(a.file),
        }))
      );

      // F-05/F-06/F-07: guided template postings are revalidated at submit
      // time against a freshly fetched, date-specific balance, and carry a
      // `guided` context that the Swift bridge revalidates once more against
      // the authoritative ledger inside the repository commit. A stale
      // preview can therefore never become a persisted journal.
      let guidedPayload;
      let guidedPostingsOverride = null;
      if (selectedTemplate?.additionalRequirements?.includes('inventory_difference')) {
        const postingDate = posteringer[0]?.date || new Date().toISOString().slice(0, 10);
        const countedNum = Number(String(inventoryCountValue).replace(/\s/g, '').replace(',', '.'));
        let bookedBalance = currentInventoryBookedBalance;
        if (window.miniRegnskapBridge?.invoke) {
          const res = await window.miniRegnskapBridge.invoke('getAccountBalance', { account: inventoryAssetAccount, date: postingDate });
          if (!res || typeof res.balance !== 'number') {
            throw new Error(
              language === 'en'
                ? 'Could not fetch the current inventory balance. Posting was cancelled.'
                : language === 'vi'
                ? 'Không lấy được số dư tồn kho hiện tại. Đã hủy ghi sổ.'
                : 'Kunne ikke hente gjeldende lagersaldo. Bokføringen ble avbrutt.'
            );
          }
          bookedBalance = res.balance;
        }
        const calc = calculateInventoryAdjustment({
          assetAccount: inventoryAssetAccount,
          changeAccount: inventoryChangeAccount,
          bookedBalance,
          newCountedValue: countedNum,
        });
        if (calc.action === 'none' || !(calc.amount > 0)) {
          throw new Error(
            language === 'en'
              ? 'No inventory change to post (difference is 0 NOK).'
              : language === 'vi'
              ? 'Không có chênh lệch tồn kho để ghi sổ (chênh lệch là 0 kr).'
              : 'Ingen beholdningsendring å bokføre (differanse er 0 kr).'
          );
        }
        guidedPostingsOverride = [
          { account: calc.debitAccount, debit: String(calc.amount), credit: '' },
          { account: calc.creditAccount, debit: '', credit: String(calc.amount) },
        ];
        guidedPayload = {
          kind: 'inventory',
          templateID: selectedTemplate.id,
          assetAccount: inventoryAssetAccount,
          changeAccount: inventoryChangeAccount,
          countedOre: Math.round(countedNum * 100),
          orgNumber: companyProfile?.orgNumber || undefined,
        };
      } else if (selectedTemplate?.additionalRequirements?.includes('depreciation_amount')) {
        const postingDate = posteringer[0]?.date || new Date().toISOString().slice(0, 10);
        const depNum = Number(String(depreciationAmount).replace(/\s/g, '').replace(',', '.'));
        let bookedBalance = currentAssetBookedBalance;
        if (window.miniRegnskapBridge?.invoke) {
          const res = await window.miniRegnskapBridge.invoke('getAccountBalance', { account: depreciationAssetAccount, date: postingDate });
          if (!res || typeof res.balance !== 'number') {
            throw new Error(
              language === 'en'
                ? 'Could not fetch the current book value. Posting was cancelled.'
                : language === 'vi'
                ? 'Không lấy được giá trị còn lại hiện tại. Đã hủy ghi sổ.'
                : 'Kunne ikke hente gjeldende bokførte verdi. Bokføringen ble avbrutt.'
            );
          }
          bookedBalance = res.balance;
        }
        if (!(bookedBalance > 0)) {
          throw new Error(
            language === 'en'
              ? 'Asset is fully depreciated (carrying value is 0 kr).'
              : language === 'vi'
              ? 'Tài sản đã khấu hao hết (giá trị còn lại là 0 kr).'
              : 'Eiendelen er allerede fullt avskrevet (bokført restverdi er 0 kr).'
          );
        }
        if (!(depNum > 0) || depNum > bookedBalance) {
          throw new Error(
            language === 'en'
              ? 'Depreciation amount cannot exceed carrying value.'
              : language === 'vi'
              ? 'Số tiền khấu hao không được vượt quá giá trị còn lại.'
              : `Avskrivningsbeløpet kan ikke overstige bokført restverdi (${bookedBalance} kr).`
          );
        }
        guidedPayload = {
          kind: 'depreciation',
          templateID: selectedTemplate.id,
          assetAccount: depreciationAssetAccount,
          changeAccount: depreciationExpenseAccount,
          orgNumber: companyProfile?.orgNumber || undefined,
        };
      } else if (selectedTemplate && (selectedTemplate.debitAccount === 'BANK' || selectedTemplate.creditAccount === 'BANK')) {
        const line = posteringer[0]?.lines?.[0];
        guidedPayload = {
          kind: 'bank',
          templateID: selectedTemplate.id,
          bankAccount: selectedTemplate.debitAccount === 'BANK' ? line?.debitAccount : line?.creditAccount,
          orgNumber: companyProfile?.orgNumber || undefined,
        };
      }

      let lastSaved = null;
      const savedNumbers = [];

      for (let i = 0; i < posteringer.length; i++) {
        const p = posteringer[i];
        const pPostings = [];
        if (i === 0 && guidedPostingsOverride) {
          pPostings.push(...guidedPostingsOverride);
        } else {
          p.lines.forEach((l) => {
            const ore = toOre(l.amount);
            if (Number.isFinite(ore) && ore > 0) {
              if (l.debitAccount) {
                pPostings.push({ account: l.debitAccount, debit: String(ore / 100), credit: '' });
              }
              if (l.creditAccount) {
                pPostings.push({ account: l.creditAccount, debit: '', credit: String(ore / 100) });
              }
            }
          });
        }

        const saved = await onPostFreeEntry({
          date: p.date,
          memo: (p.text || description).trim(),
          reference: description.trim(),
          postings: pPostings,
          files: i === 0 ? preparedFiles : [],
          guided: i === 0 ? guidedPayload : undefined,
        });
        lastSaved = saved;
        if (saved?.number) savedNumbers.push(`#${saved.number}`);
      }

      setPosted({
        ...lastSaved,
        number: savedNumbers.length > 1 ? savedNumbers.join(', ') : lastSaved?.number,
      });
      setDescription('');
      setAttachments([]);
      setPosteringer([blankPostering(defaultDate())]);
      setSelectedTemplateId(null);
      setActiveNotice(null);
      setActiveWarnings([]);
      setShareholderName('');
      setInventoryCountValue('');
      setDepreciationAmount('');
    } catch (failure) {
      setError(failure.message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-6">
      {/* Title */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200 pb-3">
        <div className="flex items-center gap-2.5">
          <div className="rounded-lg bg-blue-50 p-2 text-blue-600 border border-blue-200/50">
            <Scale size={20} />
          </div>
          <div>
            <h1 className="text-xl font-bold tracking-tight text-slate-900">Fri postering</h1>
            <p className="mt-0.5 text-xs text-slate-500">
              {P.intro || "Manuelle bilag og frie posteringer med bilagsvedlegg."}
            </p>
          </div>
        </div>

        {/* Searchable grouped template dropdown */}
        <BookkeepingTemplateDropdown
          L={L}
          language={language}
          companyProfile={companyProfile}
          chartOfAccounts={sortedAccounts}
          selectedTemplateId={selectedTemplateId}
          onSelectTemplate={applyTemplate}
          onClearTemplate={clearTemplate}
        />
      </div>

      {error && (
        <p role="alert" className="flex items-center gap-2 rounded-xl border border-rose-200 bg-rose-50 p-3.5 text-sm text-rose-700">
          <AlertTriangle size={16} className="shrink-0" />
          {error}
        </p>
      )}

      {posted && (
        <p role="status" className="flex items-center gap-2 rounded-xl border border-emerald-200 bg-emerald-50 p-3.5 text-sm text-emerald-800 shadow-sm">
          <CheckCircle2 size={16} className="shrink-0 text-emerald-600" />
          {fill(P.posted, [posted.number, formatDate(language, posted.date)])}
        </p>
      )}

      {/* Contextual Notice */}
      {activeNotice && (
        <div className="flex items-start gap-2.5 rounded-xl border border-blue-200 bg-blue-50/80 p-3 text-[13px] text-blue-900 leading-relaxed shadow-sm">
          <Info size={16} className="shrink-0 mt-0.5 text-blue-600" />
          <div className="flex-1">{activeNotice}</div>
        </div>
      )}

      {/* Warnings Banner */}
      {activeWarnings.length > 0 && (
        <div className="flex items-start gap-2.5 rounded-xl border border-amber-200 bg-amber-50 p-3 text-[13px] text-amber-900 leading-relaxed shadow-sm">
          <AlertTriangle size={16} className="shrink-0 mt-0.5 text-amber-600" />
          <div className="space-y-1 flex-1">
            {activeWarnings.map((w, wIdx) => (
              <div key={wIdx}>{w}</div>
            ))}
          </div>
        </div>
      )}

      {/* Blocked Template Redirect Banner */}
      {selectedTemplate?.blockedFromDirectPosting && (
        <div className="rounded-xl border border-rose-300 bg-rose-50/90 p-4 space-y-3 shadow-sm">
          <div className="flex items-start gap-3">
            <AlertTriangle size={20} className="shrink-0 mt-0.5 text-rose-600" />
            <div className="space-y-1.5 flex-1">
              <h4 className="text-sm font-semibold text-rose-950">
                {language === 'en'
                  ? 'Direct posting blocked – use Purchases'
                  : language === 'vi'
                  ? 'Bút toán trực tiếp bị chặn – hãy vào Mua hàng'
                  : 'Fripostering sperret – bruk Kjøp'}
              </h4>
              <p className="text-[13px] text-rose-800 leading-relaxed">
                {selectedTemplate.redirectMessage?.[language] || selectedTemplate.redirectMessage?.no}
              </p>
            </div>
          </div>
          {onNavigatePurchases && (
            <div className="pl-8 pt-1">
              <button
                type="button"
                onClick={onNavigatePurchases}
                className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-lg bg-rose-600 hover:bg-rose-700 text-white text-xs font-semibold shadow-sm transition"
              >
                {language === 'en' ? 'Go to Purchases →' : language === 'vi' ? 'Đến phần Mua hàng →' : 'Gå til Kjøp →'}
              </button>
            </div>
          )}
        </div>
      )}

      {/* Controlled: Shareholder Identity */}
      {selectedTemplate?.additionalRequirements?.includes('shareholder_identity') && (
        <div className="rounded-xl border border-indigo-200 bg-indigo-50/60 p-4 space-y-2">
          <label className="block text-[13px] font-semibold text-indigo-950">
            {P.shareholderName || 'Aksjonærens navn / identitet'} *
          </label>
          <input
            ref={shareholderInputRef}
            type="text"
            placeholder={P.shareholderNamePlaceholder || 'F.eks. Ola Nordmann'}
            value={shareholderName}
            onChange={(e) => {
              const val = e.target.value;
              setShareholderName(val);
              const baseText = selectedTemplate.defaultText[language] || selectedTemplate.defaultText.no;
              updatePostering(posteringer[0]?.id, {
                text: val.trim() ? `${baseText} – ${val.trim()}` : baseText,
              });
            }}
            className={inputClass}
          />
          <p className="text-[12px] text-indigo-800">
            {language === 'en'
              ? 'Shareholder loans require explicit documentation and review under Section 10-11.'
              : language === 'vi'
              ? 'Khoản vay cổ đông yêu cầu ghi rõ danh tính và chứng từ theo quy định.'
              : 'Dokumentasjon og identifisering av aksjonær kreves ved bokføring av aksjonærlån (§ 10-11).'}
          </p>
        </div>
      )}

      {/* Controlled: Own Bank Transfer Selection */}
      {selectedTemplate?.additionalRequirements?.includes('second_bank_account') && (
        <div className="rounded-xl border border-slate-200 bg-slate-50 p-4 space-y-3">
          <h3 className="text-[13px] font-semibold text-slate-800">
            {language === 'en' ? 'Select bank accounts' : language === 'vi' ? 'Chọn tài khoản ngân hàng' : 'Velg bankkontoer for overføring'}
          </h3>
          <div className="grid gap-3 sm:grid-cols-2">
            <div>
              <label className="block text-[13px] font-medium text-slate-600 mb-1">
                {P.receivingBank || 'Til bankkonto (Debet)'}
              </label>
              <select
                value={posteringer[0]?.lines[0]?.debitAccount || ''}
                onChange={(e) => updateLine(posteringer[0]?.id, posteringer[0]?.lines[0]?.id, { debitAccount: e.target.value })}
                className={inputClass}
              >
                <option value="">{P.choose || 'Velg konto'}…</option>
                {availableBankAccounts.map((b) => (
                  <option key={b.code} value={b.code}>
                    {b.code} · {b.name}
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label className="block text-[13px] font-medium text-slate-600 mb-1">
                {P.sendingBank || 'Fra bankkonto (Kredit)'}
              </label>
              <select
                value={posteringer[0]?.lines[0]?.creditAccount || ''}
                onChange={(e) => updateLine(posteringer[0]?.id, posteringer[0]?.lines[0]?.id, { creditAccount: e.target.value })}
                className={inputClass}
              >
                <option value="">{P.choose || 'Velg konto'}…</option>
                {availableBankAccounts.map((b) => (
                  <option key={b.code} value={b.code}>
                    {b.code} · {b.name}
                  </option>
                ))}
              </select>
            </div>
          </div>
        </div>
      )}

      {/* Guided: Inventory Difference Calculator */}
      {selectedTemplate?.additionalRequirements?.includes('inventory_difference') && (
        <div className="rounded-xl border border-emerald-200 bg-emerald-50/40 p-4 space-y-3">
          <div className="flex items-center justify-between">
            <h3 className="text-[14px] font-semibold text-emerald-950 flex items-center gap-2">
              <Scale size={16} className="text-emerald-700" />
              {language === 'en' ? 'Guided Inventory Calculation' : language === 'vi' ? 'Tính toán chênh lệch tồn kho' : 'Beregning av varelagerendring'}
            </h3>
            <span className="text-[12px] font-mono text-emerald-800 bg-emerald-100/70 px-2 py-0.5 rounded font-medium">
              31.12.{currentYear}
            </span>
          </div>

          <div className="grid gap-4 sm:grid-cols-2 text-[13px]">
            <div className="rounded-lg bg-surface p-3 border border-emerald-200/60 shadow-sm">
              <span className="text-[12px] font-medium text-slate-500 block">
                {P.currentBookedBalance || 'Gjeldende bokført saldo'}:
              </span>
              <span className="text-[16px] font-mono font-bold text-slate-800">
                {formatKr(language, currentInventoryBookedBalance)}
              </span>
            </div>

            <div>
              <label className="block text-[13px] font-medium text-slate-600 mb-1">
                {P.newCountedValue || 'Ny telt varelagerverdi (kr)'} *
              </label>
              <input
                ref={inventoryInputRef}
                type="text"
                inputMode="decimal"
                placeholder="F.eks. 22000"
                value={inventoryCountValue}
                onChange={(e) => handleInventoryCountChange(e.target.value)}
                className={`${inputClass} font-mono`}
              />
            </div>
          </div>

          {inventoryDiffPreview && (
            <div className={`p-2.5 rounded-lg text-[12px] flex items-center justify-between ${
              inventoryDiffPreview.difference === 0 ? 'bg-slate-100 text-slate-700' : 'bg-emerald-100/80 text-emerald-900 font-medium'
            }`}>
              <span>{inventoryDiffPreview.explanation}</span>
              <span className="font-mono font-bold">
                {inventoryDiffPreview.difference > 0 ? '+' : ''}{formatKr(language, inventoryDiffPreview.difference)}
              </span>
            </div>
          )}

          <p className="text-[12px] text-emerald-800 flex items-center gap-1.5 pt-1">
            <FileText size={13} className="shrink-0" />
            {P.inventoryCountAttachmentRequired || 'Varetellingsliste er påkrevd som bilagsvedlegg.'}
          </p>
        </div>
      )}

      {/* Guided: Depreciation Calculator */}
      {selectedTemplate?.additionalRequirements?.includes('depreciation_amount') && (
        <div className="rounded-xl border border-purple-200 bg-purple-50/40 p-4 space-y-3">
          <div className="flex items-center justify-between">
            <h3 className="text-[14px] font-semibold text-purple-950 flex items-center gap-2">
              <Scale size={16} className="text-purple-700" />
              {language === 'en' ? 'Guided Depreciation Calculation' : language === 'vi' ? 'Tính toán khấu hao' : 'Beregning av årlig avskrivning'}
            </h3>
            <span className="text-[12px] font-mono text-purple-800 bg-purple-100/70 px-2 py-0.5 rounded font-medium">
              31.12.{currentYear}
            </span>
          </div>

          <div className="grid gap-4 sm:grid-cols-2 text-[13px]">
            <div className="rounded-lg bg-surface p-3 border border-purple-200/60 shadow-sm">
              <span className="text-[12px] font-medium text-slate-500 block">
                {P.currentBookedBalance || 'Gjeldende bokført saldo'}:
              </span>
              <span className="text-[16px] font-mono font-bold text-slate-800">
                {formatKr(language, currentAssetBookedBalance)}
              </span>
            </div>

            <div>
              <label className="block text-[13px] font-medium text-slate-600 mb-1">
                {P.annualDepreciationAmount || 'Årets avskrivningsbeløp (kr)'} *
              </label>
              <input
                ref={depreciationInputRef}
                type="text"
                inputMode="decimal"
                placeholder="F.eks. 10000"
                value={depreciationAmount}
                onChange={(e) => handleDepreciationAmountChange(e.target.value)}
                className={`${inputClass} font-mono`}
              />
            </div>
          </div>

          {depreciationPreview && (
            <div className={`p-2.5 rounded-lg text-[12px] flex items-center justify-between ${
              depreciationPreview.valid ? 'bg-purple-100/80 text-purple-900 font-medium' : 'bg-rose-100 text-rose-800 font-medium'
            }`}>
              <span>{depreciationPreview.error || depreciationPreview.explanation}</span>
              {depreciationPreview.valid && (
                <span className="text-[12px] text-purple-700">
                  {P.remainingCarryingValue || 'Restverdi'}: <strong>{formatKr(language, depreciationPreview.remainingBalance)}</strong>
                </span>
              )}
            </div>
          )}
        </div>
      )}

      {/* Row 1: Detaljer (Left) & Dokumentasjon (Right) */}
      <div className="grid gap-6 md:grid-cols-2">
        {/* Card 1: Detaljer */}
        <section className={`${card} p-5 sm:p-6 space-y-3`}>
          <h2 className="text-[15px] font-semibold text-slate-900">Detaljer</h2>
          <div>
            <label className="block text-[13px] font-medium text-slate-600 mb-1.5">
              Beskrivelse (valgfri)
            </label>
            <input
              type="text"
              placeholder="Beskrivelse (valgfri)"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              className={inputClass}
            />
          </div>
        </section>

        {/* Card 2: Dokumentasjon */}
        <section className={`${card} p-5 sm:p-6 space-y-3`}>
          <h2 className="text-[15px] font-semibold text-slate-900">Dokumentasjon</h2>
          <p className="text-[13px] text-slate-500 leading-relaxed">
            Legg ved dokumentasjon på fri-posteringen (som kvittering eller faktura)
          </p>
          <p className="text-[12px] text-slate-400">
            Dra og slipp filer, lim inn, last opp eller hent fra innboks
          </p>

          <div className="flex flex-wrap items-center gap-2 pt-1">
            <button
              type="button"
              className={secondaryButton}
              onClick={() => fileInputRef.current?.click()}
            >
              <FileUp size={14} />
              Last opp
            </button>
            <input
              ref={fileInputRef}
              type="file"
              multiple
              accept=".pdf,.png,.jpg,.jpeg"
              className="sr-only"
              onChange={(e) => handleFilesChosen(e.target.files)}
            />
          </div>

          {attachments.length > 0 && (
            <div className="space-y-1.5 pt-2">
              {attachments.map((att) => (
                <div key={att.id} className="flex items-center justify-between rounded-lg border border-slate-200 bg-slate-50/60 p-2 text-[12px]">
                  <span className="truncate text-slate-700 font-medium">{att.name}</span>
                  <button
                    type="button"
                    onClick={() => removeAttachment(att.id)}
                    className="p-1 text-slate-400 hover:text-rose-600"
                  >
                    <Trash2 size={13} />
                  </button>
                </div>
              ))}
            </div>
          )}
        </section>
      </div>

      {/* Postering Cards */}
      {posteringer.map((p, idx) => {
        const pTotal = posteringTotals.find((pt) => pt.id === p.id) || { sumTil: 0, sumFra: 0, balanced: false };
        const cardTitle = posteringer.length > 1 ? `Postering ${idx + 1}` : 'Postering';

        return (
          <section key={p.id} className={`${card} p-5 sm:p-6 space-y-4`}>
            <div className="flex items-center justify-between border-b border-slate-100 pb-3">
              <h2 className="text-[16px] font-semibold text-slate-900">{cardTitle}</h2>
              <button
                type="button"
                onClick={() => removePostering(p.id)}
                className="inline-flex items-center gap-1.5 text-[12px] font-medium text-slate-500 hover:text-rose-600 transition"
              >
                <Trash2 size={13} />
                Fjern postering
              </button>
            </div>

            {/* Tekst and Dato row */}
            <div className="grid gap-4 sm:grid-cols-[minmax(0,1fr)_260px]">
              <div>
                <label className="block text-[13px] font-medium text-slate-600 mb-1">
                  Tekst
                </label>
                <input
                  type="text"
                  placeholder="Tekst til posteringen"
                  value={p.text}
                  onChange={(e) => updatePostering(p.id, { text: e.target.value })}
                  className={inputClass}
                />
              </div>
              <div>
                <label className="block text-[13px] font-medium text-slate-600 mb-1">
                  Dato
                </label>
                <WorkspaceInput
                  type="date"
                  language={language}
                  value={p.date}
                  onChange={(e) => updatePostering(p.id, { date: e.target.value })}
                  className={inputClass}
                />
              </div>
            </div>

            {/* Posting lines */}
            <div className="space-y-3 pt-2">
              {p.lines.map((l, lIdx) => (
                <div key={l.id} className="grid items-center gap-3 sm:grid-cols-[130px_minmax(0,1fr)_minmax(0,1fr)_36px]">
                  <div>
                    <label className="block text-[13px] font-medium text-slate-400 sm:sr-only">
                      Nettobeløp (til)
                    </label>
                    <input
                      ref={idx === 0 && lIdx === 0 ? amountInputRef : null}
                      type="text"
                      inputMode="decimal"
                      placeholder="0,00"
                      value={l.amount}
                      onChange={(e) => updateLine(p.id, l.id, { amount: e.target.value })}
                      className={`${inputClass} text-right font-mono tabular-nums`}
                    />
                  </div>
                  <div>
                    <label className="block text-[13px] font-medium text-slate-400 sm:sr-only">
                      Til (debet)
                    </label>
                    <select
                      value={l.debitAccount}
                      onChange={(e) => updateLine(p.id, l.id, { debitAccount: e.target.value })}
                      className={inputClass}
                    >
                      <option value="">Velg konto (debet)…</option>
                      {sortedAccounts.map((a) => (
                        <option key={a.code} value={a.code}>
                          {a.code} · {a.name}
                        </option>
                      ))}
                    </select>
                  </div>
                  <div>
                    <label className="block text-[13px] font-medium text-slate-400 sm:sr-only">
                      Fra (kredit)
                    </label>
                    <select
                      value={l.creditAccount}
                      onChange={(e) => updateLine(p.id, l.id, { creditAccount: e.target.value })}
                      className={inputClass}
                    >
                      <option value="">Velg konto (kredit)…</option>
                      {sortedAccounts.map((a) => (
                        <option key={a.code} value={a.code}>
                          {a.code} · {a.name}
                        </option>
                      ))}
                    </select>
                  </div>
                  <div className="text-center">
                    <button
                      type="button"
                      disabled={p.lines.length <= 1}
                      onClick={() => removeLine(p.id, l.id)}
                      className="rounded p-1.5 text-slate-400 hover:text-rose-600 disabled:opacity-20"
                    >
                      <Trash2 size={16} />
                    </button>
                  </div>
                </div>
              ))}

              <div className="pt-2">
                <button
                  type="button"
                  onClick={() => addLine(p.id)}
                  className={`${secondaryButton} !py-1.5 !px-3 text-[13px]`}
                >
                  <Plus size={14} />
                  Legg til ny linje
                </button>
              </div>
            </div>

            {/* Sum lines */}
            <div className="flex flex-wrap items-center justify-between border-t border-slate-100 pt-3 text-[13px]">
              <div className="flex items-center gap-6">
                <span className="text-slate-600">
                  Sum til: <strong className="font-mono text-slate-900">{formatKr(language, pTotal.sumTil / 100)}</strong>
                </span>
                <span className="text-slate-600">
                  Sum fra: <strong className="font-mono text-slate-900">{formatKr(language, pTotal.sumFra / 100)}</strong>
                </span>
              </div>
              <span className={pTotal.balanced ? balancedBadge : unbalancedBadge}>
                {pTotal.balanced ? <CheckCircle2 size={14} /> : <AlertTriangle size={14} />}
                {pTotal.balanced ? 'I balanse' : `Differanse: ${formatKr(language, Math.abs(pTotal.sumTil - pTotal.sumFra) / 100)}`}
              </span>
            </div>
          </section>
        );
      })}

      {/* Card: Før på flere datoer */}
      <section className={`${card} p-5 sm:p-6 space-y-3`}>
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-[15px] font-semibold text-slate-900">Før på flere datoer</h2>
            <p className="text-[13px] text-slate-500 mt-0.5">
              Du kan legge til flere posteringer som gjelder ulike datoer.
            </p>
          </div>
          <button
            type="button"
            onClick={addPostering}
            className={`${secondaryButton} !text-blue-600 !border-blue-200 hover:!bg-blue-50/50`}
          >
            <Plus size={14} />
            Ny postering
          </button>
        </div>
      </section>

      {/* Card 4: Bokføring */}
      <section className={`${card} p-5 sm:p-6 space-y-4`}>
        <div className="flex items-center justify-between border-b border-slate-100 pb-3">
          <h2 className="text-[16px] font-semibold text-slate-900">Bokføring</h2>
          <div className="flex rounded-lg border border-slate-200 bg-slate-50 p-0.5 text-[12px]">
            <button
              type="button"
              onClick={() => setBokforingTab('detaljer')}
              className={`rounded-md px-3 py-1 font-medium transition ${
                bokforingTab === 'detaljer' ? 'bg-surface text-blue-700 shadow-sm' : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              Detaljer
            </button>
            <button
              type="button"
              onClick={() => setBokforingTab('oppsummering')}
              className={`rounded-md px-3 py-1 font-medium transition ${
                bokforingTab === 'oppsummering' ? 'bg-surface text-blue-700 shadow-sm' : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              Oppsummering - beløp inn og ut av konto
            </button>
          </div>
        </div>

        {bokforingTab === 'detaljer' ? (
          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse text-[13px]">
              <thead>
                <tr className="border-b border-slate-200 text-slate-400 font-normal">
                  <th className="py-2 pr-3">Konto</th>
                  <th className="py-2 px-3">Navn</th>
                  <th className="py-2 px-3">Mva-kode</th>
                  <th className="py-2 pl-3 text-right">Beløp</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {derivedPostings.length === 0 ? (
                  <tr>
                    <td colSpan={4} className="py-4 text-center text-slate-400 italic">
                      Ingen posteringer lagt inn ennå.
                    </td>
                  </tr>
                ) : (
                  derivedPostings.map((p, idx) => {
                    const accObj = sortedAccounts.find((a) => a.code === p.account);
                    return (
                      <tr key={idx}>
                        <td className="py-2.5 pr-3 font-mono font-semibold text-blue-600">{p.account}</td>
                        <td className="py-2.5 px-3 font-medium text-slate-800">{accObj?.name || '–'}</td>
                        <td className="py-2.5 px-3 text-slate-400">0</td>
                        <td className="py-2.5 pl-3 text-right font-semibold tabular-nums text-slate-900">
                          {formatKr(language, p.amountOre / 100)}
                        </td>
                      </tr>
                    );
                  })
                )}
              </tbody>
              <tfoot>
                <tr className="border-t border-slate-200 font-semibold text-slate-900">
                  <td colSpan={3} className="py-2.5 pr-3">Sum</td>
                  <td className="py-2.5 pl-3 text-right font-mono tabular-nums">
                    {formatKr(language, (totalSumTil - totalSumFra) / 100)}
                  </td>
                </tr>
              </tfoot>
            </table>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse text-[13px]">
              <thead>
                <tr className="border-b border-slate-200 text-slate-400 font-normal">
                  <th className="py-2 pr-3">Konto</th>
                  <th className="py-2 px-3 text-right">Inn på konto</th>
                  <th className="py-2 px-3 text-right">Ut fra konto</th>
                  <th className="py-2 pl-3 text-right">Sum</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {accountSummary.map((acc, idx) => (
                  <tr key={idx}>
                    <td className="py-2.5 pr-3 font-medium text-slate-800">
                      <span className="font-mono text-blue-600 mr-2">{acc.account}</span>
                      <span>{acc.name}</span>
                    </td>
                    <td className="py-2.5 px-3 text-right tabular-nums text-slate-600">
                      {acc.inn ? formatKr(language, acc.inn / 100) : ''}
                    </td>
                    <td className="py-2.5 px-3 text-right tabular-nums text-slate-600">
                      {acc.ut ? formatKr(language, acc.ut / 100) : ''}
                    </td>
                    <td className="py-2.5 pl-3 text-right font-semibold tabular-nums text-slate-900">
                      {formatKr(language, acc.sum / 100)}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        {/* Bottom Actions Bar inside Fri Postering */}
        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 pt-4">
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => {
                setDescription('');
                setPosteringer([blankPostering(defaultDate())]);
                setAttachments([]);
              }}
              className={`${secondaryButton} !text-rose-600`}
            >
              Slett utkast
            </button>
            <button
              type="button"
              onClick={() => {
                setError('');
                setPosted({ number: 'Utkast', date: posteringer[0]?.date || defaultDate() });
              }}
              className={secondaryButton}
            >
              Lagre utkast
            </button>
          </div>

          <div className="flex items-center gap-3">
            <label className="flex items-center gap-2 text-[13px] text-slate-600 cursor-pointer">
              <input
                type="checkbox"
                checked={isOpenPosting}
                onChange={(e) => setIsOpenPosting(e.target.checked)}
                className="rounded border-slate-300 text-blue-600 focus:ring-blue-500"
              />
              <span>Åpen postering</span>
            </label>

            <button
              type="button"
              disabled={!allBalanced || busy || Boolean(selectedTemplate?.blockedFromDirectPosting)}
              onClick={submit}
              className="inline-flex items-center gap-2 rounded-lg bg-emerald-600 px-4 py-2.5 text-[14px] font-medium text-white hover:bg-emerald-700 transition disabled:opacity-40"
            >
              <CheckCircle2 size={16} />
              {busy ? 'Bokfører…' : 'Opprett fri postering'}
            </button>
          </div>
        </div>
      </section>
    </div>
  );
}

function ReportsPanel({ L, language, currentYear, dataVersion, onGetReports }) {
  const R = L.r;
  const [year, setYear] = useState(currentYear || new Date().getFullYear());
  const [subTab, setSubTab] = useState('saldo');
  const [data, setData] = useState(null);
  const [accountCode, setAccountCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const load = async targetYear => {
    if (!onGetReports) return;
    setBusy(true); setError('');
    try {
      const response = await onGetReports({ year: Number(targetYear) });
      setData(response);
      const firstAccount = response?.hovedbok?.accounts?.[0]?.accountCode ?? '';
      setAccountCode(prev => (response?.hovedbok?.accounts?.some(a => a.accountCode === prev) ? prev : firstAccount));
    } catch (failure) { setError(failure.message); } finally { setBusy(false); }
  };
  useEffect(() => { if (currentYear) setYear(currentYear); }, [currentYear]);
  useEffect(() => { load(year); }, [year, dataVersion]);

  const saldo = data?.saldobalanse, resultat = data?.resultat, balanse = data?.balanse, hovedbok = data?.hovedbok;
  const currentAccount = hovedbok?.accounts?.find(a => a.accountCode === accountCode) ?? hovedbok?.accounts?.[0];

  return <section className={`${card} space-y-5 p-6`}>
    <div className="border-b border-slate-200 pb-3 flex flex-wrap items-center justify-between gap-3">
      <div className="flex items-center gap-2.5">
        <div className="rounded-lg bg-gradient-to-br from-purple-600/20 to-fuchsia-600/20 p-2 text-purple-600 dark:text-fuchsia-400 border border-purple-500/20">
          <FileSpreadsheet size={20} />
        </div>
        <div>
          <h2 className="text-lg font-bold text-slate-900">{R.title}</h2>
          <p className="mt-0.5 text-xs text-slate-500">{R.intro}</p>
        </div>
      </div>
      <div className="flex items-center gap-2">
        <label className="flex items-center gap-2 text-xs text-slate-500 font-semibold">{R.year}
          <input type="number" min="2000" max="2100" className="w-20 rounded-lg border border-slate-200 bg-surface px-2.5 py-1.5 text-xs font-semibold text-slate-800" value={year} onChange={e => setYear(Number(e.target.value) || year)} />
        </label>
        <button type="button" className={secondaryButton} disabled={busy || !onGetReports} onClick={() => load(year)}>
          <RefreshCw size={14} className={busy ? 'animate-spin' : ''} />{busy ? R.loading : R.refresh}
        </button>
      </div>
    </div>

    {!onGetReports && <p className="rounded-lg border border-amber-500/30 bg-amber-50 p-3 text-xs text-amber-700">{L.native}</p>}
    {error && <p role="alert" className="rounded-lg border border-rose-500/30 bg-rose-50 p-3 text-xs text-rose-700">{error}</p>}

    <div className="flex flex-wrap gap-2 border-b border-slate-200 pb-3">
      {Object.entries(R.tabs).map(([id, label]) => (
        <button key={id} type="button" onClick={() => setSubTab(id)} className={subTab === id ? primaryButton : secondaryButton}>
          {label}
        </button>
      ))}
    </div>

    {subTab === 'saldo' && saldo && (saldo.rows.length === 0 ? <p className="text-xs text-slate-500">{R.empty}</p> : <div className="space-y-2.5">
      <span className={data.saldobalanseBalanced ? balancedBadge : unbalancedBadge}>
        {data.saldobalanseBalanced ? <CheckCircle2 size={14} /> : <AlertTriangle size={14} />}
        {data.saldobalanseBalanced ? R.balanced : R.unbalanced}
      </span>
      <div className="overflow-x-auto rounded-lg border border-slate-200"><table className="w-full text-left text-xs">
        <thead className="bg-slate-50 text-slate-500 border-b border-slate-200"><tr><th className="p-2.5">{R.account}</th><th className="p-2.5">{R.name}</th><th className="p-2.5 text-right">{R.ib}</th><th className="p-2.5 text-right">{R.debit}</th><th className="p-2.5 text-right">{R.credit}</th><th className="p-2.5 text-right">{R.ub}</th></tr></thead>
        <tbody className="divide-y divide-slate-200 text-slate-800">{saldo.rows.map(row => <tr key={row.accountCode} className="hover:bg-slate-50/70">
          <td className="p-2.5 font-mono text-purple-600 dark:text-fuchsia-400 font-semibold">{row.accountCode}</td><td className="p-2.5">{row.accountName}</td>
          <td className="p-2.5 text-right tabular-nums">{kr(language, row.inngaendeBalanseOre)}</td><td className="p-2.5 text-right tabular-nums">{kr(language, row.debetBevegelseOre)}</td>
          <td className="p-2.5 text-right tabular-nums">{kr(language, row.kreditBevegelseOre)}</td><td className="p-2.5 text-right font-semibold tabular-nums text-slate-900">{kr(language, row.utgaendeBalanseOre)}</td></tr>)}</tbody>
        <tfoot className="bg-slate-50/90 font-bold text-slate-900 border-t border-slate-200"><tr><td className="p-2.5" colSpan={2}>{R.sum}</td>
          <td className="p-2.5 text-right tabular-nums">{kr(language, saldo.totalInngaendeDebetOre - saldo.totalInngaendeKreditOre)}</td>
          <td className="p-2.5 text-right tabular-nums">{kr(language, saldo.totalDebetBevegelseOre)}</td>
          <td className="p-2.5 text-right tabular-nums">{kr(language, saldo.totalKreditBevegelseOre)}</td>
          <td className="p-2.5 text-right tabular-nums">{kr(language, saldo.totalUtgaendeDebetOre - saldo.totalUtgaendeKreditOre)}</td></tr></tfoot>
      </table></div>
    </div>)}

    {subTab === 'resultat' && resultat && <div className="space-y-3 text-xs">
      {[['driftsinntekter', resultat.driftsinntekter], ['varekostnad', resultat.varekostnad], ['lonnskostnad', resultat.lonnskostnad], ['andreDriftskostnader', resultat.andreDriftskostnader], ['finansinntekter', resultat.finansinntekter], ['finanskostnader', resultat.finanskostnader]].map(([key, sec]) =>
        <div key={key} className="rounded-lg border border-slate-200 bg-slate-50/40 p-3">
          <div className="flex justify-between font-bold text-slate-800"><span>{R.sections[key]}</span><span className="font-mono tabular-nums">{kr(language, sec.totalOre)}</span></div>
          {sec.rows.map(row => <div key={row.accountCode} className="mt-1 flex justify-between text-slate-500"><span>{row.accountCode} · {row.accountName}</span><span className="font-mono tabular-nums">{kr(language, Math.abs(row.nettoBevegelseOre))}</span></div>)}
        </div>)}
      <div className="grid gap-3 sm:grid-cols-3 pt-1">
        {[[R.driftsresultat, resultat.driftsresultatOre], [R.nettoFinans, resultat.nettoFinansOre], [R.aarsresultat, resultat.aarsresultatOre]].map(([label, ore]) =>
          <div key={label} className="rounded-lg border border-slate-200 bg-slate-50/80 p-3"><div className="text-[12px] text-slate-500 font-semibold">{label}</div><div className="mt-1 text-sm font-bold font-mono text-purple-600 dark:text-fuchsia-400 tabular-nums">{kr(language, ore)}</div></div>)}
      </div>
    </div>}

    {subTab === 'balanse' && balanse && <div className="space-y-3 text-xs">
      <span className={data.balanseBalanced ? balancedBadge : unbalancedBadge}>
        {data.balanseBalanced ? <CheckCircle2 size={14} /> : <AlertTriangle size={14} />}
        {data.balanseBalanced ? R.balanced : R.unbalanced}
      </span>
      <div className="grid gap-4 md:grid-cols-2">
        <div className="space-y-2 rounded-lg border border-slate-200 bg-slate-50/40 p-4">
          <h3 className="font-bold text-sm text-slate-900">{R.assets}</h3>
          {[[R.anlegg, balanse.anleggsmidler], [R.omlop, balanse.omlopsmidler]].map(([label, grp]) => <div key={label} className="space-y-1"><div className="flex justify-between font-semibold text-slate-700"><span>{label}</span><span className="font-mono">{kr(language, grp.totalOre)}</span></div>
            {grp.rows.map(r => <div key={r.accountCode} className="flex justify-between text-slate-500"><span>{r.accountCode} · {r.accountName}</span><span className="font-mono">{kr(language, r.utgaendeBalanseOre)}</span></div>)}</div>)}
          <div className="flex justify-between border-t border-slate-200 pt-2 font-bold text-slate-900"><span>{R.sumAssets}</span><span className="font-mono text-purple-600 dark:text-fuchsia-400">{kr(language, balanse.sumEiendelerOre)}</span></div>
        </div>
        <div className="space-y-2 rounded-lg border border-slate-200 bg-slate-50/40 p-4">
          <h3 className="font-bold text-sm text-slate-900">{R.equityDebt}</h3>
          {[[R.equity, balanse.egenkapital], [R.longDebt, balanse.langsiktigGjeld], [R.shortDebt, balanse.kortsiktigGjeld]].map(([label, grp]) => <div key={label} className="space-y-1"><div className="flex justify-between font-semibold text-slate-700"><span>{label}</span><span className="font-mono">{kr(language, grp.totalOre)}</span></div>
            {grp.rows.map(r => <div key={r.accountCode} className="flex justify-between text-slate-500"><span>{r.accountCode} · {r.accountName}</span><span className="font-mono">{kr(language, -r.utgaendeBalanseOre)}</span></div>)}</div>)}
          <div className="flex justify-between text-slate-500"><span>{R.yearResult}</span><span className="font-mono">{kr(language, balanse.aarsresultatTilfortEgenkapitalOre)}</span></div>
          <div className="flex justify-between border-t border-slate-200 pt-2 font-bold text-slate-900"><span>{R.sumEquityDebt}</span><span className="font-mono text-purple-600 dark:text-fuchsia-400">{kr(language, balanse.sumEgenkapitalGjeldOre)}</span></div>
        </div>
      </div>
    </div>}

    {subTab === 'hovedbok' && hovedbok && (hovedbok.accounts.length === 0 ? <p className="text-xs text-slate-500">{R.empty}</p> : <div className="space-y-3">
      <select className={`${inputClass} max-w-md`} value={currentAccount?.accountCode ?? ''} onChange={e => setAccountCode(e.target.value)}>
        {hovedbok.accounts.map(acc => <option key={acc.accountCode} value={acc.accountCode}>{acc.accountCode} – {acc.accountName}</option>)}
      </select>
      {currentAccount && <div className="overflow-x-auto rounded-lg border border-slate-200"><table className="w-full text-left text-xs">
        <thead className="bg-slate-50 text-slate-500 border-b border-slate-200"><tr><th className="p-2.5">{R.date}</th><th className="p-2.5">{R.voucher}</th><th className="p-2.5">{R.text}</th><th className="p-2.5 text-right">{R.debit}</th><th className="p-2.5 text-right">{R.credit}</th><th className="p-2.5 text-right">{R.balance}</th></tr></thead>
        <tbody className="divide-y divide-slate-200 text-slate-800">
          <tr className="bg-slate-50/70 font-semibold text-slate-700"><td className="p-2.5" colSpan={5}>{R.opening}</td><td className="p-2.5 text-right font-mono tabular-nums">{kr(language, currentAccount.inngaendeBalanseOre)}</td></tr>
          {currentAccount.lines.length === 0 ? <tr><td className="p-2.5 text-slate-400" colSpan={6}>{R.noLines}</td></tr> : currentAccount.lines.map(line => <tr key={line.id} className="hover:bg-slate-50/70">
            <td className="p-2.5">{formatDate(language, line.date)}</td><td className="p-2.5 font-mono text-purple-600 dark:text-fuchsia-400 font-semibold">#{line.voucherNumber}</td><td className="p-2.5">{line.memo}</td>
            <td className="p-2.5 text-right font-mono tabular-nums">{line.debetOre ? kr(language, line.debetOre) : ''}</td><td className="p-2.5 text-right font-mono tabular-nums">{line.kreditOre ? kr(language, line.kreditOre) : ''}</td>
            <td className="p-2.5 text-right font-semibold font-mono tabular-nums text-slate-900">{kr(language, line.runningBalanceOre)}</td></tr>)}
        </tbody>
      </table></div>}
    </div>)}
  </section>;
}

export default function Phase1Workspace({
  language = 'no',
  initialTab = 'migration',
  accounts = [],
  chartOfAccounts = [],
  companyProfile = {},
  accountBalances = {},
  currentYear,
  exportYears = [],
  dataVersion = 0,
  onPreviewSAFT,
  onCommitSAFT,
  onExportSAFT,
  onExportArchive,
  onExportReportCSV,
  onPostFreeEntry,
  onGetReports,
  onNavigateReports,
  onNavigatePurchases,
  onClose
}) {
  const L = phase1Copy[language] ?? phase1Copy.no;
  const [activeTab, setActiveTab] = useState(initialTab);
  useEffect(() => { setActiveTab(initialTab); }, [initialTab]);

  const handleShowReports = () => {
    if (onNavigateReports) {
      onNavigateReports();
    } else {
      setActiveTab('reports');
    }
  };

  return (
    <div className="w-full space-y-6">
      {activeTab === 'migration' && (
        <MigrationPanel
          L={L}
          language={language}
          currentYear={currentYear}
          exportYears={exportYears}
          onPreviewSAFT={onPreviewSAFT}
          onCommitSAFT={onCommitSAFT}
          onExportSAFT={onExportSAFT}
          onExportArchive={onExportArchive}
          onExportReportCSV={onExportReportCSV}
          onShowReports={handleShowReports}
        />
      )}
      {activeTab === 'posting' && (
        <FreePostingPanel
          L={L}
          language={language}
          accounts={accounts}
          chartOfAccounts={chartOfAccounts}
          companyProfile={companyProfile}
          accountBalances={accountBalances}
          currentYear={currentYear}
          onPostFreeEntry={onPostFreeEntry}
          onNavigatePurchases={onNavigatePurchases}
        />
      )}
      {activeTab === 'reports' && (
        <ReportsPanel
          L={L}
          language={language}
          currentYear={currentYear}
          dataVersion={dataVersion}
          onGetReports={onGetReports}
        />
      )}
    </div>
  );
}
