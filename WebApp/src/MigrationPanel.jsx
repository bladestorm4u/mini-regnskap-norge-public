import React, { useRef, useState } from 'react';
import { AlertTriangle, CheckCircle2, Download, FileUp } from 'lucide-react';
import WorkspaceInput from './WorkspaceInput.jsx';
import { balancedBadge, card, downloadFile, fill, formatDate, formatKr, inputClass, primaryButton, secondaryButton, unbalancedBadge } from './phase1Copy.js';

const readAsBase64 = file => new Promise((resolve, reject) => {
  const reader = new FileReader();
  reader.onload = () => resolve(String(reader.result).split(',')[1] ?? '');
  reader.onerror = () => reject(reader.error ?? new Error('read'));
  reader.readAsDataURL(file);
});

export default function MigrationPanel({ L, language, currentYear, exportYears = [], onPreviewSAFT, onCommitSAFT, onExportSAFT, onShowReports }) {
  const M = L.m;
  const input = useRef(null);
  const [file, setFile] = useState(null);
  const [preview, setPreview] = useState(null);
  const [date, setDate] = useState('');
  const [confirmed, setConfirmed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [result, setResult] = useState(null);
  const [isDragging, setIsDragging] = useState(false);
  const [sourceSystem, setSourceSystem] = useState('');
  const [paymentAccountCodes, setPaymentAccountCodes] = useState([]);
  const [exportYear, setExportYear] = useState(Number(currentYear) || new Date().getFullYear());
  const [exporting, setExporting] = useState(false);
  const [exportMessage, setExportMessage] = useState('');
  const exportYearOptions = [...new Set([...exportYears, currentYear, exportYear].map(Number).filter(year => Number.isInteger(year) && year >= 2000 && year <= 2199))].sort((a, b) => b - a);


  const reset = () => { setFile(null); setPreview(null); setPaymentAccountCodes([]); setDate(''); setConfirmed(false); setError(''); setResult(null); if (input.current) input.current.value = ''; };
  const choose = async chosen => {
    reset();
    if (!chosen) return;
    if (!sourceSystem) { setError(M.chooseSource); return; }
    if (!/\.(xml|zip)$/i.test(chosen.name) || chosen.size > 100 * 1024 * 1024) { setError(M.invalid); return; }
    if (!onPreviewSAFT) { setError(L.native); return; }
    setBusy(true);
    try {
      const payload = { fileName: chosen.name, contentBase64: await readAsBase64(chosen), sourceSystem };
      const data = await onPreviewSAFT(payload);
      setFile(payload); setPreview(data); setPaymentAccountCodes((data.paymentAccounts || []).map(account => account.code)); setDate(data.suggestedDate || data.startDate || '');
    } catch (failure) { setError(failure.message); } finally { setBusy(false); }
  };
  const commit = async () => {
    setError(''); setBusy(true);
    try { setResult(await onCommitSAFT({ ...file, migrationDate: date, paymentAccountCodes })); } catch (failure) { setError(failure.message); } finally { setBusy(false); }
  };
  const exportSAFT = async () => {
    if (!onExportSAFT || exporting) return;
    setExportMessage('');
    setExporting(true);
    try {
      const result = await onExportSAFT({ year: exportYear, version: '1.40' });
      if (!result?.content || !result?.fileName) throw new Error(L.native);
      const saved = await downloadFile(result.fileName, result.content, result.mimeType);
      if (saved) setExportMessage(language === 'no' ? 'SAF-T-filen er lagret.' : language === 'en' ? 'SAF-T file saved.' : 'Đã lưu tệp SAF-T.');
    } catch (failure) {
      setExportMessage(failure?.message || (language === 'no' ? 'Kunne ikke eksportere SAF-T.' : language === 'en' ? 'Could not export SAF-T.' : 'Không xuất được SAF-T.'));
    } finally {
      setExporting(false);
    }
  };

  const lines = preview?.openingBalances ?? [];
  const balanced = lines.length > 0 && Math.round((preview?.totalDebit ?? 0) * 100) === Math.round((preview?.totalCredit ?? 0) * 100);
  const canCommit = Boolean(preview && onCommitSAFT && balanced && !preview.alreadyImported && !preview.preflightError && date && confirmed && !busy && !result);

  return <div className="space-y-6">
    {/* SECTION 1: IMPORT SAF-T */}
    <section className={`${card} space-y-5 p-6`}>
      <div className="border-b border-slate-200 pb-3">
        <div className="flex items-center gap-2.5">
          <div className="rounded-lg bg-gradient-to-br from-purple-600/20 to-fuchsia-600/20 p-2 text-purple-600 dark:text-fuchsia-400 border border-purple-500/20">
            <FileUp size={20} />
          </div>
          <div>
            <h2 className="text-lg font-bold text-slate-900">{M.title}</h2>
            <p className="mt-0.5 text-xs text-slate-500">{M.intro}</p>
          </div>
        </div>
      </div>

      {!onPreviewSAFT && <p className="rounded-lg border border-amber-500/30 bg-amber-50 p-3 text-xs text-amber-700">{L.native}</p>}

      <div>
        <p className="mb-2 text-sm font-semibold text-slate-800">{M.sourceTitle}</p>
        <div className="flex flex-wrap gap-2" role="group" aria-label={M.sourceTitle}>
          {[['fiken', 'Fiken'], ['tripletex', 'Tripletex'], ['other', M.otherSource]].map(([value, label]) =>
            <button key={value} type="button" disabled={busy || Boolean(result)}
              aria-pressed={sourceSystem === value}
              onClick={() => { if (sourceSystem !== value) { reset(); setSourceSystem(value); } }}
              className={`rounded-lg border px-4 py-2 text-sm font-semibold transition-all ${
                sourceSystem === value
                  ? 'border-blue-600 bg-blue-600 text-white shadow-sm'
                  : 'border-blue-500/30 bg-blue-500/10 text-blue-600 hover:bg-blue-500/20 hover:border-blue-400'
              }`}>
              {label}
            </button>)}
        </div>
        <p className="mt-2 text-xs leading-5 text-slate-500">{M.sourceHelp}</p>
      </div>

      {!preview && <label
        onDragOver={e => { e.preventDefault(); setIsDragging(true); }}
        onDragLeave={() => setIsDragging(false)}
        onDrop={e => { e.preventDefault(); setIsDragging(false); choose(e.dataTransfer.files?.[0]); }}
        className={`flex cursor-pointer flex-col items-center justify-center rounded-xl border-2 border-dashed p-8 text-center transition-all ${
          isDragging ? 'border-purple-500 bg-purple-50/50' : 'border-slate-300 bg-slate-50/40 hover:border-purple-500/80 hover:bg-slate-100/70'
        } ${busy || !onPreviewSAFT || !sourceSystem ? 'pointer-events-none opacity-50' : ''}`}
      >
        <div className="mb-2 rounded-full bg-slate-100 p-3 text-purple-600 dark:text-fuchsia-400 border border-slate-200 shadow-xs">
          <FileUp size={28} />
        </div>
        <span className="text-sm font-semibold text-slate-800">{busy ? M.reading : M.choose}</span>
        <span className="mt-1 text-xs text-slate-500">XML eller ZIP · SAF-T Financial v1.40 / v1.30 (maks 100 MB)</span>
        <input ref={input} type="file" accept=".xml,.zip,application/xml,text/xml,application/zip" className="sr-only" disabled={busy || !onPreviewSAFT || !sourceSystem} onChange={e => choose(e.target.files?.[0])} />
      </label>}

      {error && <p role="alert" className="flex gap-2 rounded-lg border border-rose-500/30 bg-rose-50 p-3 text-xs text-rose-700"><AlertTriangle size={16} className="shrink-0" />{error}</p>}

      {preview && <div className="space-y-5">
        <dl className="grid gap-3 text-xs sm:grid-cols-2 lg:grid-cols-4">
          {[[M.file, file?.fileName], [M.company, `${preview.companyName}${preview.organizationNumber ? ` · ${preview.organizationNumber}` : ''}`],
            [M.period, `${formatDate(language, preview.startDate)} – ${formatDate(language, preview.endDate)}`],
            [M.transactions, preview.transactionCount], [M.customers, preview.customers.length], [M.suppliers, preview.suppliers.length]].map(([label, value]) =>
            <div key={label} className="rounded-lg border border-slate-200 bg-slate-50/60 p-3"><dt className="text-slate-500">{label}</dt><dd className="mt-1 break-words font-semibold text-slate-800">{value}</dd></div>)}
        </dl>

        <div className="rounded-xl border border-slate-200 bg-slate-50/50 p-4">
          <h3 className="text-sm font-semibold text-slate-800">{M.paymentMapping}</h3>
          <p className="mt-1 text-xs leading-5 text-slate-500">{M.paymentMappingHelp}</p>
          <p className="mt-1 text-xs text-slate-500">{M.fileSoftware}: {preview.softwareID || M.unknownSoftware}</p>
          {(preview.paymentAccounts || []).length === 0 ? <p className="mt-3 text-xs text-amber-700">{M.noPaymentCandidates}</p> :
            <div className="mt-3 grid max-h-44 gap-2 overflow-y-auto sm:grid-cols-2">
              {preview.paymentAccounts.map(account => <label key={account.code} className="flex items-start gap-2 rounded-lg border border-slate-200 bg-surface px-3 py-2 text-xs text-slate-700">
                <input type="checkbox" checked={paymentAccountCodes.includes(account.code)}
                  onChange={event => setPaymentAccountCodes(current => event.target.checked ? [...current, account.code] : current.filter(code => code !== account.code))} />
                <span><strong className="font-mono">{account.code}</strong> · {account.name}</span>
              </label>)}
            </div>}
        </div>

        <div>
          <h3 className="mb-2 text-xs font-semibold text-slate-700 uppercase tracking-wider">{M.ib}</h3>
          {lines.length === 0 ? <p className="rounded-lg bg-rose-50 border border-rose-500/30 p-3 text-xs text-rose-700">{M.noBalances}</p> :
            <div className="overflow-x-auto rounded-lg border border-slate-200">
              <table className="w-full text-left text-xs">
                <thead className="bg-slate-50 text-slate-500 border-b border-slate-200"><tr><th className="p-2.5">{M.account}</th><th className="p-2.5">{M.name}</th><th className="p-2.5 text-right">{M.debit}</th><th className="p-2.5 text-right">{M.credit}</th></tr></thead>
                <tbody className="divide-y divide-slate-200 text-slate-800">{lines.map(line => <tr key={line.account} className="hover:bg-slate-50/70">
                  <td className="p-2.5 font-mono text-purple-600 dark:text-fuchsia-400 font-semibold">{line.account}</td><td className="p-2.5">{line.name}</td>
                  <td className="p-2.5 text-right tabular-nums">{line.debit ? formatKr(language, line.debit) : ''}</td>
                  <td className="p-2.5 text-right tabular-nums">{line.credit ? formatKr(language, line.credit) : ''}</td></tr>)}</tbody>
                <tfoot className="bg-slate-50/90 font-bold text-slate-900 border-t border-slate-200"><tr><td className="p-2.5" colSpan={2}>{M.sum}</td>
                  <td className="p-2.5 text-right tabular-nums">{formatKr(language, preview.totalDebit)}</td><td className="p-2.5 text-right tabular-nums">{formatKr(language, preview.totalCredit)}</td></tr></tfoot>
              </table>
            </div>}
          {lines.length > 0 && <div className="mt-2.5">
            <span className={balanced ? balancedBadge : unbalancedBadge}>
              {balanced ? <CheckCircle2 size={14} /> : <AlertTriangle size={14} />}
              {balanced ? M.balanced : M.unbalanced}
            </span>
          </div>}
        </div>

        <p className="rounded-lg border border-amber-500/30 bg-amber-50 p-3 text-xs leading-5 text-amber-700">{M.limits}</p>
        {/* FIX3-E (F28 / OD-FIX2-01): a file with only master data (chart of
            accounts / customers / suppliers) and no accounting data is
            REJECTED — the earlier FIX2-I banner that promised company
            creation from such a file is removed. The rejection reason
            arrives from Core as preview.preflightError and renders below;
            canCommit already blocks on it. */}
        {preview.preflightError && <p role="alert" className="rounded-lg border border-rose-500/30 bg-rose-50 p-3 text-sm leading-6 text-rose-700">{preview.preflightError}</p>}
        {preview.alreadyImported && !result && <p className="rounded-lg border border-rose-500/30 bg-rose-50 p-3 text-xs text-rose-700">{M.already}</p>}

        {!result ? <div className="space-y-4 pt-2">
          <label className="block max-w-xs text-xs text-slate-500">{M.date}
            <WorkspaceInput type="date" language={language} className={inputClass} value={date} onChange={event => setDate(event.target.value)} disabled={busy} />
            <span className="mt-1 block text-[12px] text-slate-400">{M.dateHelp}</span>
          </label>
          <label className="flex items-start gap-2 text-xs text-slate-700 cursor-pointer">
            <input type="checkbox" className="mt-0.5 rounded border-slate-300 bg-surface text-purple-600 focus:ring-purple-500" checked={confirmed} onChange={event => setConfirmed(event.target.checked)} disabled={busy} />
            {M.confirm}
          </label>
          <div className="flex flex-wrap gap-2 pt-1">
            <button className={primaryButton} disabled={!canCommit} onClick={commit}>{busy ? M.committing : M.commit}</button>
            <button className={secondaryButton} disabled={busy} onClick={reset}>{M.reset}</button>
          </div>
        </div> : <div className="space-y-2 rounded-xl border border-emerald-500/30 bg-emerald-50 p-4 text-xs text-emerald-800 shadow-xs">
          <p className="flex items-center gap-2 font-semibold text-sm text-emerald-700"><CheckCircle2 size={16} />{M.done}</p>
          <p>{fill(M.doneLines, [result.openingBalanceCount, formatDate(language, result.migrationDate), result.addedCustomers, result.addedSuppliers])}</p>
          {result.addedAccounts?.length > 0 && <p>{fill(M.doneAccounts, [result.addedAccounts.join(', ')])}</p>}
          <button className={secondaryButton} onClick={onShowReports}>{M.openReports}</button>
        </div>}
      </div>}
    </section>

    <section className={`${card} space-y-4 p-6`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h2 className="text-base font-bold text-slate-900">{language === 'no' ? 'SAF-T ved utflytting' : language === 'en' ? 'SAF-T for moving out' : 'SAF-T khi chuyển hệ thống'}</h2>
          <p className="mt-1 text-[13px] text-slate-600">{language === 'no' ? 'Last ned SAF-T XML for et regnskapsår. Øvrige rapporter finner du under Rapporter.' : language === 'en' ? 'Download SAF-T XML for a financial year. Other reports are under Reports.' : 'Tải SAF-T XML theo năm tài chính. Các báo cáo khác nằm trong mục Báo cáo.'}</p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <label className="sr-only" htmlFor="migration-export-year">{language === 'no' ? 'Regnskapsår' : language === 'en' ? 'Financial year' : 'Năm tài chính'}</label>
          <select id="migration-export-year" value={exportYear} onChange={event => setExportYear(Number(event.target.value))} className="rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 text-sm font-medium text-slate-800">
            {exportYearOptions.map(year => <option key={year} value={year}>{year}</option>)}
          </select>
          <button type="button" className={primaryButton} disabled={!onExportSAFT || exporting} onClick={exportSAFT}><Download size={15}/>{exporting ? (language === 'no' ? 'Eksporterer…' : language === 'en' ? 'Exporting…' : 'Đang xuất…') : (language === 'no' ? 'Last ned SAF-T XML' : language === 'en' ? 'Download SAF-T XML' : 'Tải SAF-T XML')}</button>
          <button type="button" className={secondaryButton} onClick={onShowReports}>{language === 'no' ? 'Åpne rapporter' : language === 'en' ? 'Open reports' : 'Mở báo cáo'}</button>
        </div>
      </div>
      {exportMessage && <p role="status" className="text-sm text-slate-600">{exportMessage}</p>}
    </section>
  </div>;
}
