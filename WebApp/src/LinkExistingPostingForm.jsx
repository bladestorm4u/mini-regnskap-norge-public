import React, { useEffect, useRef, useState } from 'react';
import WorkspaceInput from './WorkspaceInput.jsx';

// Z-1 (CLOSURE-03): the bridge suggests the earliest date a new allocation on a
// source posting can still be valid (source history + open VAT period). These
// helpers keep that logic testable without changing Core; Core still re-validates
// everything at commit.
export const suggestedAllocationDate = (candidate, fallback) => {
  if (!candidate || !candidate.earliestAllocatableDate) return null;
  const base = fallback || candidate.date || '';
  return base && base < candidate.earliestAllocatableDate ? candidate.earliestAllocatableDate : null;
};
// FIX-K (K1-F11): the suggestion only GUARANTEES that every earlier unlink is in
// effect from that date, so the whole remaining balance can be linked. A smaller
// amount CAN still be valid on an earlier date when capacity at that date
// suffices — this is a presentation concept, not a Core rule.
export const allocationDateNeedsWarning = (date, candidate) =>
  Boolean(candidate && candidate.earliestAllocatableDate && date && date < candidate.earliestAllocatableDate);
export const formatAllocationDate = iso =>
  iso && iso.length === 10 && /^\d{4}-\d{2}-\d{2}$/.test(iso) ? iso.split('-').reverse().join('.') : iso;

export default function LinkExistingPostingForm({
  transaction,
  side,
  language,
  today,
  inputClass,
  secondaryButtonClass,
  primaryButtonClass,
  focusClass,
  money,
  onCandidates,
  onAllocate,
  // FIX-K (K1-F11): read-only capacity evaluation — the SAME
  // AllocationEligibilityValidator Core runs at commit, evaluated at the date
  // and for the source posting the user has chosen. Display only; Core still
  // re-validates at commit.
  onEvaluateCapacity,
  onClose,
  onComplete,
  onError,
  onSuccess
}) {
  const L = (no, en, vi) => (language === 'vi' ? vi : language === 'en' ? en : no);

  const [candidates, setCandidates] = useState([]);
  const [selectedCandidateKey, setSelectedCandidateKey] = useState('');
  const [amount, setAmount] = useState('');
  const [date, setDate] = useState(today);
  const [files, setFiles] = useState([]);
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);

  const targetID = transaction.purchaseID || transaction.documentID || transaction.id;
  const remaining = Number(transaction.principalRemainingAmount ?? transaction.remainingAmount ?? 0);

  const getAvailable = (c) => {
    if (!c) return 0;
    const val = c.availableAmount ?? c.available;
    return typeof val === 'number' ? val : (parseFloat(val) || 0);
  };

  useEffect(() => {
    let active = true;
    setLoading(true);
    onCandidates({ id: targetID })
      .then(data => {
        if (!active) return;
        const list = Array.isArray(data) ? data : [];
        setCandidates(list);
        const firstEligible = list.find(c => c.status === 'eligible' || c.status === 'manualReview');
        if (firstEligible) {
          const key = `${firstEligible.journalID}:${firstEligible.postingIndex}`;
          setSelectedCandidateKey(key);
          const maxAllocatable = Math.min(getAvailable(firstEligible), remaining);
          setAmount(maxAllocatable > 0 ? maxAllocatable.toFixed(2) : getAvailable(firstEligible).toFixed(2));
          if (firstEligible.date) setDate(firstEligible.date);
          const suggestion = suggestedAllocationDate(firstEligible, firstEligible.date);
          if (suggestion) setDate(suggestion);
        }
      })
      .catch(error => {
        if (active) onError(error.message);
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [targetID]);

  const selectedCandidate = candidates.find(
    c => `${c.journalID}:${c.postingIndex}` === selectedCandidateKey
  );

  // FIX-K (K1-F11): evaluate the REAL capacity at the chosen date with the
  // chosen amount, through the read-only bridge action. Display-only — the
  // submit still goes through Core, which re-validates at commit.
  const [capacityInfo, setCapacityInfo] = useState(null);
  // FIX3-A (F25): the effect below must depend ONLY on business inputs. The
  // callback is read through a ref so a new prop identity can never re-fire
  // the evaluation (that identity churn was one edge of the LINK_EXISTING
  // render loop); the cleanup flag drops stale responses, and a short
  // debounce keeps amount keystrokes from firing one bridge call per digit.
  const evaluateCapacityRef = useRef(onEvaluateCapacity);
  evaluateCapacityRef.current = onEvaluateCapacity;
  useEffect(() => {
    const evaluate = evaluateCapacityRef.current;
    if (!evaluate || !selectedCandidate || !date) { setCapacityInfo(null); return; }
    let active = true;
    const timer = setTimeout(() => {
      evaluate({
        id: targetID,
        journalID: selectedCandidate.journalID,
        postingIndex: selectedCandidate.postingIndex,
        date,
        amount: amount || '0'
      })
        .then(info => { if (active) setCapacityInfo(info); })
        .catch(() => { if (active) setCapacityInfo(null); });
    }, 250);
    return () => { active = false; clearTimeout(timer); };
  }, [selectedCandidateKey, date, amount, targetID]);

  const handleCandidateChange = key => {
    setSelectedCandidateKey(key);
    const cand = candidates.find(c => `${c.journalID}:${c.postingIndex}` === key);
    if (cand) {
      const maxAllocatable = Math.min(getAvailable(cand), remaining);
      setAmount(maxAllocatable > 0 ? maxAllocatable.toFixed(2) : getAvailable(cand).toFixed(2));
      if (cand.date) setDate(cand.date);
      const suggestion = suggestedAllocationDate(cand, cand.date);
      if (suggestion) setDate(suggestion);
    }
  };

  const handleSubmit = async e => {
    e.preventDefault();
    if (!selectedCandidate) {
      onError(L('Velg en kildepostering.', 'Select a candidate posting.', 'Vui lòng chọn bút toán nguồn.'));
      return;
    }
    if (!selectedCandidate.journalID || selectedCandidate.postingIndex === undefined) {
      onError(L('Ugyldig kandidatpostering: mangler journalID eller linjeindeks.', 'Invalid candidate posting: missing journalID or postingIndex.', 'Bút toán ứng viên không hợp lệ: thiếu journalID hoặc chỉ số dòng.'));
      return;
    }
    const allocAmount = parseFloat(amount);
    if (isNaN(allocAmount) || allocAmount <= 0) {
      onError(L('Oppgi et gyldig beløp.', 'Enter a valid amount.', 'Vui lòng nhập số tiền hợp lệ.'));
      return;
    }
    const candidateAvailable = getAvailable(selectedCandidate);
    if (allocAmount > candidateAvailable) {
      onError(
        L(
          `Beløpet overstiger tilgjengelig rest (${money(candidateAvailable, 2)}).`,
          `Amount exceeds available capacity (${money(candidateAvailable, 2)}).`,
          `Số tiền vượt quá phần còn lại có thể phân bổ (${money(candidateAvailable, 2)}).`
        )
      );
      return;
    }

    setBusy(true);
    try {
      await onAllocate({
        id: targetID,
        journalID: selectedCandidate.journalID,
        postingIndex: selectedCandidate.postingIndex,
        amount: allocAmount.toFixed(2),
        date,
        operationID: crypto.randomUUID(),
        files
      });
      onSuccess(
        L(
          'Postering koblet mot bilaget uten ny bokføring.',
          'Posting linked to open item without new journal entry.',
          'Đã gắn bút toán với chứng từ không tạo thêm định khoản mới.'
        )
      );
      onComplete();
    } catch (error) {
      onError(error.message);
    } finally {
      setBusy(false);
    }
  };

  const label = 'block text-[13px] font-medium text-slate-600';
  const input = inputClass + ' mt-1';

  return (
    <form className="space-y-4" onSubmit={handleSubmit}>
      <div className="rounded-xl border border-blue-200 bg-blue-50/70 p-3.5 text-[13px] leading-relaxed text-blue-900">
        <p className="font-semibold">
          {L(
            'Koble til eksisterende innbetaling/utbetaling (LINK_EXISTING)',
            'Link existing receipt/disbursement (LINK_EXISTING)',
            'Gắn thanh toán đã có trong sổ sách (LINK_EXISTING)'
          )}
        </p>
        <p className="mt-1">
          {L(
            'Dette knytter en tidligere bokført postering (f.eks. på konto 1500 eller 2400) direkte til dette bilaget. Ingen nye bilag eller bankbevegelser opprettes.',
            'This allocates an already booked posting (e.g. on account 1500 or 2400) directly to this document. No new journal entries or bank movements are created.',
            'Thao tác này gắn bút toán đã có (trên tài khoản 1500 hoặc 2400) vào chứng từ này. Không sinh thêm định khoản hay bút toán ngân hàng mới.'
          )}
        </p>
      </div>

      {loading ? (
        <p className="text-sm text-slate-500 py-4 text-center">
          {L('Leter etter åpne posteringer…', 'Searching for open candidate postings…', 'Đang tìm bút toán phù hợp…')}
        </p>
      ) : candidates.length === 0 ? (
        <div className="rounded-xl border border-slate-200 bg-slate-50 p-4 text-center text-sm text-slate-600">
          <p className="font-medium">
            {L(
              'Ingen åpne kildeposteringer funnet.',
              'No eligible unallocated postings found.',
              'Không tìm thấy bút toán nào chưa phân bổ.'
            )}
          </p>
          <p className="mt-1 text-[13px] text-slate-500">
            {side === 'purchase'
              ? L(
                  'Det finnes ingen ufordelte debetposteringer på konto 2400 med bekreftet leverandør.',
                  'No unallocated debit postings on account 2400 with verified supplier found.',
                  'Không có bút toán Nợ 2400 chưa phân bổ cho nhà cung cấp này.'
                )
              : L(
                  'Det finnes ingen ufordelte kreditposteringer på konto 1500 med bekreftet kunde.',
                  'No unallocated credit postings on account 1500 with verified customer found.',
                  'Không có bút toán Có 1500 chưa phân bổ cho khách hàng này.'
                )}
          </p>
        </div>
      ) : (
        <>
          <div>
            <label className={label}>
              {L('Velg eksisterende postering', 'Select existing posting', 'Chọn bút toán đã có')}
            </label>
            <div className="mt-1.5 space-y-2 max-h-60 overflow-y-auto pr-1">
              {candidates.map(c => {
                const key = `${c.journalID}:${c.postingIndex}`;
                const isSelected = key === selectedCandidateKey;
                const isConsumed = c.status === 'legacyConsumed';
                const isManual = c.status === 'manualReview';
                return (
                  <div
                    key={key}
                    onClick={() => {
                      if (!isConsumed) handleCandidateChange(key);
                    }}
                    className={`cursor-pointer rounded-xl border p-3 transition-colors ${
                      isConsumed
                        ? 'border-slate-200 bg-slate-100/60 opacity-60 cursor-not-allowed'
                        : isSelected
                        ? 'border-blue-500 bg-blue-50/40 ring-1 ring-blue-500'
                        : 'border-slate-200 bg-surface hover:border-slate-300'
                    }`}
                  >
                    <div className="flex items-start justify-between gap-2">
                      <div className="flex items-center gap-2">
                        <input
                          type="radio"
                          name="candidatePosting"
                          checked={isSelected}
                          disabled={isConsumed}
                          onChange={() => handleCandidateChange(key)}
                          className="text-blue-600 focus:ring-blue-500"
                        />
                        <div>
                          <p className="text-sm font-semibold text-slate-900">
                            {c.memo || c.reference || (c.journalNumber || c.entryNumber ? `Bilag #${c.journalNumber || c.entryNumber}` : 'Postering')}
                          </p>
                          <p className="text-[12px] text-slate-500">
                            {c.date ? `${c.date} · ` : ''}{c.account ? `Konto ${c.account} · ` : ''}Bilag #{c.journalNumber || c.entryNumber || '–'}
                            {c.reference ? ` · Ref: ${c.reference}` : ''}
                          </p>
                        </div>
                      </div>
                      <div className="text-right">
                        <p className="font-mono text-sm font-bold text-slate-900">
                          {money(c.postingAmount, 2)}
                        </p>
                        <p className="text-[12px] text-slate-500">
                          {L('Tilgjengelig:', 'Available:', 'Còn lại:')}{' '}
                          <span className="font-semibold text-emerald-700 font-mono">
                            {money(getAvailable(c), 2)}
                          </span>
                        </p>
                      </div>
                    </div>
                    {isConsumed && (
                      <p className="mt-1 text-[12px] font-medium text-slate-500">
                        {L('Allerede fullt benyttet i tidligere oppgjør.', 'Already consumed in prior settlement.', 'Đã được dùng hết cho khoản khác.')}
                      </p>
                    )}
                    {isManual && !isConsumed && (
                      <p className="mt-1 text-[12px] font-medium text-amber-700">
                        {L(
                          'Mangler verifisert motpartskobling. Legg ved dokumentasjon nedenfor for å bekrefte.',
                          'Unverified counterparty attribution. Attach evidence below to verify.',
                          'Chưa xác thực đối tác. Hãy đính kèm chứng từ bên dưới để xác nhận.'
                        )}
                      </p>
                    )}
                  </div>
                );
              })}
            </div>
          </div>

          {selectedCandidate && (
            <>
              <div className="grid grid-cols-2 gap-3">
                <label className={label}>
                  {L('Beløp som skal fordeles (kr)', 'Amount to allocate (kr)', 'Số tiền phân bổ (kr)')}
                  <input
                    required
                    type="number"
                    step="0.01"
                    min="0.01"
                    max={getAvailable(selectedCandidate)}
                    value={amount}
                    onChange={e => setAmount(e.target.value)}
                    className={input + ' font-mono'}
                  />
                </label>
                <label className={label}>
                  {L('Allokeringsdato', 'Allocation date', 'Ngày phân bổ')}
                  <WorkspaceInput
                    required
                    type="date"
                    language={language}
                    value={date}
                    onChange={e => setDate(e.target.value)}
                    className={input}
                  />
                </label>
              </div>

              {allocationDateNeedsWarning(date, selectedCandidate) && !capacityInfo && (
                <p className="rounded-lg border border-amber-300 bg-amber-50 px-3 py-2 text-[13px] font-medium text-amber-800">
                  {L(
                    `Foreslått dato ${formatAllocationDate(selectedCandidate.earliestAllocatableDate)} garanterer at alle tidligere frakoblinger virker og at hele det gjenstående beløpet kan kobles. Et mindre beløp kan likevel være gyldig på en tidligere dato.`,
                    `The suggested date ${formatAllocationDate(selectedCandidate.earliestAllocatableDate)} guarantees all earlier unlinks are in effect and the whole remaining balance can be linked. A smaller amount may still be valid on an earlier date.`,
                    `Ngày đề xuất ${formatAllocationDate(selectedCandidate.earliestAllocatableDate)} bảo đảm mọi lần gỡ trước đó có hiệu lực và toàn bộ số dư còn lại gắn được. Số tiền nhỏ hơn vẫn có thể hợp lệ ở ngày sớm hơn.`
                  )}
                </p>
              )}
              {/* FIX-K (K1-F11): the REAL capacity at the chosen date, from the
                  read-only Core evaluation — replaces the guessed warning. */}
              {/* FIX2-E (K1-F22): the verdict covers the WHOLE timeline — a
                  green light requires both same-date capacity and a valid
                  simulated insertion; a later conflict is never green. */}
              {capacityInfo && capacityInfo.status !== 'rejected' && capacityInfo.timelineValid !== false && (
                <p className={`rounded-lg border px-3 py-2 text-[13px] ${capacityInfo.sufficient ? 'border-emerald-200 bg-emerald-50/60 text-emerald-800' : 'border-amber-300 bg-amber-50 text-amber-800'}`}>
                  {capacityInfo.sufficient
                    ? L(
                        `Kjerneevaluering på ${formatAllocationDate(date)}: tilgjengelig ${money(typeof capacityInfo.available === 'number' ? capacityInfo.available : 0, 2)} – valgt beløp kan allokeres (hele tidslinjen simulert).`,
                        `Core evaluation on ${formatAllocationDate(date)}: available ${money(typeof capacityInfo.available === 'number' ? capacityInfo.available : 0, 2)} – the chosen amount can be allocated (whole timeline simulated).`,
                        `Đánh giá của Core ngày ${formatAllocationDate(date)}: còn ${money(typeof capacityInfo.available === 'number' ? capacityInfo.available : 0, 2)} – số tiền đã chọn có thể phân bổ (đã mô phỏng toàn bộ dòng thời gian).`
                      )
                    : L(
                        `Kjerneevaluering på ${formatAllocationDate(date)}: tilgjengelig ${money(typeof capacityInfo.available === 'number' ? capacityInfo.available : 0, 2)} – valgt beløp overstiger og vil bli avvist. Senk beløpet eller velg datoen det gjenstående beløpet kan kobles (${formatAllocationDate(selectedCandidate.earliestAllocatableDate)}).`,
                        `Core evaluation on ${formatAllocationDate(date)}: available ${money(typeof capacityInfo.available === 'number' ? capacityInfo.available : 0, 2)} – the chosen amount exceeds it and will be rejected. Lower the amount or choose the date the remaining balance can be linked (${formatAllocationDate(selectedCandidate.earliestAllocatableDate)}).`,
                        `Đánh giá của Core ngày ${formatAllocationDate(date)}: còn ${money(typeof capacityInfo.available === 'number' ? capacityInfo.available : 0, 2)} – số tiền đã chọn vượt mức và sẽ bị từ chối. Giảm số tiền hoặc chọn ngày toàn bộ số dư gắn được (${formatAllocationDate(selectedCandidate.earliestAllocatableDate)}).`
                      )}
                </p>
              )}
              {capacityInfo && capacityInfo.timelineValid === false && (
                <p role="alert" className="rounded-lg border border-rose-300 bg-rose-50 px-3 py-2 text-[13px] font-medium text-rose-800">
                  {L(
                    `Simulering av å sette inn ${money(parseFloat(amount) || 0, 2)} på ${formatAllocationDate(date)} bryter kapasiteten lenger ut i tidslinjen – bokføring vil bli avvist: ${capacityInfo.conflictReason || capacityInfo.reason || 'kapasitet overskredet'}. Velg et lavere beløp eller en senere dato.`,
                    `Simulating the insertion of ${money(parseFloat(amount) || 0, 2)} on ${formatAllocationDate(date)} breaks capacity later in the timeline – the booking will be rejected: ${capacityInfo.conflictReason || capacityInfo.reason || 'capacity exceeded'}. Choose a lower amount or a later date.`,
                    `Mô phỏng chèn ${money(parseFloat(amount) || 0, 2)} ngày ${formatAllocationDate(date)} làm vỡ sức chứa ở thời điểm sau trên dòng thời gian – lần ghi sẽ bị từ chối: ${capacityInfo.conflictReason || capacityInfo.reason || 'vượt sức chứa'}. Chọn số nhỏ hơn hoặc ngày muộn hơn.`
                  )}
                </p>
              )}
              {capacityInfo && capacityInfo.status === 'rejected' && capacityInfo.timelineValid !== false && (
                <p className="rounded-lg border border-amber-300 bg-amber-50 px-3 py-2 text-[13px] font-medium text-amber-800">
                  {L(
                    `Kjerneevaluering på ${formatAllocationDate(date)}: ${capacityInfo.reason || capacityInfo.conflictReason || 'avvist'}`,
                    `Core evaluation on ${formatAllocationDate(date)}: ${capacityInfo.reason || capacityInfo.conflictReason || 'rejected'}`,
                    `Đánh giá của Core ngày ${formatAllocationDate(date)}: ${capacityInfo.reason || capacityInfo.conflictReason || 'bị từ chối'}`
                  )}
                </p>
              )}
              {!capacityInfo && !allocationDateNeedsWarning(date, selectedCandidate) &&
                suggestedAllocationDate(selectedCandidate, selectedCandidate.date) && (
                  <p className="rounded-lg border border-blue-200 bg-blue-50/60 px-3 py-2 text-[13px] text-blue-800">
                    {L(
                      `Foreslått dato ${formatAllocationDate(suggestedAllocationDate(selectedCandidate, selectedCandidate.date))} – fra denne datoen er alle tidligere frakoblinger virksomme, så hele det gjenstående beløpet kan kobles. Du kan velge en annen dato; mindre beløp kan være gyldige tidligere.`,
                      `Suggested date ${formatAllocationDate(suggestedAllocationDate(selectedCandidate, selectedCandidate.date))} – from this date all earlier unlinks are in effect, so the whole remaining balance can be linked. You may choose another date; smaller amounts may be valid earlier.`,
                      `Ngày đề xuất ${formatAllocationDate(suggestedAllocationDate(selectedCandidate, selectedCandidate.date))} – từ ngày này mọi lần gỡ trước đó có hiệu lực nên toàn bộ số dư còn lại gắn được. Bạn có thể chọn ngày khác; số nhỏ hơn có thể hợp lệ sớm hơn.`
                    )}
                  </p>
                )}

              <label className={label}>
                {L('Dokumentasjon / Vedlegg (valgfritt)', 'Documentation / Evidence (optional)', 'Chứng từ đính kèm (tùy chọn)')}
                <span className="mt-1 flex flex-wrap items-center gap-2">
                  <span className={secondaryButtonClass + ' cursor-pointer'}>
                    {L('Velg filer', 'Choose files', 'Chọn tệp')}
                  </span>
                  <span className="text-[13px] text-slate-500">
                    {files.map(f => f.name).join(', ') || L('Ingen filer valgt', 'No files selected', 'Chưa chọn tệp')}
                  </span>
                </span>
                <input
                  type="file"
                  multiple
                  accept=".pdf,.png,.jpg,.jpeg"
                  className="sr-only"
                  onChange={e =>
                    setFiles(
                      Array.from(e.target.files || []).map(file => ({
                        name: file.name,
                        file
                      }))
                    )
                  }
                />
              </label>
            </>
          )}
        </>
      )}

      <div className="flex justify-end gap-2 border-t border-slate-100 pt-3.5">
        <button type="button" className={secondaryButtonClass + ' ' + focusClass} onClick={onClose}>
          {L('Avbryt', 'Cancel', 'Hủy')}
        </button>
        <button
          type="submit"
          disabled={!selectedCandidate || selectedCandidate.status === 'legacyConsumed' || busy}
          className={primaryButtonClass + ' ' + focusClass}
        >
          {busy
            ? L('Kobler…', 'Linking…', 'Đang gắn…')
            : L('Koble postering', 'Link posting', 'Xác nhận gắn')}
        </button>
      </div>
    </form>
  );
}
