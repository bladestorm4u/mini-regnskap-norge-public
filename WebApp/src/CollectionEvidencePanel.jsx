import React, { useRef, useState } from 'react';
import { ChevronDown, ChevronRight } from 'lucide-react';
import WorkspaceInput from './WorkspaceInput.jsx';

const labels = {
  no: { title:'Oppfølging av faktura', intro:'Registrer dokumenterte hendelser. Registreringen sender ikke purringer eller inkasso.', add:'Registrer hendelse', type:'Hendelse', date:'Dato for hendelsen', recorded:'Registrert dato', channel:'Kanal', deadline:'Frist i varselet', declarer:'Oppgitt av', reviewer:'Kontrollert av', rationale:'Beskrivelse og grunnlag', files:'Dokumentasjon', choose:'Velg dokumentasjon', save:'Lagre hendelse', cancel:'Avbryt', empty:'Ingen hendelser er registrert.', count:'Registrerte purringer', caution:'Antall purringer og tid alene bekrefter ikke vilkårene for tapsføring. Grunnlaget må vurderes separat.', names:'Oppgi to forskjellige personer og legg ved dokumentasjon.', dateError:'Kontroller datoene. Inkassovarsel må sendes etter forfall og ha minst 14 dagers frist fra varselet.', paid:'Fakturaen har ikke utestående hovedstol. Nye oppfølgingshendelser kan ikke registreres.', disputed:'Inkasso er sperret mens kravet er omtvistet.', origin:'Bekreft opprinnelig MVA-termin', originHelp:'For eldre fakturaer uten registrert termin. Opplysningene lagres som attestasjon, ikke som bekreftelse på innsending.', year:'År', annual:'Årlig', term:'Termin', prior:'Tidligere bekreftelse som erstattes', verify:'Lagre bekreftelse', originCurrent:'Opprinnelig MVA-termin', saved:'Registreringen er lagret.', conflict:'Kun åpne fakturaer kan følges opp.', more:'Vis detaljer', reminder:'Purring', inkassoNotice:'Inkassovarsel', collectionCase:'Inkassosak', dispute:'Registrer tvist', disputeResolved:'Tvist avklart', email:'E-post', letter:'Brev', other:'Annen skriftlig kanal', current:'Aktiv tvist', established:'Sikkerhet etablert', released:'Sikkerhet frigitt', revalued:'Sikkerhet revurdert', realised:'Sikkerhet realisert', evidenceNotice:'Minst ett dokument er påkrevd. Navnene er attestasjoner, ikke elektronisk identitetskontroll.' },
  en: { title:'Invoice follow-up', intro:'Record documented events. Recording does not send a reminder or collection notice.', add:'Record event', type:'Event', date:'Event date', recorded:'Recorded date', channel:'Channel', deadline:'Notice deadline', declarer:'Declared by', reviewer:'Reviewed by', rationale:'Description and basis', files:'Evidence', choose:'Choose evidence', save:'Save event', cancel:'Cancel', empty:'No events recorded.', count:'Reminders recorded', caution:'Reminders and elapsed time alone do not establish eligibility to write off VAT. Assess all requirements separately.', names:'Enter two different people and attach evidence.', dateError:'Check the dates. A collection notice must follow the invoice due date and allow at least 14 days from notice.', paid:'The invoice has no outstanding principal. New follow-up events cannot be recorded.', disputed:'Collection is blocked while the claim is disputed.', origin:'Verify original VAT period', originHelp:'For older invoices without a recorded period. This records an attestation, not proof of tax submission.', year:'Year', annual:'Annual', term:'VAT period', prior:'Previous verification being superseded', verify:'Save verification', originCurrent:'Original VAT period', saved:'Saved.', conflict:'Only open invoices can be followed up.', more:'Show details', reminder:'Reminder', inkassoNotice:'Collection notice', collectionCase:'Collection case', dispute:'Record dispute', disputeResolved:'Dispute resolved', email:'Email', letter:'Letter', other:'Other written channel', current:'Active dispute', established:'Security established', released:'Security released', revalued:'Security revalued', realised:'Security realised', evidenceNotice:'At least one document is required. Names are attestations, not electronic identity verification.' },
  vi: { title:'Theo dõi hóa đơn', intro:'Ghi nhận sự kiện đã có chứng từ. Thao tác này không gửi nhắc nợ hoặc thông báo thu hồi.', add:'Ghi nhận sự kiện', type:'Sự kiện', date:'Ngày sự kiện', recorded:'Ngày ghi nhận', channel:'Hình thức', deadline:'Hạn trong thông báo', declarer:'Người khai', reviewer:'Người kiểm tra', rationale:'Mô tả và căn cứ', files:'Chứng từ', choose:'Chọn chứng từ', save:'Lưu sự kiện', cancel:'Hủy', empty:'Chưa ghi nhận sự kiện.', count:'Số lần nhắc đã ghi', caution:'Số lần nhắc và thời gian chưa đủ để kết luận được điều chỉnh MVA. Các điều kiện cần được đánh giá riêng.', names:'Nhập hai người khác nhau và đính kèm chứng từ.', dateError:'Kiểm tra ngày. Thông báo thu hồi phải sau hạn hóa đơn và cho ít nhất 14 ngày kể từ ngày gửi.', paid:'Hóa đơn không còn nợ gốc. Không thể ghi thêm sự kiện theo dõi.', disputed:'Không thể thu hồi thông thường khi khoản nợ đang tranh chấp.', origin:'Xác minh kỳ MVA gốc', originHelp:'Dành cho hóa đơn cũ chưa ghi kỳ. Đây là lời xác nhận, không chứng minh đã nộp cho cơ quan thuế.', year:'Năm', annual:'Cả năm', term:'Kỳ MVA', prior:'Xác minh trước được thay thế', verify:'Lưu xác minh', originCurrent:'Kỳ MVA gốc', saved:'Đã lưu.', conflict:'Chỉ theo dõi hóa đơn còn nợ.', more:'Xem chi tiết', reminder:'Nhắc thanh toán', inkassoNotice:'Thông báo thu hồi nợ', collectionCase:'Hồ sơ thu hồi', dispute:'Ghi nhận tranh chấp', disputeResolved:'Tranh chấp đã giải quyết', email:'Email', letter:'Thư', other:'Hình thức bằng văn bản khác', current:'Đang tranh chấp', established:'Đã thiết lập tài sản bảo đảm', released:'Đã giải tỏa bảo đảm', revalued:'Đã định giá lại bảo đảm', realised:'Đã xử lý tài sản bảo đảm', evidenceNotice:'Cần ít nhất một chứng từ. Tên là thông tin tự xác nhận, không phải xác thực danh tính điện tử.' }
};

function addCalendarMonths(isoDate, monthsToAdd) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(isoDate || ''));
  if (!m) return '';
  const y0 = Number(m[1]), m0 = Number(m[2]) - 1, d0 = Number(m[3]);
  const totalMonths = y0 * 12 + m0 + Number(monthsToAdd || 0);
  const y1 = Math.floor(totalMonths / 12);
  const m1 = totalMonths % 12;
  const maxDay = new Date(Date.UTC(y1, m1 + 1, 0)).getUTCDate();
  const d1 = Math.min(d0, maxDay);
  return `${String(y1).padStart(4, '0')}-${String(m1 + 1).padStart(2, '0')}-${String(d1).padStart(2, '0')}`;
}

function addCalendarDays(isoDate, daysToAdd) {
  const ms = Date.parse(`${isoDate}T00:00:00Z`);
  if (!Number.isFinite(ms)) return isoDate;
  return new Date(ms + Number(daysToAdd || 0) * 86400000).toISOString().slice(0, 10);
}

export function computeRelatedPartyCutoff(invoicedOn, vatPeriodYear, factsEstablishedOn, extensionDays = 0, language = 'no') {
  const pick = (no, en, vi) => language === 'vi' ? vi : language === 'en' ? en : no;
  const baseCutoffDate = addCalendarMonths(invoicedOn, 24);
  const ext = Math.max(0, Number(extensionDays || 0));
  const effectiveCutoffDate = baseCutoffDate ? addCalendarDays(baseCutoffDate, ext) : '';
  const transitionExemptPre2026 = Number(vatPeriodYear) > 0 && Number(vatPeriodYear) <= 2025;
  if (transitionExemptPre2026) {
    return {
      invoicedOn,
      baseCutoffDate,
      effectiveCutoffDate,
      extensionDays: ext,
      isExpired: false,
      approachingExpiry: false,
      daysRemaining: null,
      transitionExemptPre2026: true,
      mvaBranchPermanentlyLocked: false,
      explanation: pick('Overgangsregel (LOV-2025-12-22-121 del III): Opprinnelig MVA-termin <= 2025 har ingen 24-måneders avskjæringsfrist.', 'Transitional rule (LOV-2025-12-22-121 part III): an original VAT period <= 2025 has no 24-month cut-off.', 'Quy tắc chuyển tiếp (LOV-2025-12-22-121 phần III): kỳ MVA gốc <= 2025 không có hạn chót 24 tháng.')
    };
  }
  const checkDate = String(factsEstablishedOn || todayLocal());
  const cutoffMs = Date.parse(`${effectiveCutoffDate}T00:00:00Z`);
  const checkMs = Date.parse(`${checkDate}T00:00:00Z`);
  const daysRemaining = Number.isFinite(cutoffMs) && Number.isFinite(checkMs) ? Math.round((cutoffMs - checkMs) / 86400000) : null;
  const isExpired = Boolean(effectiveCutoffDate && checkDate > effectiveCutoffDate);
  const approachingExpiry = Boolean(!isExpired && daysRemaining !== null && daysRemaining >= 0 && daysRemaining <= 90);
  return {
    invoicedOn,
    baseCutoffDate,
    effectiveCutoffDate,
    extensionDays: ext,
    isExpired,
    approachingExpiry,
    daysRemaining,
    transitionExemptPre2026: false,
    mvaBranchPermanentlyLocked: isExpired,
    explanation: isExpired
      ? pick(`Avskjæringsfristen er passert per ${effectiveCutoffDate} på grunnlag av de oppgitte opplysningene. Har det vært offentlig gjeldsforhandling, bobehandling eller rekonstruksjon, må disse periodene deklareres — de kan forlenge fristen.`, `The cut-off has passed per ${effectiveCutoffDate} on the basis of the declared facts. If there has been public debt negotiation, estate administration or reconstruction, those periods must be declared — they can extend the deadline.`, `Hạn chót đã qua tính đến ngày ${effectiveCutoffDate} dựa trên thông tin đã khai. Nếu từng có thương lượng nợ công, xử lý tài sản phá sản hoặc tái cấu trúc, phải khai báo các khoảng đó — chúng có thể kéo dài hạn.`)
      : approachingExpiry
        ? pick(`Varsel: 24-måneders avskjæringsfrist for nærstående (FMVA § 4-7-2) utløper ${effectiveCutoffDate} (${daysRemaining} dager igjen). Tapet må være endelig konstatert innen fristen.`, `Warning: the 24-month cut-off for related parties (FMVA § 4-7-2) expires on ${effectiveCutoffDate} (${daysRemaining} days left). The loss must be finally established by the deadline.`, `Cảnh báo: hạn chót 24 tháng cho bên liên quan (FMVA § 4-7-2) hết ngày ${effectiveCutoffDate} (còn ${daysRemaining} ngày). Tổn thất phải được xác định cuối cùng trước hạn.`)
        : pick(`24-måneders avskjæringsfrist for nærstående (FMVA § 4-7-2): tapet må være endelig konstatert senest ${effectiveCutoffDate}.`, `24-month cut-off for related parties (FMVA § 4-7-2): the loss must be finally established no later than ${effectiveCutoffDate}.`, `Hạn chót 24 tháng cho bên liên quan (FMVA § 4-7-2): tổn thất phải được xác định cuối cùng chậm nhất ngày ${effectiveCutoffDate}.`)
  };
}

export function validateFactsEstablishedDate(ground, factsEstablishedOn, assessmentDate, invoiceDueOn, reminderDates = [], language = 'no') {
  const pick = (no, en, vi) => language === 'vi' ? vi : language === 'en' ? en : no;
  const pattern = /^\d{4}-\d{2}-\d{2}$/;
  if (!pattern.test(String(factsEstablishedOn || '')) || !pattern.test(String(assessmentDate || ''))) {
    return { valid: false, reason: pick('Oppgi gyldig dato konstatert og vurderingsdato.', 'Enter a valid established date and assessment date.', 'Nhập ngày xác định và ngày đánh giá hợp lệ.') };
  }
  if (factsEstablishedOn > assessmentDate) {
    return { valid: false, reason: pick('Dato konstatert kan ikke være senere enn bokførings-/vurderingsdato.', 'The established date cannot be later than the booking/assessment date.', 'Ngày xác định không được sau ngày ghi sổ/đánh giá.') };
  }
  if (ground === 'sixMonthsAfterDueWithThreeReminders' || ground === 'sixMonthsThreeReminders') {
    if (!pattern.test(String(invoiceDueOn || ''))) {
      return { valid: false, reason: pick('Fakturaens forfallsdato mangler for vurdering av 6 måneder etter forfall.', 'The invoice due date is missing for the assessment of 6 months after the due date.', 'Thiếu ngày đến hạn của hóa đơn để xét điều kiện 6 tháng sau ngày đến hạn.') };
    }
    const sixMonthsDate = addCalendarMonths(invoiceDueOn, 6);
    if (!sixMonthsDate || factsEstablishedOn < sixMonthsDate) {
      return { valid: false, reason: pick(`Vilkåret om 6 måneder etter forfall (${sixMonthsDate}) er ikke oppfylt på dato konstatert (${factsEstablishedOn}).`, `The condition of 6 months after the due date (${sixMonthsDate}) is not met on the established date (${factsEstablishedOn}).`, `Điều kiện 6 tháng sau ngày đến hạn (${sixMonthsDate}) chưa đạt tại ngày xác định (${factsEstablishedOn}).`) };
    }
    const validReminders = (Array.isArray(reminderDates) ? reminderDates : []).filter(d => pattern.test(String(d || '')) && d > invoiceDueOn && d <= factsEstablishedOn);
    if (validReminders.length < 3) {
      return { valid: false, reason: pick(`Minst 3 dokumenterte purringer må foreligge senest på dato konstatert (${validReminders.length} av 3 registrert innen ${factsEstablishedOn}).`, `At least 3 documented reminders must exist by the established date (${validReminders.length} of 3 recorded by ${factsEstablishedOn}).`, `Cần ít nhất 3 lần nhắc có chứng từ tính đến ngày xác định (đã ghi ${validReminders.length} trên 3 trước ${factsEstablishedOn}).`) };
    }
  }
  return { valid: true, reason: '' };
}

export function collectionNoticeHasValidDates(occurredOn, deadline, invoiceDueOn) {
  const pattern = /^\d{4}-\d{2}-\d{2}$/;
  if (![occurredOn, deadline, invoiceDueOn].every(s => pattern.test(s || ''))) return false;
  const parse = s => { const n = Date.parse(`${s}T00:00:00Z`); return Number.isFinite(n) && new Date(n).toISOString().slice(0, 10) === s ? n : NaN; };
  const occurred = parse(occurredOn), due = parse(invoiceDueOn), end = parse(deadline);
  return Number.isFinite(occurred) && Number.isFinite(due) && Number.isFinite(end) && occurred > due && end - occurred >= 14 * 86400000;
}
export function isDistinctReview(declaredBy, reviewedBy) {
  const a = String(declaredBy || '').trim().toLocaleLowerCase(), b = String(reviewedBy || '').trim().toLocaleLowerCase();
  return Boolean(a && b && a !== b);
}
const todayLocal = () => { const d = new Date(); return `${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`; };
// FIX2-A (K2-F14/F15): a fresh random operation ID per BUSINESS INTENT — never
// derived from any business field. Kept across retries/reloads of the same
// uncommitted draft (sessionStorage), renewed after a successful commit.
const randomOpID = () => (typeof crypto !== 'undefined' && crypto.randomUUID)
  ? crypto.randomUUID()
  : `op-${Date.now()}-${Math.random().toString(16).slice(2)}`;
const pendingOpID = (key) => {
  try {
    const existing = sessionStorage.getItem(key);
    if (existing) return existing;
    const fresh = randomOpID();
    sessionStorage.setItem(key, fresh);
    return fresh;
  } catch { return randomOpID(); }
};
const clearPendingOpID = (key) => { try { sessionStorage.removeItem(key); } catch { /* ignore */ } };
// FIX2-G (K2-F21): union length (in days) of the declared extension periods,
// clamped to [clockStart, anchor] — mirrors the Core's computedExtensionDays
// semantics: only statutory kinds (the dropdown offers no others), overlaps
// counted once, an open-ended period counts up to the anchor.
const unionExtensionDays = (periods = [], clockStart = '', anchor = '') => {
  const ranges = (Array.isArray(periods) ? periods : [])
    .filter(p => p && p.kind && /^\d{4}-\d{2}-\d{2}$/.test(String(p.startOn || '')))
    .map(p => {
      const end = (!p.endOn || !/^\d{4}-\d{2}-\d{2}$/.test(String(p.endOn))) ? anchor : String(p.endOn);
      const start = String(p.startOn) < clockStart ? clockStart : String(p.startOn);
      return start <= end ? [start, end] : null;
    })
    .filter(Boolean)
    .sort((a, b) => a[0].localeCompare(b[0]));
  let days = 0, covered = [];
  const dayMs = 86400000;
  for (const [s, e] of ranges) {
    const seg = [s > (covered[1] || '') ? s : covered[1] || s, e];
    if (seg[0] > seg[1]) continue;
    const segDays = Math.round((Date.parse(`${seg[1]}T00:00:00Z`) - Date.parse(`${seg[0]}T00:00:00Z`)) / dayMs) + 1;
    if (segDays > 0) days += segDays;
    if (!covered.length || e > covered[1]) covered = [covered[0] || s, e];
  }
  return days;
};
const hasOpenExtensionPeriod = (periods = []) => (Array.isArray(periods) ? periods : []).some(p => p && p.kind && !p.endOn);
const input = 'mt-1 w-full rounded-lg border border-slate-200 bg-surface px-3 py-2.5 text-sm text-slate-800 outline-none focus:border-blue-500 focus:ring-2 focus:ring-blue-100';
const label = 'block text-[13px] font-medium text-slate-600';
const fileEntries = event => Array.from(event.target.files || []).map(file => ({name:file.name, file}));

async function encodeBridgeFiles(files = []) {
  return Promise.all((files || []).map(async item => {
    if (item.nativePath) return { nativePath: item.nativePath, name: item.name };
    if (item.contentBase64) return { name: item.name, contentBase64: item.contentBase64 };
    if (!item.file) throw new Error('Velg vedlegget på nytt.');
    const bytes = new Uint8Array(await item.file.arrayBuffer());
    let data = '';
    for (let i = 0; i < bytes.length; i += 8192) data += String.fromCharCode(...bytes.subarray(i, i + 8192));
    return { name: item.name, contentBase64: btoa(data) };
  }));
}

async function callNativeBridge(action, payload = {}) {
  const channel = typeof window !== 'undefined' ? window.webkit?.messageHandlers?.miniRegnskap : null;
  if (!channel) throw new Error('Native bro er ikke tilgjengelig.');
  const formatted = { ...payload };
  if (Array.isArray(formatted.files) && formatted.files.length) {
    formatted.files = await encodeBridgeFiles(formatted.files);
  } else {
    delete formatted.files;
  }
  const result = await channel.postMessage({ action, payload: formatted });
  if (result?.error) throw new Error(result.error);
  return result;
}

// FIX-G (K2-F10): labels follow the actual wording of FMVA § 4-7-1 a–d
// (tvangsinnfordring/inkasso forgjeves = a; 6 months + 3 reminders with
// normal intervals and circumstances showing the debt is lost = b;
// insolvency proceedings where the estate does not cover = c; other cases
// clearly lost = d). The label is separated from the conditions displayed
// under each option; opening a proceeding alone is never sufficient.
const k2GroundOptions = [
  {
    value: 'unsuccessfulEnforcement',
    label: { no: 'a) Forgjeves tvangsinnfordring eller inkasso', en: 'a) Unsuccessful enforcement or debt collection', vi: 'a) Cưỡng chế thu hồi hoặc thu nợ không kết quả' },
    conditions: { no: 'Resultatløs utleggsforretning eller annen mislykket tvangsinnndrivelse/inkasso, dokumentert.', en: 'Unsuccessful enforcement proceedings or other failed compulsory collection, documented.', vi: 'Thi hành án không kết quả hoặc biện pháp thu hồi bắt buộc khác thất bại, có chứng từ.' }
  },
  {
    value: 'sixMonthsAfterDueWithThreeReminders',
    label: { no: 'b) Minst 6 måneder etter forfall og minst 3 purringer', en: 'b) At least 6 months after the due date and at least 3 reminders', vi: 'b) Ít nhất 6 tháng sau ngày đến hạn và ít nhất 3 lần nhắc thanh toán' },
    conditions: { no: 'Purringskrav sendt med normale mellomrom, og samlede omstendigheter viser at kravet er tapt. Antall purringer alene er ikke tilstrekkelig.', en: 'Reminders sent at normal intervals, and the circumstances as a whole show the claim is lost. The number of reminders alone is not sufficient.', vi: 'Nhắc thanh toán gửi với khoảng cách bình thường, và tổng thể hoàn cảnh cho thấy khoản nợ đã mất. Chỉ số lần nhắc là chưa đủ.' }
  },
  {
    value: 'insolvencyProceedings',
    label: { no: 'c) Konkurs, gjeldsforhandling eller offentlig administrasjon', en: 'c) Bankruptcy, debt negotiations or public administration', vi: 'c) Phá sản, thương lượng nợ hoặc quản lý công' },
    conditions: { no: 'Boet/ordningen dekker ikke kravet. Konkursåpning alene er ikke bevis for at kravet er tapt.', en: 'The estate/scheme does not cover the claim. The opening of bankruptcy alone is not proof that the claim is lost.', vi: 'Tài sản phá sản/chương trình không đủ trả khoản nợ. Chỉ việc mở phá sản không phải là bằng chứng khoản nợ đã mất.' }
  },
  {
    value: 'debtRemissionOrComposition',
    label: { no: 'Offentlig akkord / gjeldsnedsettelse pga. manglende betalingsevne', en: 'Public composition / debt reduction due to inability to pay', vi: 'Hòa giải công / giảm nợ do không có khả năng thanh toán' },
    conditions: { no: 'Akkord eller ettergivelse fordi skyldneren mangler betalingsevne, dokumentert.', en: 'Composition or remission because the debtor lacks the ability to pay, documented.', vi: 'Hòa giải hoặc miễn giảm vì con nợ không có khả năng thanh toán, có chứng từ.' }
  },
  {
    value: 'clearlyNonRecoverable',
    label: { no: 'd) Annet tilfelle som klart viser at kravet er tapt', en: 'd) Another case that clearly shows the claim is lost', vi: 'd) Trường hợp khác cho thấy rõ khoản nợ đã mất' },
    conditions: { no: 'Samlet vurdering av omstendighetene viser klart at kravet ikke vil bli betalt.', en: 'An overall assessment of the circumstances clearly shows the claim will not be paid.', vi: 'Đánh giá tổng thể hoàn cảnh cho thấy rõ khoản nợ sẽ không được thanh toán.' }
  }
];

export default function CollectionEvidencePanel({
  transaction,
  language='no',
  cardClass='',
  secondaryButtonClass='',
  primaryButtonClass='',
  focusClass='',
  // FIX-G (K2-F12): the company's real bank accounts (name · number · GL) for
  // the recovery bank selection, instead of asking for a raw "1920".
  bankAccounts,
  onRecordEvent,
  onRecordSecurity,
  onVerifyOrigin,
  onEvaluateBadDebt,
  onPreviewBadDebtWriteOff,
  onCommitBadDebtWriteOff,
  onRecordBadDebtRecovery,
  onReverseBadDebtWriteOff,
  defaultExpanded=false,
  defaultK2Open=false
}) {
  const L = labels[language] || labels.no;
  const T = (no,en,vi) => language === 'vi' ? vi : language === 'en' ? en : no;
  const invoiceID = transaction.documentID;
  const journalID = transaction.journalID || transaction.id;
  const events = Array.isArray(transaction.collectionWorkflowEvents) ? transaction.collectionWorkflowEvents : [];
  const security = Array.isArray(transaction.securityEvents) ? transaction.securityEvents : [];
  const badDebtCases = Array.isArray(transaction.badDebtCases) ? transaction.badDebtCases : [];
  const existingPaths = Array.isArray(transaction.existingEvidencePaths) ? transaction.existingEvidencePaths : [];
  const [panelOpen, setPanelOpen] = useState(defaultExpanded), [eventOpen, setEventOpen] = useState(false), [originOpen, setOriginOpen] = useState(false), [k2Open, setK2Open] = useState(defaultK2Open), [busy, setBusy] = useState(false), [message, setMessage] = useState('');
  const [event, setEvent] = useState({ kind:'reminder', occurredOn:todayLocal(), recordedOn:todayLocal(), channel:'email', deadline:'', declaredBy:'', reviewedBy:'', rationale:'', recoverableAmount:'', securityType:'', reviewerRole:'', files:[] });
  const [origin, setOrigin] = useState({ year:'', term:'', declaredBy:'', reviewedBy:'', reviewedOn:todayLocal(), rationale:'', priorEventID:'', files:[] });
  const principal = Number(transaction.principalRemainingAmount ?? transaction.remainingAmount ?? 0);
  const paid = !Number.isFinite(principal) || principal <= 0;
  const disputed = Boolean(transaction.isDisputed);
  const recordLocked = paid || !invoiceID || !onRecordEvent;
  const securityKind = ['established','released','revalued','realised'].includes(event.kind);
  const warnings = (event.kind === 'inkassoNotice' || event.kind === 'collectionCase') && disputed;
  const sorted = [...events, ...security].sort((a,b) => String(b.occurredOn || b.effectiveOn || '').localeCompare(String(a.occurredOn || a.effectiveOn || '')) || String(a.id || '').localeCompare(String(b.id || '')));
  const reminderEvents = events.filter(item => item.kind === 'reminder');
  const reminderCount = reminderEvents.length;
  const latestEvent = sorted[0];
  const setE = patch => setEvent(value => ({...value,...patch}));
  const setO = patch => setOrigin(value => ({...value,...patch}));

  const [k2, setK2] = useState({
    ground: 'insolvencyProceedings',
    waiverClassification: 'inability',
    amount: principal > 0 ? String(principal.toFixed(2)) : '',
    factsEstablishedOn: todayLocal(),
    date: todayLocal(),
    // FIX-A (K2-F01): explicit tri-state; default is unknown — never preselected
    // unrelated.
    relationshipStatus: 'unknown',
    relatedPartyBasisText: '',
    // FIX-C (K2-F03): the attested invoicing basis behind the 24-month clock.
    invoicingBasis: '',
    invoicedOnAttested: '',
    extensionDays: 0,
    // FIX-D (K2-F04): collection activity and interval review are attested
    // separately from the reminder count.
    collectionActivityAttested: false,
    intervalReviewReviewer: '',
    intervalReviewReviewedOn: todayLocal(),
    intervalReviewRationale: '',
    // FIX-F (K2-F09): '' = not recorded, 'claimed' / 'notClaimed' are explicit.
    actuallyClaimedTax: '',
    claimedTaxYear: '',
    allowAccountingOnlyWhenVATIneligible: false,
    // FIX2-A: the operation ID of the CURRENT write-off intent.
    writeOffOpID: randomOpID(),
    // FIX2-G (K2-F21): declared extension periods (FMVA § 4-7-2).
    extensionPeriods: [],
    declaredBy: '',
    reviewedBy: '',
    rationale: '',
    useExistingEvidence: existingPaths.length > 0,
    files: []
  });
  const [k2Evaluation, setK2Evaluation] = useState(null);
  const [k2Preview, setK2Preview] = useState(null);
  const [caseAction, setCaseAction] = useState({ caseID: '', mode: '', amount: '', date: todayLocal(), paymentAccount: '', bankAccountID: '', recoveryJournalID: '', reason: '', declaredBy: '', reviewedBy: '', opID: '', files: [] });
  // FIX-E (K2-F08): ANY change to the assessment inputs invalidates the preview —
  // the commit button stays locked until a fresh preview has been made.
  const setK = patch => { setK2(v => ({ ...v, ...patch })); setK2Preview(null); };
  // FIX2-B (K2-F19): every preview request carries a sequence number; a late
  // response that is no longer the newest is discarded, so the displayed
  // preview is always the one for the CURRENT inputs.
  const previewSeq = useRef(0);

  const originYear = Number(transaction.vatOrigin?.year || String(transaction.invoiceDate || transaction.date || '2026').slice(0, 4) || 2026);
  const invoicedOn = String(transaction.invoiceDate || transaction.date || transaction.dueDate || '2026-01-01');
  // FIX-C (K2-F03): the 24-month clock the UI displays follows the attested
  // invoicing basis, matching Core — never silently the issue date.
  const clockInvoicedOn = (k2.relationshipStatus === 'related' && k2.invoicingBasis === 'shouldHaveBeen' && /^\d{4}-\d{2}-\d{2}$/.test(k2.invoicedOnAttested || ''))
    ? k2.invoicedOnAttested : invoicedOn;
  // FIX2-G (K2-F21): the displayed cutoff follows the DECLARED extension
  // periods; an open-ended period keeps the verdict at "manual assessment".
  const declaredExtensionDays = unionExtensionDays(k2.extensionPeriods, clockInvoicedOn, k2.factsEstablishedOn);
  const extensionPeriodOpen = hasOpenExtensionPeriod(k2.extensionPeriods);
  const localCutoff = computeRelatedPartyCutoff(clockInvoicedOn, originYear, k2.factsEstablishedOn, declaredExtensionDays, language);
  const isRelatedSelected = k2.relationshipStatus === 'related';
  const cutoffStatus = isRelatedSelected ? localCutoff : (transaction.relatedPartyCutoff || localCutoff);
  const dateCheck = validateFactsEstablishedDate(
    k2.ground,
    k2.factsEstablishedOn,
    k2.date,
    transaction.dueDate || '',
    reminderEvents.map(r => r.occurredOn),
    language
  );
  const isGoodwillWaiver = k2.ground === 'debtRemissionOrComposition' && k2.waiverClassification === 'goodwill';
  const mvaLockedByRelatedCutoff = Boolean(isRelatedSelected && localCutoff.mvaBranchPermanentlyLocked);
  // FIX-G (K2-F12): Norwegian number formatting for the K2 section.
  const fmtKr = v => {
    const locale = language === 'en' ? 'en-GB' : language === 'vi' ? 'vi-VN' : 'nb-NO';
    return new Intl.NumberFormat(locale, { minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(Number(v || 0)) + ' kr';
  };

  const buildK2Payload = (extra = {}) => ({
    invoiceID,
    companyOrganizationNumber: transaction.companyOrganizationNumber || '',
    expectedRevision: transaction.ledgerRevision,
    amount: k2.amount || String(principal.toFixed(2)),
    date: k2.date,
    factsEstablishedOn: k2.factsEstablishedOn,
    ground: k2.ground,
    insolvencyDocumented: k2.ground === 'insolvencyProceedings',
    enforcementDocumented: k2.ground === 'unsuccessfulEnforcement',
    // FIX-D (K2-F04): explicit attestation only — never inferred from the ground.
    collectionActivityDocumented: Boolean(k2.collectionActivityAttested),
    remissionOrCompositionDocumented: k2.ground === 'debtRemissionOrComposition',
    overallAssessmentDocumented: k2.ground === 'clearlyNonRecoverable',
    isInabilityOrAccordWaiver: k2.ground !== 'debtRemissionOrComposition' || k2.waiverClassification === 'inability',
    isCommercialGoodwillWaiver: isGoodwillWaiver,
    // FIX-A (K2-F01)
    relationshipStatus: k2.relationshipStatus,
    relatedPartyBasisText: k2.relationshipStatus === 'confirmedUnrelated' ? k2.relatedPartyBasisText : '',
    // FIX-C (K2-F03)
    invoicingBasis: k2.relationshipStatus === 'related' && k2.invoicingBasis ? k2.invoicingBasis : undefined,
    invoicedOnAttested: k2.relationshipStatus === 'related' && k2.invoicingBasis === 'shouldHaveBeen' ? k2.invoicedOnAttested : undefined,
    invoicedOnReviewer: k2.relationshipStatus === 'related' ? k2.reviewedBy : undefined,
    // FIX-D (K2-F04): separately attested interval review
    intervalReviewReviewer: k2.ground === 'sixMonthsAfterDueWithThreeReminders' ? k2.intervalReviewReviewer : undefined,
    intervalReviewReviewedOn: k2.ground === 'sixMonthsAfterDueWithThreeReminders' ? k2.intervalReviewReviewedOn : undefined,
    intervalReviewRationale: k2.ground === 'sixMonthsAfterDueWithThreeReminders' ? k2.intervalReviewRationale : undefined,
    finallyLostDocumented: !isGoodwillWaiver,
    // FIX2-G: declared extension periods reach Core verbatim — Core stays the
    // eligibility decider; declaring a period never proves it by itself.
    extensionPeriods: k2.extensionPeriods
      .filter(p => p.kind && /^\d{4}-\d{2}-\d{2}$/.test(String(p.startOn || '')))
      .map(p => ({ kind: p.kind, startOn: p.startOn, endOn: p.endOn || undefined, reviewer: k2.reviewedBy })),
    // FIX-F (K2-F09): tri-state — undefined when not recorded.
    actuallyClaimedTax: k2.actuallyClaimedTax === 'claimed' ? true : k2.actuallyClaimedTax === 'notClaimed' ? false : undefined,
    claimedTaxYear: k2.actuallyClaimedTax === 'claimed' ? (Number(k2.claimedTaxYear) || undefined) : undefined,
    allowAccountingOnlyWhenVATIneligible: Boolean(k2.allowAccountingOnlyWhenVATIneligible || mvaLockedByRelatedCutoff),
    declaredBy: k2.declaredBy,
    reviewedBy: k2.reviewedBy,
    rationale: k2.rationale,
    evidencePaths: k2.useExistingEvidence ? existingPaths : [],
    files: k2.files,
    ...extra
  });

  const runK2Evaluate = async () => {
    setMessage('');
    if (!dateCheck.valid) { setMessage(dateCheck.reason); return; }
    if (!isDistinctReview(k2.declaredBy, k2.reviewedBy) || (!k2.files.length && !(k2.useExistingEvidence && existingPaths.length))) {
      setMessage(L.names);
      return;
    }
    setBusy(true);
    try {
      const payload = buildK2Payload();
      const res = onEvaluateBadDebt ? await onEvaluateBadDebt(payload) : await callNativeBridge('evaluateBadDebt', payload);
      setK2Evaluation(res);
      setMessage(T('Vilkårsvurdering fullført (ingen postering utført).', 'Assessment completed (no posting made).', 'Đã đánh giá điều kiện (chưa ghi bút toán).'));
    } catch (error) {
      setMessage(error?.message || String(error));
    } finally {
      setBusy(false);
    }
  };

  const runK2Preview = async () => {
    setMessage('');
    if (!dateCheck.valid) { setMessage(dateCheck.reason); return; }
    if (!isDistinctReview(k2.declaredBy, k2.reviewedBy) || (!k2.files.length && !(k2.useExistingEvidence && existingPaths.length))) {
      setMessage(L.names);
      return;
    }
    setBusy(true);
    const seq = ++previewSeq.current;
    try {
      const payload = buildK2Payload();
      const res = onPreviewBadDebtWriteOff ? await onPreviewBadDebtWriteOff(payload) : await callNativeBridge('previewBadDebtWriteOff', payload);
      if (seq !== previewSeq.current) return; // FIX2-B: a stale response never becomes the shown preview
      setK2Evaluation(res);
      setK2Preview(res);
      setMessage(T('Forhåndsvisning av føring beregnet (ingen postering utført).', 'Posting preview calculated (no posting made).', 'Đã tính xem trước bút toán (chưa ghi bút toán).'));
    } catch (error) {
      if (seq === previewSeq.current) setMessage(error?.message || String(error));
    } finally {
      if (seq === previewSeq.current) setBusy(false);
    }
  };

  const runK2Commit = async () => {
    setMessage('');
    if (!dateCheck.valid) { setMessage(dateCheck.reason); return; }
    if (isGoodwillWaiver) {
      setMessage(T('Forretningsmessig ettergivelse (kulanse) skal føres på konto 7835 uten MVA-korrigering i K1.', 'A commercial remission (goodwill) must be booked to account 7835 without VAT correction in K1.', 'Miễn giảm thương mại (thiện chí) phải ghi vào tài khoản 7835, không điều chỉnh MVA ở K1.'));
      return;
    }
    if (!isDistinctReview(k2.declaredBy, k2.reviewedBy) || (!k2.files.length && !(k2.useExistingEvidence && existingPaths.length))) {
      setMessage(L.names);
      return;
    }
    // FIX2-B: the commit requires the Core-issued receipt of a CURRENT
    // preview — a client-side token alone no longer unlocks booking.
    if (!k2Preview?.previewReceiptID) {
      setMessage(T('Forhåndsvis føringen på nytt og bekreft den før bokføring.', 'Preview the posting again and confirm it before booking.', 'Xem trước lại bút toán và xác nhận trước khi ghi sổ.'));
      return;
    }
    setBusy(true);
    try {
      const payload = buildK2Payload({
        idempotencyKey: k2.writeOffOpID,
        previewReceiptID: k2Preview.previewReceiptID,
        expectedRevision: k2Preview.stateRevision
      });
      const res = await (onCommitBadDebtWriteOff ? onCommitBadDebtWriteOff(payload) : callNativeBridge('commitBadDebtWriteOff', payload));
      setK2Preview(null);
      // FIX2-A: after a successful commit the intent is closed — a NEW intent
      // gets a NEW operation ID even with identical business fields.
      setK2(v => ({ ...v, writeOffOpID: randomOpID() }));
      setMessage(res?.replayed
        ? T('Denne tapsføringen var allerede bokført (samme operasjon sendt på nytt).', 'This write-off was already booked (same operation resubmitted).', 'Xóa nợ này đã được ghi trước đó (cùng thao tác gửi lại).')
        : T('Tapsføring er bokført.', 'The write-off has been booked.', 'Đã ghi nhận xóa nợ.'));
    } catch (error) {
      setMessage(error?.message || String(error));
    } finally {
      setBusy(false);
    }
  };

  const runCaseSubAction = async e => {
    e.preventDefault();
    setMessage('');
    if (!isDistinctReview(caseAction.declaredBy, caseAction.reviewedBy)) {
      setMessage(L.names);
      return;
    }
    setBusy(true);
    try {
      const common = {
        caseID: caseAction.caseID,
        companyOrganizationNumber: transaction.companyOrganizationNumber || '',
        date: caseAction.date,
        declaredBy: caseAction.declaredBy,
        reviewedBy: caseAction.reviewedBy,
        evidencePaths: existingPaths,
        files: caseAction.files
      };
      if (caseAction.mode === 'recovery') {
        // FIX2-A (K2-F14): the idempotency key is the random operation ID of
        // THIS recovery intent — minted when the form was opened, kept across
        // retries and webview reloads, cleared after a successful commit. Two
        // genuinely identical recoveries carry two different IDs and both book.
        const recoveryKey = caseAction.opID || pendingOpID(`k2-recovery-op-${caseAction.caseID}`);
        const payload = {
          ...common,
          amount: caseAction.amount,
          // FIX2-D: the stable bank identity; the legacy GL string is only sent
          // when no configured bank was selected.
          bankAccountID: caseAction.bankAccountID || undefined,
          paymentAccount: caseAction.bankAccountID ? undefined : caseAction.paymentAccount,
          idempotencyKey: recoveryKey,
          expectedRevision: transaction.ledgerRevision
        };
        const res = await (onRecordBadDebtRecovery ? onRecordBadDebtRecovery(payload) : callNativeBridge('recordBadDebtRecovery', payload));
        clearPendingOpID(`k2-recovery-op-${caseAction.caseID}`);
        setMessage(res?.replayed
          ? T('Denne innbetalingen var allerede bokført (samme operasjon sendt på nytt).', 'This recovery was already booked (same operation resubmitted).', 'Khoản thu này đã được ghi trước đó (cùng thao tác gửi lại).')
          : T('Inngang på tapsført krav er bokført.', 'The recovery on the written-off claim has been booked.', 'Đã ghi khoản thu hồi trên khoản nợ đã xóa.'));
      } else if (caseAction.mode === 'reverseRecovery') {
        // FIX2-K: reverse ONE recorded recovery through the dedicated path,
        // with an operation ID + revision guard like every K2 commit.
        const payload = {
          ...common,
          recoveryJournalID: caseAction.recoveryJournalID,
          reason: caseAction.reason,
          idempotencyKey: caseAction.opID || randomOpID(),
          expectedRevision: transaction.ledgerRevision
        };
        await callNativeBridge('reverseBadDebtRecovery', payload);
        setMessage(T('Innbetalingen er reversert; saken står som før innbetalingen ble bokført.', 'The recovery has been reversed; the case is back to its state before the recovery was booked.', 'Đã đảo ngược khoản thu hồi; hồ sơ trở về trạng thái trước khi ghi thu.'));
      } else if (caseAction.mode === 'reverse') {
        const payload = { ...common, reason: caseAction.reason };
        await (onReverseBadDebtWriteOff ? onReverseBadDebtWriteOff(payload) : callNativeBridge('reverseBadDebtWriteOff', payload));
        setMessage(T('Tapsføringen er reversert med bevart tapPåKrav-spesifikasjon.', 'The write-off has been reversed with the tapPåKrav specification preserved.', 'Đã đảo ngược xóa nợ, giữ nguyên đặc tả tapPåKrav.'));
      }
      setCaseAction(v => ({ ...v, caseID: '', mode: '', reason: '', recoveryJournalID: '', opID: '', files: [] }));
    } catch (error) {
      setMessage(error?.message || String(error));
    } finally {
      setBusy(false);
    }
  };

  const evalAcc = k2Evaluation?.accounting?.decision || (paid ? 'ineligible' : 'pending');
  const evalTax = k2Evaluation?.incomeTax?.decision || (isGoodwillWaiver ? 'ineligible' : 'pending');
  const evalVat = k2Evaluation?.vat?.decision || (isGoodwillWaiver || mvaLockedByRelatedCutoff ? 'ineligible' : 'pending');

  return <section className={`${cardClass} p-5 sm:p-6 ${panelOpen ? 'space-y-4' : 'space-y-2'}`}>
    <button type="button" aria-expanded={panelOpen} onClick={() => setPanelOpen(open => !open)} className={`flex w-full items-start justify-between gap-3 text-left ${focusClass}`}>
      <span>
        <span className="block text-[15px] font-semibold text-slate-900">{L.title}</span>
        <span className="mt-0.5 block text-[13px] text-slate-500">{L.count}: <span className="font-semibold tabular-nums text-slate-700">{reminderCount}</span>{latestEvent ? <> · {L[latestEvent.kind] || latestEvent.kind || L.more} <span className="tabular-nums">{latestEvent.occurredOn || latestEvent.effectiveOn || ''}</span></> : null}</span>
      </span>
      {panelOpen ? <ChevronDown size={17} className="mt-0.5 shrink-0 text-slate-500" /> : <ChevronRight size={17} className="mt-0.5 shrink-0 text-slate-500" />}
    </button>
    {disputed && <p role="status" className="text-sm text-amber-700">{L.current}</p>}
    {message && <p role="status" className="text-sm text-slate-600">{message}</p>}
    {panelOpen && <div className="space-y-4">
    <p className="text-sm text-slate-500">{L.intro}</p>
    <p className="text-xs leading-5 text-slate-500">{L.caution}</p>
    {transaction.vatOrigin && <p className="text-sm text-slate-600">{transaction.vatOrigin.provenance === 'derivedFromJournalDate' ? T('Ikke bekreftet – kun forslag fra bilagsdato','Unverified – suggestion from journal date only','Chưa xác minh – chỉ là gợi ý theo ngày chứng từ') : L.originCurrent}: <span className="font-medium tabular-nums">{transaction.vatOrigin.year} / {transaction.vatOrigin.term}</span></p>}
    {sorted.length ? <ol className="divide-y divide-slate-100">{sorted.map((item,i)=><li key={item.id || i} className="flex flex-wrap justify-between gap-2 py-2 text-sm text-slate-700"><span>{L[item.kind] || item.kind || L.more}</span><span className="text-slate-500 tabular-nums">{item.occurredOn || item.effectiveOn || ''}</span></li>)}</ol> : <p className="text-sm text-slate-500">{L.empty}</p>}
    {paid && <p className="text-sm text-slate-500">{L.paid}</p>}
    {!eventOpen && <button type="button" disabled={recordLocked} className={`${secondaryButtonClass} ${focusClass} disabled:opacity-50`} onClick={()=>{setMessage('');setEventOpen(true);}}>{L.add}</button>}
    {eventOpen && <form className="space-y-3 border-t border-slate-100 pt-4" onSubmit={async e=>{e.preventDefault();setMessage('');if(!isDistinctReview(event.declaredBy,event.reviewedBy)||!event.files.length){setMessage(L.names);return;}if(warnings){setMessage(L.disputed);return;}if(event.kind==='inkassoNotice'&&!collectionNoticeHasValidDates(event.occurredOn,event.deadline,transaction.dueDate)){setMessage(L.dateError);return;}setBusy(true);try{if (securityKind) { if (!onRecordSecurity) throw new Error(T('Sikkerhetshendelser er ikke tilgjengelige.','Security events are unavailable.','Chưa hỗ trợ ghi nhận bảo đảm.')); await onRecordSecurity({invoiceID,kind:event.kind,effectiveOn:event.occurredOn,recordedOn:event.recordedOn,recoverableAmount:event.recoverableAmount,securityType:event.securityType,reviewer:event.reviewedBy,reviewerRole:event.reviewerRole,attestationStatement:event.rationale,note:`${event.declaredBy}: ${event.rationale}`,priorEventID:security.at(-1)?.id || '',files:event.files}); } else await onRecordEvent({...event,invoiceID});setEventOpen(false);setEvent(v=>({...v,rationale:'',files:[]}));setMessage(L.saved);}catch(error){setMessage(error?.message || String(error));}finally{setBusy(false);}}}>
      <label className={label}>{L.type}<select className={input} value={event.kind} onChange={e=>setE({kind:e.target.value})}>{['reminder','inkassoNotice','collectionCase','dispute','disputeResolved',...(onRecordSecurity ? ['established','released','revalued','realised'] : [])].map(k=><option key={k} value={k}>{L[k]}</option>)}</select></label>
      <div className="grid gap-3"><label className={label}>{L.date}<WorkspaceInput language={language} type="date" required className={input} value={event.occurredOn} onChange={e=>setE({occurredOn:e.target.value})}/></label><label className={label}>{L.recorded}<WorkspaceInput language={language} type="date" required className={input} value={event.recordedOn} onChange={e=>setE({recordedOn:e.target.value})}/></label></div>
      {securityKind ? <><label className={label}>{T("Sikkerhetstype","Security type","Loại bảo đảm")}<input required className={input} value={event.securityType} onChange={e=>setE({securityType:e.target.value})}/></label><label className={label}>{T("Forventet dekningsverdi (kr)","Recoverable value (kr)","Giá trị có thể thu hồi (kr)")}<input required type="number" min="0" step="0.01" className={input} value={event.recoverableAmount} onChange={e=>setE({recoverableAmount:e.target.value})}/></label><label className={label}>{T("Kontrollørens rolle","Reviewer role","Vai trò người kiểm tra")}<input required className={input} value={event.reviewerRole} onChange={e=>setE({reviewerRole:e.target.value})}/></label></> : <label className={label}>{L.channel}<select className={input} value={event.channel} onChange={e=>setE({channel:e.target.value})}><option value="email">{L.email}</option><option value="letter">{L.letter}</option><option value="other">{L.other}</option></select></label>}
      {event.kind==='inkassoNotice' && <label className={label}>{L.deadline}<WorkspaceInput language={language} type="date" required className={input} value={event.deadline} onChange={e=>setE({deadline:e.target.value})}/></label>}
      <div className="grid gap-3"><label className={label}>{L.declarer}<input required className={input} value={event.declaredBy} onChange={e=>setE({declaredBy:e.target.value})}/></label><label className={label}>{L.reviewer}<input required className={input} value={event.reviewedBy} onChange={e=>setE({reviewedBy:e.target.value})}/></label></div>
      <label className={label}>{L.rationale}<textarea required rows={2} className={input} value={event.rationale} onChange={e=>setE({rationale:e.target.value})}/></label>
      <label className={label}>{L.files}<span className="mt-1 flex flex-wrap items-center gap-2"><span className={secondaryButtonClass + " cursor-pointer"}>{L.choose}</span><span>{event.files.map(f=>f.name).join(", ")}</span></span><input type="file" required multiple accept="application/pdf,image/*" className="sr-only" onChange={e=>setE({files:fileEntries(e)})}/></label><p className="text-xs leading-5 text-slate-500">{L.evidenceNotice}</p>
      {warnings && <p role="alert" className="text-sm text-amber-700">{L.disputed}</p>}
      <div className="flex flex-wrap gap-2"><button type="button" disabled={busy} className={secondaryButtonClass} onClick={()=>setEventOpen(false)}>{L.cancel}</button><button type="submit" disabled={busy||warnings} className={primaryButtonClass}>{L.save}</button></div>
    </form>}
    {onVerifyOrigin && transaction.canVerifyLegacyVATOrigin && <details className="border-t border-slate-100 pt-4" open={originOpen} onToggle={e=>setOriginOpen(e.currentTarget.open)}><summary className="cursor-pointer text-sm font-medium text-blue-600">{L.origin}</summary><p className="mt-2 text-xs leading-5 text-slate-500">{L.originHelp}</p>
      <form className="mt-3 space-y-3" onSubmit={async e=>{e.preventDefault();setMessage('');if(!isDistinctReview(origin.declaredBy,origin.reviewedBy)||!origin.files.length){setMessage(L.names);return;}setBusy(true);try{await onVerifyOrigin({...origin,year:Number(origin.year),term:Number(origin.term),invoiceID,journalID});setOriginOpen(false);setMessage(L.saved);}catch(error){setMessage(error?.message || String(error));}finally{setBusy(false);}}}>
        <div className="grid gap-3"><label className={label}>{L.year}<input type="number" min="1900" max="9999" required className={input} value={origin.year} onChange={e=>setO({year:e.target.value})}/></label><label className={label}>{L.term}<select required className={input} value={origin.term} onChange={e=>setO({term:e.target.value})}><option value="">—</option><option value="0">{L.annual}</option>{[1,2,3,4,5,6].map(n=><option key={n} value={String(n)}>{n}</option>)}</select></label></div>
        <div className="grid gap-3"><label className={label}>{L.declarer}<input required className={input} value={origin.declaredBy} onChange={e=>setO({declaredBy:e.target.value})}/></label><label className={label}>{L.reviewer}<input required className={input} value={origin.reviewedBy} onChange={e=>setO({reviewedBy:e.target.value})}/></label></div>
        <label className={label}>{L.recorded}<WorkspaceInput language={language} type="date" required className={input} value={origin.reviewedOn} onChange={e=>setO({reviewedOn:e.target.value})}/></label>
        {transaction.vatOrigin?.verificationID && <label className={label}>{L.prior}<select className={input} value={origin.priorEventID} onChange={e=>setO({priorEventID:e.target.value})}><option value="">—</option><option value={transaction.vatOrigin.verificationID}>{transaction.vatOrigin.verificationID}</option></select></label>}
        <label className={label}>{L.rationale}<textarea required rows={2} className={input} value={origin.rationale} onChange={e=>setO({rationale:e.target.value})}/></label><label className={label}>{L.files}<span className="mt-1 flex flex-wrap items-center gap-2"><span className={secondaryButtonClass + " cursor-pointer"}>{L.choose}</span><span>{origin.files.map(f=>f.name).join(", ")}</span></span><input type="file" required multiple accept="application/pdf,image/*" className="sr-only" onChange={e=>setO({files:fileEntries(e)})}/></label><p className="text-xs leading-5 text-slate-500">{L.evidenceNotice}</p>
        <button type="submit" disabled={busy} className={primaryButtonClass}>{L.verify}</button>
      </form>
    </details>}

    <details className="border-t border-slate-100 pt-4" open={k2Open} onToggle={e => setK2Open(e.currentTarget.open)}>
      <summary className="cursor-pointer text-sm font-semibold text-slate-800">
        {T('Konklusjon og tapsføring av krav (FMVA § 4-7-1)', 'Bad-debt conclusion and write-off (FMVA § 4-7-1)', 'Kết luận và xóa nợ khó đòi (FMVA § 4-7-1)')}
      </summary>
      <div className="mt-3 space-y-4">
        <div className="grid gap-2 sm:grid-cols-3">
          <div className="rounded-lg border border-slate-200 bg-slate-50/70 p-3">
            <span className="block text-xs font-semibold text-slate-700">{T('Regnskap (7830/1580)', 'Accounting (7830/1580)', 'Kế toán (7830/1580)')}</span>
            <span className="mt-1 block text-xs text-slate-600">{evalAcc === 'eligible' ? T('Vilkår oppfylt', 'Requirements met', 'Đủ điều kiện') : evalAcc === 'ineligible' ? T('Ikke oppfylt', 'Not met', 'Không đủ điều kiện') : T('Avventer vurdering', 'Awaiting assessment', 'Chờ đánh giá')}</span>
            {k2Evaluation?.accounting?.note && <span className="mt-1 block text-[11px] text-slate-500">{k2Evaluation.accounting.note}</span>}
          </div>
          <div className="rounded-lg border border-slate-200 bg-slate-50/70 p-3">
            <span className="block text-xs font-semibold text-slate-700">{T('Skatt (sktl. § 6-2)', 'Tax (IT Act § 6-2)', 'Thuế (Luật thuế § 6-2)')}</span>
            <span className="mt-1 block text-xs text-slate-600">{evalTax === 'eligible' ? T('Fradragsberettiget', 'Deductible', 'Được khấu trừ') : evalTax === 'ineligible' ? T('Ikke fradragsberettiget', 'Not deductible', 'Không được khấu trừ') : T('Avventer vurdering', 'Awaiting assessment', 'Chờ đánh giá')}</span>
            {k2Evaluation?.incomeTax?.note && <span className="mt-1 block text-[11px] text-slate-500">{k2Evaluation.incomeTax.note}</span>}
          </div>
          <div className="rounded-lg border border-slate-200 bg-slate-50/70 p-3">
            <span className="block text-xs font-semibold text-slate-700">{T('MVA (MVAL § 4-7)', 'VAT (VAT Act § 4-7)', 'MVA (Luật MVA § 4-7)')}</span>
            <span className="mt-1 block text-xs text-slate-600">{evalVat === 'eligible' ? T('Kan korrigeres (tapPåKrav)', 'Can be corrected (tapPåKrav)', 'Được điều chỉnh (tapPåKrav)') : evalVat === 'ineligible' ? T('Sperret / ikke berettiget', 'Blocked / not eligible', 'Bị chặn / không đủ điều kiện') : T('Avventer vurdering', 'Awaiting assessment', 'Chờ đánh giá')}</span>
            {k2Evaluation?.vat?.note && <span className="mt-1 block text-[11px] text-slate-500">{k2Evaluation.vat.note}</span>}
          </div>
        </div>

        <fieldset className="space-y-2">
          <legend className="text-[13px] font-medium text-slate-700">
            {T('Velg ett rettslig grunnlag etter FMVA § 4-7-1 a–d', 'Choose one legal ground under FMVA § 4-7-1 a–d', 'Chọn một căn cứ pháp lý theo FMVA § 4-7-1 a–d')}
          </legend>
          {k2GroundOptions.map(opt => (
            <label key={opt.value} className="flex items-start gap-2.5 text-sm text-slate-700">
              <input
                type="radio"
                name={`k2-ground-${invoiceID || 'inv'}`}
                value={opt.value}
                checked={k2.ground === opt.value}
                onChange={e => setK({ ground: e.target.value })}
                className="mt-1"
              />
              <span>
                <span className="block">{opt.label[language] || opt.label.no}</span>
                {/* FIX-G (K2-F10): the legal label is separated from the conditions. */}
                <span className="mt-0.5 block text-[11.5px] leading-snug text-slate-500">{opt.conditions[language] || opt.conditions.no}</span>
              </span>
            </label>
          ))}
        </fieldset>

        {k2.ground === 'sixMonthsAfterDueWithThreeReminders' && (
          <div className="rounded-lg border border-amber-200 bg-amber-50/70 p-3 space-y-2">
            <span className="block text-xs font-semibold text-amber-900">
              {T('Attestasjon av purringintervaller og innkrevingsaktivitet (FMVA § 4-7-1 b)', 'Attestation of reminder intervals and collection activity (FMVA § 4-7-1 b)', 'Xác nhận khoảng cách nhắc nợ và hoạt động thu hồi (FMVA § 4-7-1 b)')}
            </span>
            {/* FIX-D (K2-F04): separately attested interval review — the reminder
                count never implies it. */}
            <label className="flex items-start gap-2 text-xs text-amber-900">
              <input type="checkbox" checked={k2.collectionActivityAttested} onChange={e => setK({ collectionActivityAttested: e.target.checked })} />
              <span>{T('Innkrevingsaktivitet passende for omstendighetene er dokumentert', 'Collection activity appropriate to the circumstances is documented', 'Hoạt động thu hồi phù hợp hoàn cảnh đã có chứng từ')}</span>
            </label>
            <div className="grid gap-2 sm:grid-cols-2">
              <label className={label}>{T('Kontrollør (intervallvurdering)', 'Reviewer (interval assessment)', 'Người kiểm tra (khoảng cách nhắc)')}<input className={input} value={k2.intervalReviewReviewer} onChange={e => setK({ intervalReviewReviewer: e.target.value })} /></label>
              <label className={label}>{T('Dato for vurderingen', 'Assessment date', 'Ngày đánh giá')}<WorkspaceInput language={language} type="date" className={input} value={k2.intervalReviewReviewedOn} onChange={e => setK({ intervalReviewReviewedOn: e.target.value })} /></label>
            </div>
            <label className={label}>{T('Begrunnelse (normale mellomrom, passende aktivitet)', 'Rationale (normal intervals, appropriate activity)', 'Căn cứ (khoảng cách bình thường, hoạt động phù hợp)')}<textarea rows={2} className={input} value={k2.intervalReviewRationale} onChange={e => setK({ intervalReviewRationale: e.target.value })} /></label>
          </div>
        )}

        {k2.ground === 'debtRemissionOrComposition' && (
          <div className="rounded-lg border border-slate-200 bg-slate-50 p-3 space-y-2">
            <span className="block text-xs font-semibold text-slate-700">{T('Klassifisering av ettergivelse / akkord', 'Classification of remission / composition', 'Phân loại miễn giảm / hòa giải')}</span>
            <label className="flex items-start gap-2 text-xs text-slate-700">
              <input
                type="radio"
                name={`k2-waiver-${invoiceID || 'inv'}`}
                value="inability"
                checked={k2.waiverClassification === 'inability'}
                onChange={() => setK({ waiverClassification: 'inability' })}
              />
              <span>{T('Ettergivelse / offentlig akkord grunnet skyldners manglende betalingsevne (behandles som tap i K2)', "Remission / public composition due to the debtor's inability to pay (treated as a loss in K2)", 'Miễn giảm / hòa giải công do con nợ không có khả năng thanh toán (xử lý như tổn thất ở K2)')}</span>
            </label>
            <label className="flex items-start gap-2 text-xs text-slate-700">
              <input
                type="radio"
                name={`k2-waiver-${invoiceID || 'inv'}`}
                value="goodwill"
                checked={k2.waiverClassification === 'goodwill'}
                onChange={() => setK({ waiverClassification: 'goodwill' })}
              />
              <span>{T('Forretningsmessig ettergivelse / kulanse (henvises til konto 7835 uten MVA-korrigering i K1)', 'Commercial remission / goodwill (referred to account 7835 without VAT correction in K1)', 'Miễn giảm thương mại / thiện chí (chuyển tài khoản 7835, không điều chỉnh MVA ở K1)')}</span>
            </label>
            {isGoodwillWaiver && (
              <p role="alert" className="text-xs font-medium text-amber-800">
                {T('Forretningsmessig gjeldsettergivelse / kulanse gir ikke rett til MVA-korrigering etter MVAL § 4-7. Bruk arbeidsløpet for gjeldsnedsettelse uten MVA (konto 7835 i K1).', 'A commercial remission / goodwill waiver does not entitle VAT correction under the VAT Act § 4-7. Use the debt-reduction workflow without VAT (account 7835 in K1).', 'Miễn giảm thương mại / thiện chí không cho quyền điều chỉnh MVA theo Luật MVA § 4-7. Dùng luồng giảm nợ không MVA (tài khoản 7835 ở K1).')}
              </p>
            )}
          </div>
        )}

        <div className="rounded-lg border border-slate-200 bg-slate-50/70 p-3 space-y-2">
          <span className="block text-xs font-semibold text-slate-700">
            {T('Er partene nærstående? (FMVA § 4-7-2)', 'Are the parties related? (FMVA § 4-7-2)', 'Các bên có liên quan không? (FMVA § 4-7-2)')}
          </span>
          {/* FIX-A (K2-F01): explicit tri-state; the default is "not clarified" and
              the VAT branch stays closed until the relationship is attested. */}
          <div className="grid gap-1.5">
            <label className="flex items-center gap-2 text-xs text-slate-700">
              <input type="radio" name={`k2-rel-${invoiceID || 'inv'}`} value="unknown" checked={k2.relationshipStatus === 'unknown'} onChange={() => setK({ relationshipStatus: 'unknown' })} />
              <span>{T('Uavklart (MVA-grenen forblir stengt inntil forholdet er attestert)', 'Not clarified (the VAT branch stays closed until attested)', 'Chưa rõ (nhánh MVA đóng cho đến khi được xác nhận)')}</span>
            </label>
            <label className="flex items-center gap-2 text-xs text-slate-700">
              <input type="radio" name={`k2-rel-${invoiceID || 'inv'}`} value="related" checked={k2.relationshipStatus === 'related'} onChange={() => setK({ relationshipStatus: 'related' })} />
              <span>{T('Nærstående (≥ 90 % eierandel – 24-måneders avskjæringsfrist)', 'Related (≥ 90 % ownership – 24-month cut-off)', 'Liên quan (sở hữu ≥ 90 % – hạn chót 24 tháng)')}</span>
            </label>
            <label className="flex items-center gap-2 text-xs text-slate-700">
              <input type="radio" name={`k2-rel-${invoiceID || 'inv'}`} value="confirmedUnrelated" checked={k2.relationshipStatus === 'confirmedUnrelated'} onChange={() => setK({ relationshipStatus: 'confirmedUnrelated' })} />
              <span>{T('Bekreftet ikke-nærstående (krever egen attestasjon av eierforholdet)', 'Confirmed not related (requires its own ownership attestation)', 'Xác nhận không liên quan (cần xác nhận riêng về quan hệ sở hữu)')}</span>
            </label>
          </div>
          {k2.relationshipStatus === 'confirmedUnrelated' && (
            <label className={label}>
              {T('Begrunnelse for eierforholdet (egen attestasjon)', 'Ownership rationale (its own attestation)', 'Căn cứ quan hệ sở hữu (xác nhận riêng)')}
              <input className={input} value={k2.relatedPartyBasisText} onChange={e => setK({ relatedPartyBasisText: e.target.value })} />
            </label>
          )}
          {/* FIX2-F (K2-F23): the unclarified relationship gates the VAT branch
              ONLY — a pure accounting write-down (no VAT correction) can be
              booked, and the user must say so explicitly. */}
          {k2.relationshipStatus === 'unknown' && (
            <label className="flex items-start gap-2 text-xs text-slate-700">
              <input
                type="checkbox"
                checked={Boolean(k2.allowAccountingOnlyWhenVATIneligible)}
                onChange={e => setK({ allowAccountingOnlyWhenVATIneligible: e.target.checked })}
              />
              <span>{T('Bokfør kun regnskapsmessig tapsføring uten MVA-korrigering (forholdet kan avklares senere)', 'Book an accounting-only write-down without VAT correction (the relationship can be clarified later)', 'Chỉ ghi xóa nợ kế toán, không điều chỉnh MVA (quan hệ có thể xác minh sau)')}</span>
            </label>
          )}
          {isRelatedSelected && (
            <div className="space-y-2">
              {/* FIX-C (K2-F03): the clock basis is asked explicitly. */}
              <div className="grid gap-2 sm:grid-cols-2">
                <label className={label}>
                  {T('Faktureringsgrunnlag for 24-månedersfristen', 'Invoicing basis for the 24-month deadline', 'Căn cứ phát hành cho hạn 24 tháng')}
                  <select className={input} value={k2.invoicingBasis} onChange={e => setK({ invoicingBasis: e.target.value, invoicedOnAttested: e.target.value === 'shouldHaveBeen' ? k2.invoicedOnAttested : '' })}>
                    <option value="">{T('Velg …', 'Choose …', 'Chọn …')}</option>
                    <option value="issued">{T('Faktisk fakturadato', 'Actual invoice date', 'Ngày phát hành thật')}</option>
                    <option value="shouldHaveBeen">{T('Dato MVA skulle vært fakturert (attestert)', 'Date VAT should have been invoiced (attested)', 'Ngày lẽ ra phải phát hành MVA (đã xác nhận)')}</option>
                  </select>
                </label>
                {k2.invoicingBasis === 'shouldHaveBeen' && (
                  <label className={label}>
                    {T('Datoen fakturaen ble eller skulle vært utstedt (attestert)', 'The date the invoice was or should have been issued (attested)', 'Ngày hóa đơn đã được hoặc lẽ ra phải được lập (đã xác nhận)')}
                    <WorkspaceInput language={language} type="date" className={`${input} min-w-44`} value={k2.invoicedOnAttested} onChange={e => setK({ invoicedOnAttested: e.target.value })} />
                    <span className="mt-1 block text-[11px] leading-snug font-normal text-slate-500">
                      {T('Datoen fakturaen skulle vært utstedt kan ligge FØR den faktiske utstedelsesdatoen.', 'The date the invoice should have been issued may be EARLIER than the actual issue date.', 'Ngày lẽ ra phải lập hóa đơn có thể TRƯỚC ngày phát hành thực tế.')}
                    </span>
                  </label>
                )}
              </div>
              {/* FIX2-G (K2-F21): declared extension periods (FMVA § 4-7-2). */}
              <div className="space-y-2">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="text-xs font-semibold text-slate-700">
                    {T('Deklarerte stoppperioder (gjeldsforhandling / bobehandling / rekonstruksjon)', 'Declared suspension periods (debt negotiation / estate administration / reconstruction)', 'Các khoảng dừng đã khai (thương lượng nợ / xử lý tài sản / tái cấu trúc)')}
                  </span>
                  <button type="button" className={secondaryButtonClass} onClick={() => setK({ extensionPeriods: [...k2.extensionPeriods, { kind: 'gjeldsforhandling', startOn: todayLocal(), endOn: '', ongoing: false }] })}>
                    {T('Legg til periode', 'Add period', 'Thêm khoảng')}
                  </button>
                </div>
                {k2.extensionPeriods.length === 0 && (
                  <p className="text-[11px] leading-snug text-slate-500">
                    {T('Ingen stoppperioder er deklarert. Fristen beregnes uten forlengelse.', 'No suspension periods declared. The deadline is computed without extension.', 'Chưa khai khoảng dừng nào. Hạn được tính không kéo dài.')}
                  </p>
                )}
                {k2.extensionPeriods.map((p, idx) => (
                  <div key={idx} className="grid gap-2 rounded-lg border border-slate-200 bg-slate-50/70 p-2 sm:grid-cols-4">
                    <label className={label}>{T('Hjemmel', 'Legal basis', 'Căn cứ pháp lý')}
                      <select className={input} value={p.kind} onChange={e => setK({ extensionPeriods: k2.extensionPeriods.map((q, i) => i === idx ? { ...q, kind: e.target.value } : q) })}>
                        <option value="gjeldsforhandling">{T('Offentlig gjeldsforhandling', 'Public debt negotiation', 'Thương lượng nợ công')}</option>
                        <option value="bobehandling">{T('Bobehandling', 'Estate administration', 'Xử lý tài sản phá sản')}</option>
                        <option value="rekonstruksjon">{T('Rekonstruksjonsforhandling', 'Reconstruction negotiation', 'Thương lượng tái cấu trúc')}</option>
                      </select>
                    </label>
                    <label className={label}>{T('Fra', 'From', 'Từ')}
                      <WorkspaceInput language={language} type="date" className={input} value={p.startOn} onChange={e => setK({ extensionPeriods: k2.extensionPeriods.map((q, i) => i === idx ? { ...q, startOn: e.target.value } : q) })} />
                    </label>
                    <label className={label}>{p.ongoing ? T('Pågående', 'Ongoing', 'Đang tiếp diễn') : T('Til', 'To', 'Đến')}
                      {p.ongoing
                        ? <span className="block rounded-lg border border-amber-200 bg-amber-50/70 px-3 py-2.5 text-sm text-amber-800">{T('Pågående — krever manuell vurdering', 'Ongoing — requires manual assessment', 'Đang tiếp diễn — cần đánh giá thủ công')}</span>
                        : <WorkspaceInput language={language} type="date" className={input} value={p.endOn} onChange={e => setK({ extensionPeriods: k2.extensionPeriods.map((q, i) => i === idx ? { ...q, endOn: e.target.value } : q) })} />}
                    </label>
                    <div className="flex flex-col justify-end gap-1">
                      <label className="flex items-center gap-2 text-xs text-slate-700">
                        <input type="checkbox" checked={Boolean(p.ongoing)} onChange={e => setK({ extensionPeriods: k2.extensionPeriods.map((q, i) => i === idx ? { ...q, ongoing: e.target.checked, endOn: e.target.checked ? '' : q.endOn } : q) })} />
                        <span>{T('Perioden pågår fortsatt', 'The period is still ongoing', 'Khoảng vẫn đang tiếp diễn')}</span>
                      </label>
                      <button type="button" className={secondaryButtonClass} onClick={() => setK({ extensionPeriods: k2.extensionPeriods.filter((_, i) => i !== idx) })}>
                        {T('Fjern periode', 'Remove period', 'Xóa khoảng')}
                      </button>
                    </div>
                  </div>
                ))}
                <p className="text-[11px] leading-snug text-slate-500">
                  {T('Deklarasjonen forlenger ikke fristen av seg selv — Core vurderer grunnlaget, og pågående perioder krever manuell vurdering.', 'Declaring a period does not extend the deadline by itself — Core assesses the basis, and ongoing periods require manual assessment.', 'Khai báo không tự kéo dài hạn — Core đánh giá căn cứ, khoảng đang mở cần đánh giá thủ công.')}
                </p>
              </div>
              <div className="text-xs text-slate-600 space-y-1">
                <p>{cutoffStatus.explanation}</p>
                {/* FIX2-G: an open-ended declared period never lets the UI
                    conclude the deadline on its own. */}
                {extensionPeriodOpen && (
                  <p role="alert" className="font-medium text-amber-700">
                    {T('En deklarert periode er fortsatt pågående (uten sluttdato) — fristen krever manuell vurdering og kan ikke avsluttes automatisk.', 'A declared period is still ongoing (no end date) — the deadline requires manual assessment and cannot be concluded automatically.', 'Một khoảng đã khai vẫn đang tiếp diễn (chưa có ngày kết thúc) — hạn cần đánh giá thủ công, không thể tự kết luận.')}
                  </p>
                )}
                {cutoffStatus.baseCutoffDate && !cutoffStatus.transitionExemptPre2026 && (
                  <p className="tabular-nums text-[11px] text-slate-500">
                    {T(`Avskjæringsfrist (24 mnd fra fakturering ${cutoffStatus.invoicedOn})`, `Cut-off (24 months from invoicing ${cutoffStatus.invoicedOn})`, `Hạn chót (24 tháng kể từ ngày phát hành ${cutoffStatus.invoicedOn})`)}: <span className="font-semibold">{cutoffStatus.effectiveCutoffDate || cutoffStatus.baseCutoffDate}</span>
                  </p>
                )}
                {cutoffStatus.approachingExpiry && (
                  <p role="alert" className="font-medium text-amber-700">
                    {T(`Fristen nærmer seg utløp (${cutoffStatus.daysRemaining} dager gjenstår).`, `The deadline is approaching (${cutoffStatus.daysRemaining} days remaining).`, `Hạn sắp đến (${cutoffStatus.daysRemaining} ngày còn lại).`)}
                  </p>
                )}
                {cutoffStatus.mvaBranchPermanentlyLocked && (
                  <div className="space-y-1">
                    <p role="alert" className="font-medium text-rose-700">
                      {T('Avskjæringsfristen er passert på grunnlag av de oppgitte opplysningene (regnskapsmessig tapsføring uten MVA er fortsatt åpen). Har det vært gjeldsforhandling, bobehandling eller rekonstruksjon, deklareres periodene ovenfor — de kan forlenge fristen.', 'The cut-off has passed on the basis of the declared facts (accounting-only write-down without VAT remains open). If there has been debt negotiation, estate administration or reconstruction, declare the periods above — they can extend the deadline.', 'Hạn chót đã qua dựa trên thông tin đã khai (ghi giảm kế toán không MVA vẫn mở). Nếu từng có thương lượng nợ, xử lý tài sản hoặc tái cấu trúc, hãy khai các khoảng phía trên — chúng có thể kéo dài hạn.')}
                    </p>
                    <label className="flex items-center gap-2 text-xs text-slate-700">
                      <input
                        type="checkbox"
                        checked={Boolean(k2.allowAccountingOnlyWhenVATIneligible || mvaLockedByRelatedCutoff)}
                        onChange={e => setK({ allowAccountingOnlyWhenVATIneligible: e.target.checked })}
                      />
                      <span>{T('Bokfør kun regnskapsmessig nedskriving uten MVA-korrigering', 'Book accounting-only write-down without VAT correction', 'Chỉ ghi giảm kế toán, không điều chỉnh MVA')}</span>
                    </label>
                  </div>
                )}
              </div>
            </div>
          )}
        </div>

        <div className="grid gap-3 sm:grid-cols-3">
          <label className={label}>
            {T('Beløp (kr)', 'Amount (kr)', 'Số tiền (kr)')}
            <input type="number" min="0" step="0.01" className={input} value={k2.amount} onChange={e => setK({ amount: e.target.value })} />
          </label>
          <label className={label}>
            {T('Dato konstatert', 'Date established', 'Ngày xác định tổn thất')}
            <WorkspaceInput language={language} type="date" required className={input} value={k2.factsEstablishedOn} onChange={e => setK({ factsEstablishedOn: e.target.value })} />
          </label>
          <label className={label}>
            {T('Bokføringsdato', 'Booking date', 'Ngày ghi sổ')}
            <WorkspaceInput language={language} type="date" required className={input} value={k2.date} onChange={e => setK({ date: e.target.value })} />
          </label>
        </div>
        {!dateCheck.valid && <p role="alert" className="text-xs text-rose-700">{dateCheck.reason}</p>}

        <div className="rounded-lg border border-slate-200 bg-slate-50/70 p-3 space-y-2">
          <span className="block text-xs font-semibold text-slate-700">
            {T('Ble tapsfradraget faktisk krevd i skattemeldingen?', 'Was the loss deduction actually claimed in the tax return?', 'Khoản khấu trừ tổn thất có thực sự được khai trong tờ khai thuế không?')}
          </span>
          {/* FIX-F (K2-F09): tri-state tax fact — no default; the year is only
              asked when the deduction was actually claimed. */}
          <div className="grid gap-1.5 sm:grid-cols-3">
            <label className="flex items-center gap-2 text-xs text-slate-700">
              <input type="radio" name={`k2-tax-${invoiceID || 'inv'}`} value="" checked={k2.actuallyClaimedTax === ''} onChange={() => setK({ actuallyClaimedTax: '', claimedTaxYear: '' })} />
              <span>{T('Ikke avklart', 'Not clarified', 'Chưa rõ')}</span>
            </label>
            <label className="flex items-center gap-2 text-xs text-slate-700">
              <input type="radio" name={`k2-tax-${invoiceID || 'inv'}`} value="claimed" checked={k2.actuallyClaimedTax === 'claimed'} onChange={() => setK({ actuallyClaimedTax: 'claimed' })} />
              <span>{T('Ja, krevd', 'Yes, claimed', 'Có, đã khai')}</span>
            </label>
            <label className="flex items-center gap-2 text-xs text-slate-700">
              <input type="radio" name={`k2-tax-${invoiceID || 'inv'}`} value="notClaimed" checked={k2.actuallyClaimedTax === 'notClaimed'} onChange={() => setK({ actuallyClaimedTax: 'notClaimed', claimedTaxYear: '' })} />
              <span>{T('Nei, ikke krevd', 'No, not claimed', 'Không, chưa khai')}</span>
            </label>
          </div>
          {k2.actuallyClaimedTax === 'claimed' && (
            <label className={label}>
              {T('År for skattemeldingen', 'Tax return year', 'Năm tờ khai thuế')}
              <input type="number" min="2000" max="2100" className={input} value={k2.claimedTaxYear} onChange={e => setK({ claimedTaxYear: e.target.value })} />
            </label>
          )}
          <p className="text-[11px] text-slate-500">
            {T('Senere inngang klassifiseres etter dette faktum (7821 skattepliktig / 7825 ikke skattepliktig); uavklart blokkerer automatisk klassifisering.', 'A later recovery is classified by this fact (7821 taxable / 7825 non-taxable); unclear blocks automatic classification.', 'Khoản thu hồi sau này được phân loại theo fact này (7821 chịu thuế / 7825 không); chưa rõ sẽ chặn phân loại tự động.')}
          </p>
        </div>

        <div className="grid gap-3 sm:grid-cols-2">
          <label className={label}>{L.declarer}<input className={input} value={k2.declaredBy} onChange={e => setK({ declaredBy: e.target.value })} /></label>
          <label className={label}>{L.reviewer}<input className={input} value={k2.reviewedBy} onChange={e => setK({ reviewedBy: e.target.value })} /></label>
        </div>
        <label className={label}>
          {T('Forklarende merknad (påkrevd ved positivt tapPåKrav)', 'Explanatory note (required for a positive tapPåKrav)', 'Ghi chú giải thích (bắt buộc khi tapPåKrav dương)')}
          <textarea rows={2} className={input} value={k2.rationale} onChange={e => setK({ rationale: e.target.value })} />
        </label>
        {existingPaths.length > 0 && (
          <div className="space-y-1">
            <label className="flex items-center gap-2 text-xs text-slate-600">
              <input type="checkbox" checked={k2.useExistingEvidence} onChange={e => setK({ useExistingEvidence: e.target.checked })} />
              <span>{T(`Bruk allerede registrert dokumentasjon på fakturaen (${existingPaths.length} vedlegg)`, `Use evidence already recorded on the invoice (${existingPaths.length} attachments)`, `Dùng chứng từ đã ghi trên hóa đơn (${existingPaths.length} tệp đính kèm)`)}</span>
            </label>
            {/* FIX2-H (FIX-L UI): per-attachment integrity status from the
                recorded digests — honesty only, never legal authenticity. */}
            {Array.isArray(transaction.evidenceDigestStatus) === false && typeof transaction.evidenceDigestStatus === 'object' && transaction.evidenceDigestStatus !== null && (
              <ul className="space-y-0.5">
                {existingPaths.map(p => {
                  const st = transaction.evidenceDigestStatus[p]?.status;
                  const text = st === 'verified'
                    ? T('Integritet kontrollert mot registrert kontrollsum.', 'Integrity verified against the recorded digest.', 'Toàn vẹn đã đối chiếu với checksum đã ghi.')
                    : st === 'changed'
                      ? T('Filen er endret etter at kontrollsummen ble registrert.', 'The file has changed since the digest was recorded.', 'Tệp đã thay đổi sau khi checksum được ghi.')
                      : st === 'missing'
                        ? T('Filen finnes ikke lenger.', 'The file is no longer present.', 'Tệp không còn tồn tại.')
                        : T('Ingen kontrollsum registrert ennå — integritet kan bare observeres fra neste registrering.', 'No digest recorded yet — integrity can only be observed from the next recording.', 'Chưa ghi checksum — tính toàn vẹn chỉ có thể quan sát từ lần ghi kế tiếp.');
                  return (
                    <li key={p} className={`text-[11px] leading-snug ${st === 'verified' ? 'text-emerald-700' : st === 'changed' || st === 'missing' ? 'text-rose-700' : 'text-slate-500'}`}>
                      · {text}
                    </li>
                  );
                })}
              </ul>
            )}
          </div>
        )}
        <label className={label}>
          {L.files}
          <span className="mt-1 flex flex-wrap items-center gap-2">
            <span className={secondaryButtonClass + " cursor-pointer"}>{L.choose}</span>
            <span>{k2.files.map(f => f.name).join(', ')}</span>
          </span>
          <input type="file" multiple accept="application/pdf,image/*" className="sr-only" onChange={e => setK({ files: fileEntries(e) })} />
        </label>

        {k2Preview?.expectedPostings?.length > 0 && (
          <div className="rounded-lg border border-blue-200 bg-blue-50/50 p-3 space-y-2 text-xs text-slate-700">
            <span className="font-semibold text-slate-800">
              {T(`Forhåndsvisning av posteringer (tapPåKrav: ${fmtKr(k2Preview.vatCorrection)})`, `Posting preview (tapPåKrav: ${fmtKr(k2Preview.vatCorrection)})`, `Xem trước bút toán (tapPåKrav: ${fmtKr(k2Preview.vatCorrection)})`)}
            </span>
            <ul className="divide-y divide-blue-100">
              {k2Preview.expectedPostings.map((p, idx) => (
                <li key={idx} className="flex justify-between py-1 tabular-nums">
                  <span>{p.account} · {p.name || ''}</span>
                  <span>{fmtKr(p.amount)}</span>
                </li>
              ))}
            </ul>
            {/* FIX-G (K2-F12): the DFØ remark required for a positive tapPåKrav line. */}
            {k2Preview.dfoRemarkRequired && (
              <p role="alert" className="font-medium text-amber-800">
                {T('Merknad DFØ påkrevd: positivt beløp på tidligere tapsført fordring; MVA tilbakeføres.', 'DFØ remark required: positive amount on a previously written-off claim; VAT is restored.', 'Cần ghi chú DFØ: số dương trên khoản đã xóa nợ trước đây; MVA được hoàn lại.')}
              </p>
            )}
          </div>
        )}

        <div className="flex flex-wrap gap-2">
          <button type="button" disabled={busy || paid} className={secondaryButtonClass} onClick={runK2Evaluate}>{T('Vurder vilkår', 'Assess requirements', 'Đánh giá điều kiện')}</button>
          <button type="button" disabled={busy || paid} className={secondaryButtonClass} onClick={runK2Preview}>{T('Forhåndsvis føring', 'Preview posting', 'Xem trước bút toán')}</button>
          {/* FIX-E (K2-F08): the commit stays locked until a current, matching
              preview exists. */}
          <button type="button" disabled={busy || paid || isGoodwillWaiver || !dateCheck.valid || !k2Preview?.previewReceiptID} className={primaryButtonClass} onClick={runK2Commit}>{T('Bokfør tapsføring', 'Book write-off', 'Ghi nhận xóa nợ')}</button>
        </div>

        {badDebtCases.length > 0 && (
          <div className="border-t border-slate-100 pt-3 space-y-2">
            <span className="block text-xs font-semibold text-slate-700">{T('Registrerte tapssaker', 'Recorded bad-debt cases', 'Các hồ sơ xóa nợ đã ghi')}</span>
            {badDebtCases.map(c => (
              <div key={c.id} className="rounded-lg border border-slate-200 p-3 text-xs space-y-2">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="font-medium text-slate-800">
                    {T('Sak', 'Case', 'Hồ sơ')} {String(c.id).slice(0, 8)} · {T('Tapsført', 'Written off', 'Đã xóa')}: <span className="tabular-nums">{fmtKr(c.writtenOffAmount)}</span> · {T('MVA', 'VAT', 'MVA')}: <span className="tabular-nums">{fmtKr(c.vatCorrectionAmount)}</span>
                  </span>
                  <span className="text-slate-500">{c.isReversed ? T('Reversert', 'Reversed', 'Đã đảo') : c.status}</span>
                </div>
                {/* FIX-A/F (K2-F01/F09): legacy cases recorded before the attested
                    inputs are flagged for review — never silently re-labelled. */}
                {c.relationshipReviewRequired && (
                  <p className="rounded border border-amber-200 bg-amber-50 px-2 py-1 text-[11px] font-medium text-amber-800">
                    {T('Krever oppfølging: nærstående-forholdet ble registrert før attestasjon ble innført og må vurderes på nytt.', 'Review required: the related-party status predates attestation and must be reassessed.', 'Cần rà soát: quan hệ liên quan được ghi trước khi có xác nhận, cần đánh giá lại.')}
                  </p>
                )}
                {c.taxFactReviewRequired && (
                  <p className="rounded border border-amber-200 bg-amber-50 px-2 py-1 text-[11px] font-medium text-amber-800">
                    {T('Krever oppfølging: faktisk skattefradrag ble registrert uten attestasjon og må dokumenteres.', 'Review required: the claimed-tax fact predates attestation and must be documented.', 'Cần rà soát: fact khấu trừ thuế được ghi thiếu xác nhận, cần bổ sung chứng cứ.')}
                  </p>
                )}
                {/* FIX-B (K2-F13): the persisted recovery attestations; a legacy
                    recovery without one shows as "not recorded". */}
                {Array.isArray(c.recoveryAttestations) && c.recoveryAttestations.map(att => {
                  const bankName = att.bankAccountID && Array.isArray(bankAccounts)
                    ? (bankAccounts.find(b => b.id === att.bankAccountID)
                        ? `${bankAccounts.find(b => b.id === att.bankAccountID).name || 'Bank'} · ${bankAccounts.find(b => b.id === att.bankAccountID).accountNumber || ''}`
                        : '')
                    : '';
                  return (
                    <div key={att.journalID} className="flex flex-wrap items-center gap-2">
                      <p className={`text-[11px] ${att.reversed ? 'line-through text-slate-400' : 'text-slate-500'}`}>
                        {T(`Inngang ${fmtKr(att.amount)} ${att.date}: oppgitt av ${att.declaredBy}, kontrollert av ${att.reviewedBy}`, `Recovery ${fmtKr(att.amount)} ${att.date}: declared by ${att.declaredBy}, reviewed by ${att.reviewedBy}`, `Thu hồi ${fmtKr(att.amount)} ngày ${att.date}: người khai ${att.declaredBy}, người kiểm tra ${att.reviewedBy}`)}
                        {bankName ? ` · ${bankName} (${att.bankAccount})` : ` · ${att.bankAccount}`}
                      </p>
                      {/* FIX2-K: reversing a wrongly booked recovery — a reversal
                          journal, never deletion. */}
                      {!att.reversed && !c.isReversed && (
                        <button type="button" className={secondaryButtonClass} onClick={() => setCaseAction(v => ({ ...v, caseID: c.id, mode: 'reverseRecovery', recoveryJournalID: att.journalID, opID: randomOpID(), reason: '' }))}>
                          {T('Reverser innbetaling', 'Reverse recovery', 'Đảo ngược khoản thu')}
                        </button>
                      )}
                      {att.reversed && (
                        <span className="text-[11px] italic text-slate-400">{T('(reversert)', '(reversed)', '(đã đảo)')}</span>
                      )}
                    </div>
                  );
                })}
                {Number(c.recoveredAmount || 0) > 0 && (!Array.isArray(c.recoveryAttestations) || c.recoveryAttestations.length === 0) && (
                  <p className="text-[11px] italic text-slate-500">
                    {T('Eldre innganger uten attestasjon («ikke registrert»); legges ikke automatisk til.', 'Legacy recoveries without attestation ("not recorded"); not backfilled automatically.', 'Các khoản thu hồi cũ chưa có xác nhận («chưa ghi»); không tự bổ sung.')}
                  </p>
                )}
                {!c.isReversed && (
                  <div className="flex flex-wrap gap-2">
                    <button type="button" className={secondaryButtonClass} onClick={() => setCaseAction(v => ({ ...v, caseID: c.id, mode: 'recovery', amount: String(Math.max(0, Number(c.writtenOffAmount || 0) - Number(c.recoveredAmount || 0)).toFixed(2)), opID: pendingOpID(`k2-recovery-op-${c.id}`), bankAccountID: v.bankAccountID || (Array.isArray(bankAccounts) && (bankAccounts.find(b => b.isDefault)?.id || bankAccounts[0]?.id)) || '', paymentAccount: v.paymentAccount || (Array.isArray(bankAccounts) && bankAccounts.find(b => b.isDefault)?.accountCode) || (Array.isArray(bankAccounts) && bankAccounts[0]?.accountCode) || '1920' }))}>{T('Registrer inngang', 'Record recovery', 'Ghi khoản thu hồi')}</button>
                    <button type="button" className={secondaryButtonClass} onClick={() => setCaseAction(v => ({ ...v, caseID: c.id, mode: 'reverse' }))}>{T('Reverser tapsføring', 'Reverse write-off', 'Đảo ngược xóa nợ')}</button>
                  </div>
                )}
                {caseAction.caseID === c.id && (
                  <form className="space-y-2 border-t border-slate-100 pt-2" onSubmit={runCaseSubAction}>
                    {caseAction.mode === 'recovery' ? (
                      <div className="grid gap-2 sm:grid-cols-3">
                        <label className={label}>{T('Innbetalt beløp (kr)', 'Recovered amount (kr)', 'Số thu hồi (kr)')}<input required type="number" min="0.01" step="0.01" className={input} value={caseAction.amount} onChange={e => setCaseAction(v => ({ ...v, amount: e.target.value }))} /></label>
                        {/* FIX-G (K2-F12): a real bank account selection (name · number · GL). */}
                        <label className={label}>
                          {T('Bankkonto', 'Bank account', 'Tài khoản ngân hàng')}
                          {Array.isArray(bankAccounts) && bankAccounts.length > 0 ? (
                            /* FIX2-D (K2-F18): the choice carries the bank's stable
                               ID — two banks sharing a GL stay distinct; the GL is
                               metadata, resolved by Core at posting time. */
                            <select required className={input} value={caseAction.bankAccountID} onChange={e => setCaseAction(v => ({ ...v, bankAccountID: e.target.value }))}>
                              {bankAccounts.map(b => (
                                <option key={b.id || b.accountCode} value={b.id || b.accountCode}>{`${b.name || 'Bank'} · ${b.accountNumber || ''} (${b.accountCode})`}</option>
                              ))}
                            </select>
                          ) : (
                            <input required className={input} value={caseAction.paymentAccount} onChange={e => setCaseAction(v => ({ ...v, paymentAccount: e.target.value }))} />
                          )}
                        </label>
                        <label className={label}>{T('Dato', 'Date', 'Ngày')}<WorkspaceInput language={language} type="date" required className={input} value={caseAction.date} onChange={e => setCaseAction(v => ({ ...v, date: e.target.value }))} /></label>
                      </div>
                    ) : caseAction.mode === 'reverseRecovery' ? (
                      <div className="grid gap-2 sm:grid-cols-2">
                        <label className={label}>{T('Dato for reversering av innbetaling', 'Recovery reversal date', 'Ngày đảo khoản thu')}<WorkspaceInput language={language} type="date" required className={input} value={caseAction.date} onChange={e => setCaseAction(v => ({ ...v, date: e.target.value }))} /></label>
                        <label className={label}>{T('Begrunnelse for reversering', 'Reversal reason', 'Lý do đảo ngược')}<input required className={input} value={caseAction.reason} onChange={e => setCaseAction(v => ({ ...v, reason: e.target.value }))} /></label>
                      </div>
                    ) : (
                      <div className="grid gap-2 sm:grid-cols-2">
                        <label className={label}>{T('Dato for reversering', 'Reversal date', 'Ngày đảo ngược')}<WorkspaceInput language={language} type="date" required className={input} value={caseAction.date} onChange={e => setCaseAction(v => ({ ...v, date: e.target.value }))} /></label>
                        <label className={label}>{T('Begrunnelse for reversering', 'Reversal reason', 'Lý do đảo ngược')}<input required className={input} value={caseAction.reason} onChange={e => setCaseAction(v => ({ ...v, reason: e.target.value }))} /></label>
                      </div>
                    )}
                    <div className="grid gap-2 sm:grid-cols-2">
                      <label className={label}>{L.declarer}<input required className={input} value={caseAction.declaredBy} onChange={e => setCaseAction(v => ({ ...v, declaredBy: e.target.value }))} /></label>
                      <label className={label}>{L.reviewer}<input required className={input} value={caseAction.reviewedBy} onChange={e => setCaseAction(v => ({ ...v, reviewedBy: e.target.value }))} /></label>
                    </div>
                    <div className="flex gap-2">
                      <button type="button" className={secondaryButtonClass} onClick={() => setCaseAction(v => ({ ...v, caseID: '', mode: '' }))}>{L.cancel}</button>
                      <button type="submit" disabled={busy} className={primaryButtonClass}>{caseAction.mode === 'recovery' ? T('Lagre inngang', 'Save recovery', 'Lưu khoản thu hồi') : caseAction.mode === 'reverseRecovery' ? T('Bekreft reversering av innbetaling', 'Confirm recovery reversal', 'Xác nhận đảo khoản thu') : T('Bekreft reversering', 'Confirm reversal', 'Xác nhận đảo ngược')}</button>
                    </div>
                  </form>
                )}
              </div>
            ))}
          </div>
        )}
      </div>
    </details>
    </div>}
  </section>;
}
