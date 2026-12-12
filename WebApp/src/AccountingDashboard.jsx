import ReportsWorkspace from "./ReportsWorkspace.jsx";
import ExportWorkspace from "./ExportWorkspace.jsx";
import SupplierDetailView from "./SupplierDetailView.jsx";
import PurchaseDetailView from "./PurchaseDetailView.jsx";
import TransactionDetailView from "./TransactionDetailView.jsx";
import CollectionEvidencePanel from "./CollectionEvidencePanel.jsx";
import AccountSelect from "./AccountSelect.jsx";
import ExternalSalesView from "./ExternalSalesView.jsx";
import AccountGuideView from "./AccountGuideView.jsx";
import { coreDefaultAccounts } from "./defaultAccounts.js";
import VATWorkspace from "./VATWorkspace.jsx";
import BankWorkspace from "./BankWorkspace.jsx";
import InvoiceTemplates from "./InvoiceTemplates.jsx";
import PDFPreview from "./PDFPreview.jsx";
import { createTranslator, languageOptions } from "./translations.js";
import {workspaceCounts,resolvedTheme} from './workspaceState.js';
import useSidebarResize from './useSidebarResize.js';
import InvoiceDelivery from './InvoiceDelivery.jsx';
import WorkspaceInput from './WorkspaceInput.jsx';
import CompanySwitcher from './CompanySwitcher.jsx';
import SupplementaryClaimForm from './SupplementaryClaimForm.jsx';
import NonCashSettlementForm from './NonCashSettlementForm.jsx';
import LinkExistingPostingForm from './LinkExistingPostingForm.jsx';
import ClaimPaymentAllocation from './ClaimPaymentAllocation.jsx';
import { formatMoney } from './moneyFormat.js';
import { buildBankReconciliationTiles, formatBankAccountNumber } from "./bankReconciliationTiles.js";
import { selectRecentDocuments } from './recentDocuments.js';
import Phase1Workspace from './Phase1Workspace.jsx';
import React, { useEffect, useId, useMemo, useRef, useState } from "react";
import {
  AlertCircle,
  Maximize2,
  Minimize2,
  Building2,
  Download,
  UploadCloud,
  Paperclip,
  Pencil,
  Trash2,
  FolderOpen,
  Eye,
  ArrowDownLeft,
  ArrowLeft,
  ArrowRight,
  ArrowUpRight,
  CalendarDays,
  Check,
  ChevronDown,
  ChevronRight,
  FileText,
  Home,
  PanelLeft,
  PieChart,
  Plus,
  Search,
  Settings,
  ShoppingCart,
  TrendingDown,
  TrendingUp,
  UserPlus,
  Users,
  Wallet,
  X,
  Inbox,
  Landmark,
  UserCheck,
  Receipt,
  RotateCw,
  Clock,
  CheckCircle2,
  Phone,
  Mail,
  MapPin,
  Utensils,
  Scissors,
  Store,
  Laptop,
  Wrench,
  Scale,
  FileSpreadsheet,
  BookOpen,
  Smartphone,
  CreditCard,
  ExternalLink,
  Link2,
  Sun,
  Moon,
} from "lucide-react";

export const industryOptions = [
  { id: "restaurant", labelKey: "Restaurant / Servering", icon: Utensils },
  { id: "skjonnhet", labelKey: "Skjønnhet / Velvære", icon: Scissors },
  { id: "varehandel", labelKey: "Varehandel", icon: Store },
  { id: "it", labelKey: "IT / Konsulent", icon: Laptop },
  { id: "handverker", labelKey: "Håndverker", icon: Wrench },
  { id: "annet", labelKey: "Annet", icon: Building2 },
];

export const getIndustryMeta = (industryId) => {
  const norm = (industryId || "").toLowerCase();
  if (norm.includes("restaurant") || norm.includes("servering") || norm.includes("mat")) {
    return industryOptions[0];
  }
  if (norm.includes("skjonnhet") || norm.includes("velvære") || norm.includes("frisør") || norm.includes("salon")) {
    return industryOptions[1];
  }
  if (norm.includes("varehandel") || norm.includes("butikk") || norm.includes("handel")) {
    return industryOptions[2];
  }
  if (norm.includes("it") || norm.includes("konsulent") || norm.includes("data")) {
    return industryOptions[3];
  }
  if (norm.includes("handverk") || norm.includes("håndverk") || norm.includes("bygg")) {
    return industryOptions[4];
  }
  if (norm.includes("annet")) {
    return industryOptions[5];
  }
  return industryOptions.find((o) => o.id === norm) || industryOptions[0];
};
import {
  createInvoicePDF,
  invoiceTotals,
  loadInvoiceFonts,
  loadInvoicePaymentQR,
} from "./invoicePdf.js";
const addInvoiceDays = (value, days = 14) => {
  const date = new Date(`${value}T12:00:00`);
  date.setDate(date.getDate() + days);
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
};
const demoYear = new Date().getFullYear();
const dateAfter = (days) => {
  const date = new Date();
  date.setHours(12, 0, 0, 0);
  date.setDate(date.getDate() + days);
  return date.toISOString().slice(0, 10);
};

// Amounts are expressed in major currency units. Replace these fixtures with API props.
export const mockFinancialData = {
  income: 248500,
  expenses: 136240,
  result: 112260,
  incomeChange: 12.8,
  expenseChange: 4.2,
  resultChange: 18.6,
};
export const mockTransactions = [
  {
    id: "tx-1",
    source: "invoice",
    number: 4,
    isSettled: true,
    name: "Nordlys Studio AS",
    reference: `INV-${demoYear}-041`,
    date: dateAfter(-1),
    amount: 32500,
    type: "income",
    status: "approved",
  },
  {
    id: "tx-2",
    source: "purchase",
    number: 3,
    isSettled: false,
    name: "Kontorpartner AS",
    reference: "LEV-0842",
    date: dateAfter(-2),
    amount: 8200,
    type: "expense",
    status: "pending",
  },
  {
    id: "tx-3",
    source: "invoice",
    number: 2,
    isSettled: true,
    name: "Fjord & Form AS",
    reference: `INV-${demoYear}-040`,
    date: dateAfter(-3),
    amount: 24000,
    type: "income",
    status: "approved",
  },
  {
    id: "tx-4",
    source: "purchase",
    number: 1,
    isSettled: true,
    name: "Studio Software",
    reference: "SUB-1024",
    date: dateAfter(-4),
    amount: 1200,
    type: "expense",
    status: "approved",
  },
];
export const mockPendingActions = [
  {
    id: "action-1",
    name: "Nordlys Studio AS",
    reference: `INV-${demoYear}-042`,
    dueDate: dateAfter(5),
    amount: 18750,
    type: "receivable",
  },
  {
    id: "action-2",
    name: "Fjord & Form AS",
    reference: `INV-${demoYear}-043`,
    dueDate: dateAfter(10),
    amount: 17500,
    type: "receivable",
  },
  {
    id: "action-3",
    name: "Kontorpartner AS",
    reference: "LEV-0842",
    dueDate: dateAfter(0),
    amount: 8200,
    type: "payable",
    urgent: true,
  },
];
// Sample values are used only by the standalone design preview; the native app supplies ledger reports.
const previewTerm=Math.floor(new Date().getMonth()/2)+1;
const previewYear=new Date().getFullYear();
export const mockVATPeriods=[{id:'example-vat',year:previewYear,term:previewTerm,startDate:`${previewYear}-${String(previewTerm*2-1).padStart(2,'0')}-01`,endDate:`${previewYear}-${String(previewTerm*2).padStart(2,'0')}-${new Date(previewYear,previewTerm*2,0).getDate()}`,payable:-2400,remaining:2400,status:'draft',completedOn:null}];
export const mockUpcomingEvents = [
  {
    id: "event-1",
    title: "Đối chiếu sao kê ngân hàng",
    description: "Kiểm tra giao dịch trong tháng",
    date: dateAfter(8),
    category: "bank",
    completed: false,
  },
  {
    id: "event-2",
    title: "Quyết toán MVA",
    description: "Chuẩn bị chứng từ và báo cáo",
    date: dateAfter(18),
    category: "mva",
    completed: false,
  },
  {
    id: "event-3",
    title: "Khai báo thuế doanh nghiệp",
    description: `Năm tài chính ${demoYear}`,
    date: `${demoYear + 1}-05-31`,
    category: "tax",
    completed: false,
  },
];
export const mockMonthlyData = [
  4200, 6800, 5300, 9100, 7500, 11300, 9900, 12200, 11200, 9500, 14200, 11060,
].map((value, index) => ({
  label: `Thg ${index + 1}`,
  value,
}));
const navigationGroups = [
  {
    label: "ARBEID",
    items: [
      {
        id: "overview",
        label: "Tổng quan",
        icon: Home,
      },
      {
        id: "purchases",
        label: "Mua hàng",
        icon: ShoppingCart,
        children: [
          {
            id: "purchases",
            label: "Tổng quan mua hàng",
          },
          {
            id: "purchase-new",
            label: "Mua hàng mới",
          },
          {
            id: "purchase-inbox",
            label: "Chứng từ chờ xử lý",
          },
          {
            id: "purchase-open",
            label: "Chưa thanh toán",
          },
          {
            id: "purchase-drafts",
            label: "Bản nháp mua hàng",
          },
        ],
      },
      {
        id: "sales",
        label: "Bán hàng",
        icon: TrendingUp,
        children: [
          {
            id: "sales",
            label: "Tổng quan bán hàng",
          },
          {
            id: "invoice-new",
            label: "Hóa đơn mới",
          },
          {
            id: "external-sales",
            label: "Bán hàng từ hệ thống khác",
          },
          {
            id: "sales-inbox",
            label: "Chứng từ chờ xử lý",
          },
          {
            id: "sales-open",
            label: "Chưa thu tiền",
          },
          {
            id: "sales-drafts",
            label: "Hóa đơn nháp",
          },
        ],
      },
      {
        id: "free-posting",
        label: "Fri postering",
        icon: Scale,
      },
      {
        id: "bank",
        label: "Bank & avstemming",
        icon: Landmark,
      },
    ],
  },
  {
    label: "BÁO CÁO & THUẾ",
    items: [
      {
        id: "mva",
        label: "Quyết toán MVA",
        icon: PieChart,
      },
      {
        id: "reports",
        label: "Báo cáo",
        icon: FileText,
        children: [
          {
            id: "reports",
            label: "Alle rapporter",
          },
          {
            id: "export",
            label: "Arkiv og bilag",
          },
        ],
      },
    ],
  },
  {
    label: "DANH MỤC & CÔNG CỤ",
    items: [
      {
        id: "contacts",
        label: "Khách & NCC",
        icon: Users,
        children: [
          {
            id: "contacts",
            label: "Tất cả đối tượng",
          },
          {
            id: "customers",
            label: "Khách hàng",
          },
          {
            id: "suppliers",
            label: "Nhà cung cấp",
          },
        ],
      },
      {
        id: "migration",
        label: "SAF-T-migrering",
        icon: FileSpreadsheet,
      },
      {
        id: "account-guide",
        label: "Kontoplan & veiledning",
        icon: BookOpen,
      },
    ],
  },
];

// Supply your complete chart of accounts via `accounts`; every account carries its own default rate.
export const mockAccounts = [
  {
    code: "4000",
    name: "Varekjøp",
    kind: "expense",
    defaultVAT: 25,
  },
  {
    code: "4130",
    name: "Innkjøp varer under tilvirkning",
    kind: "expense",
    defaultVAT: 15,
  },
  {
    code: "6500",
    name: "Verktøy og inventar",
    kind: "expense",
    defaultVAT: 25,
  },
  {
    code: "7140",
    name: "Reisekostnader",
    kind: "expense",
    defaultVAT: 12,
  },
  {
    code: "7500",
    name: "Forsikringspremier",
    kind: "expense",
    defaultVAT: 0,
  },
  {
    code: "3000",
    name: "Salgsinntekt",
    kind: "income",
    defaultVAT: 25,
  },
  {
    code: "3030",
    name: "Salgsinntekt, middels sats",
    kind: "income",
    defaultVAT: 15,
  },
  {
    code: "3050",
    name: "Salgsinntekt, lav sats",
    kind: "income",
    defaultVAT: 12,
  },
  {
    code: "3200",
    name: "Salgsinntekt uten MVA",
    kind: "income",
    defaultVAT: 0,
  },
];
const allNavItems = navigationGroups.flatMap((group) => group.items);
const reportRouteToTab = {
  reports: "hub", "profit-report": "resultat", "balance-report": "balanse",
  "ledger-report": "saldobalanse", transactions: "bilagsjournal",
};
const reportTabTitles = {
  hub: "Alle rapporter", resultat: "Resultatregnskap", balanse: "Balanserapport",
  saldobalanse: "Saldobalanse", hovedbok: "Hovedbok", bilagsjournal: "Bilagsjournal",
  kundereskontro: "Kundereskontro", leverandorreskontro: "Leverandørreskontro",
  fakturajournal: "Fakturajournal", kjopsoversikt: "Kjøpsoversikt",
  mva: "MVA-spesifikasjon", arkiv: "Arkiv og bilag",
};
const routeLabels = Object.fromEntries([
  ...allNavItems.flatMap((item) => [
    [item.id, item.label],
    ...(item.children ?? []).map((child) => [child.id, child.label]),
  ]),
  ["settings", "Cài đặt"],
  ["actions", "Hóa đơn cần xử lý"],
  ["contact-new", "Thêm đối tượng"],
]);
const primaryButtonClass =
  "inline-flex items-center justify-center gap-2 rounded-lg bg-blue-600 px-4 py-2.5 text-[14px] font-medium text-white transition hover:bg-blue-700 disabled:cursor-not-allowed disabled:opacity-40";
const secondaryButtonClass =
  "inline-flex items-center justify-center gap-2 rounded-lg border border-slate-200 bg-surface px-3 py-2.5 text-[14px] font-medium text-slate-600 transition hover:bg-slate-50";
const statusStyles = {
  approved: {
    label: "Đã duyệt",
    className: "bg-emerald-50 text-emerald-700 ring-emerald-600/10",
  },
  pending: {
    label: "Chờ thanh toán",
    className: "bg-amber-50 text-amber-800 ring-amber-600/10",
  },
  draft: {
    label: "Bản nháp",
    className: "bg-slate-100 text-slate-600 ring-slate-500/10",
  },
  reversed:{label:"Đã hoàn tác",className:"bg-slate-100 text-slate-600 ring-slate-500/10"},
  credited:{label:"Đã ghi có",className:"bg-slate-100 text-slate-600 ring-slate-500/10"},
};
const inputClass =
  "w-full rounded-lg border border-slate-200 bg-surface px-3 py-2.5 text-[16px] text-slate-800 outline-none transition focus:border-blue-500 focus:ring-4 focus:ring-blue-500/10";
const focusClass =
  "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-blue-500 focus-visible:ring-offset-2";
const cardClass =
  "rounded-xl border border-slate-200/90 bg-surface shadow-[0_2px_6px_-3px_rgba(15,23,42,0.08)]";
function smoothPath(points) {
  return points.reduce((path, point, index) => {
    if (!index) return `M ${point.x},${point.y}`;
    const previous = points[index - 1];
    const before = points[index - 2] || previous;
    const next = points[index + 1] || point;
    return `${path} C ${previous.x + (point.x - before.x) / 6},${previous.y + (point.y - before.y) / 6} ${point.x - (next.x - previous.x) / 6},${point.y - (next.y - previous.y) / 6} ${point.x},${point.y}`;
  }, "");
}

const BANK_ACCOUNT_TYPE_OPTIONS = [
  { value: "vanlig", labelNo: "Vanlig", labelVi: "Tài khoản thường (Vanlig driftskonto)", defaultCode: "1920", helpNo: "Konto 1920 · Bankinnskudd driftskonto.", helpVi: "Konto 1920 · Tài khoản tiền gửi ngân hàng hoạt động chính." },
  { value: "utenlandsk", labelNo: "Utenlandsk bankkonto", labelVi: "Tài khoản ngân hàng nước ngoài (Valutakonto)", defaultCode: "1920", helpNo: "Konto 1920 · Valutakonto / Bankinnskudd i utenlandsk bank.", helpVi: "Konto 1920 · Tài khoản ngoại tệ / Ngân hàng quốc tế." },
  { value: "betalingstjeneste", labelNo: "Betalingstjeneste", labelVi: "Cổng thanh toán (Stripe, Vipps, PayPal, Klarna...)", defaultCode: "1927", helpNo: "Konto 1925 / 1927 / 1980 · Oppgjørskonto for betalingstjenester før utbetaling til bank.", helpVi: "Tài khoản trung gian đối soát cổng thanh toán (1925 Vipps, 1980 PayPal, 1927 Stripe/Klarna)." },
  { value: "kredittkort", labelNo: "Kredittkort", labelVi: "Thẻ tín dụng doanh nghiệp (Kredittkort / Firmakort)", defaultCode: "1926", helpNo: "Konto 1926 / 2380 · Firmakort og kredittkort for bedriftskjøp.", helpVi: "Konto 1926 · Thẻ thanh toán / Thẻ tín dụng công ty." },
  { value: "aksjekonto", labelNo: "Aksjekonto/meglerkonto", labelVi: "Tài khoản chứng khoán / Môi giới (Aksjekonto)", defaultCode: "1920", helpNo: "Konto 1920 / 1811 · Meglerkonto (f.eks. Nordnet, DNB Markets, Pareto).", helpVi: "Konto 1920 / 1811 · Tài khoản đầu tư chứng khoán." },
  { value: "kassekreditt", labelNo: "Kassekreditt", labelVi: "Tài khoản thấu chi (Kassekreditt)", defaultCode: "2380", helpNo: "Konto 2380 · Kassekreditt i bank (kortsiktig kredittfasilitet).", helpVi: "Konto 2380 · Hạn mức thấu chi ngân hàng." },
  { value: "skattetrekk", labelNo: "Skattetrekk", labelVi: "Tài khoản thuế khấu trừ lương (Skattetrekkskonto)", labelEn: "Tax deduction (Skattetrekk)", defaultCode: "1950", helpNo: "Konto 1950 · Bankinnskudd for ansattes forskuddstrekk. Fra 1. januar 2026 er kravet om egen skattetrekkskonto avviklet (Skatteetaten), og forskuddstrekk betales direkte til Skatteetaten. En saldo som står igjen på en gammel skattetrekkskonto er ikke automatisk fri: saldoen vurderes ut fra beløpet etter innbetalingen av 6. termin 2025 — saldo på 12 000 kr eller mer må søkes frigitt hos Skatteetaten, mens saldo under 12 000 kr ble frigitt automatisk etter 10. april 2026. Midlene er beskyttet mot annen bruk til de er frigitt eller kontoen er avviklet.", helpVi: "Konto 1950 · Tài khoản giữ thuế TNCN khấu trừ của nhân viên. Từ 1/1/2026 yêu cầu tài khoản skattetrekk riêng đã bị bãi bỏ (Skatteetaten), và thuế khấu trừ được nộp trực tiếp cho Skatteetaten. Số dư còn lại trên tài khoản skattetrekk cũ không tự động được dùng tự do: số dư được xét theo số tiền sau khi đã nộp kỳ 6/2025 — số dư từ 12 000 kr trở lên phải xin Skatteetaten giải phóng, còn số dư dưới 12 000 kr được tự động giải phóng sau 10/4/2026. Tiền vẫn bị hạn chế sử dụng cho đến khi được giải phóng hoặc tài khoản được đóng.", helpEn: "Account 1950 · Bank account for employees' withheld tax (forskuddstrekk). From 1 January 2026 the requirement for a separate tax deduction account was abolished (Skatteetaten), and withheld tax is paid directly to Skatteetaten. A balance left on an old tax deduction account is not automatically free to use: the balance is assessed as it stood after the payment of term 6/2025 — a balance of NOK 12,000 or more must be applied for release from Skatteetaten, while a balance below NOK 12,000 was released automatically after 10 April 2026. The funds are protected from other use until they are released or the account is closed." },
  { value: "annet", labelNo: "Annet", labelVi: "Khác (Annet)", labelEn: "Other", defaultCode: "1920", helpNo: "Konto 1920 · Annen bank-, lommebok- eller betalingskonto hos en leverandør som ikke står på listen. Oppgi leverandør/tjeneste og kontonummer eller annen identifikator slik de faktisk er.", helpVi: "Konto 1920 · Tài khoản ngân hàng, ví hoặc thanh toán khác tại một nhà cung cấp chưa có trong danh sách. Nhập đúng nhà cung cấp/dịch vụ và số tài khoản hoặc định danh thực tế.", helpEn: "Account 1920 · Another bank, wallet or payment account with a provider that is not listed. Enter the provider/service and the account number or other identifier exactly as they are." },
];

const PAYMENT_SERVICES_COMMON = ["Stripe", "PayPal", "Klarna", "Zettle", "Vipps"];
const PAYMENT_SERVICES_OTHER = [
  "Square", "BrainTree", "Google Pay", "WePay", "Alipay", "Nets",
  "Shopify", "WooPayments", "Bambora", "Clearhaus", "Amazon",
  "Paylike", "Wise", "Dintero", "SumUp", "Kustom", "Annen",
];
const BROKER_SERVICES = ["Nordnet", "DNB Markets", "Pareto Securities", "Saxo Bank", "Kron", "Annen megler"];

function resolveSuggestedKontokode(methodType, subService) {
  if (methodType === "skattetrekk") return "1950";
  if (methodType === "kassekreditt") return "2380";
  if (methodType === "kredittkort" || methodType === "card") return "1926";
  if (methodType === "betalingstjeneste" || methodType === "vipps" || methodType === "paypal") {
    const s = String(subService || methodType).toLowerCase();
    if (s.includes("vipps")) return "1925";
    if (s.includes("paypal")) return "1980";
    if (s.includes("klarna")) return "1579";
    return "1927";
  }
  return "1920";
}

export function paymentAccountIdentifier(accountNumber, emailUsername) {
  return String(accountNumber || "").trim() || String(emailUsername || "").trim();
}

const BANK_NUMBER_DISPLAY_TYPES = new Set(["bank", "vanlig", "utenlandsk", "kassekreditt", "skattetrekk", "mva"]);

// Display helper: Norwegian bank account numbers are shown grouped
// 4-2-5 with dots (1234.56.78901); other identifiers stay as stored.
export function displayAccountIdentifier(account) {
  const raw = String(account?.accountNumber || "");
  const type = String(account?.type || "").trim().toLowerCase();
  return BANK_NUMBER_DISPLAY_TYPES.has(type) ? formatBankAccountNumber(raw) : raw;
}

export function shouldAutomaticallyMapBankAccount(account, manualAccountCode, methodType) {
  return !account && !manualAccountCode && (methodType === "vanlig" || methodType === "utenlandsk");
}

// Changing a type or provider must not silently change an existing ledger link.
export function nextAccountCodeForTypeChange(account, currentCode, newType, provider = "") {
  return account ? currentCode : resolveSuggestedKontokode(newType, provider);
}

export function nextReconciliationVisibility(account, currentHidden, newType) {
  if (account) return currentHidden;
  if (["vanlig", "utenlandsk", "skattetrekk", "kassekreditt"].includes(newType)) return false;
  if (["betalingstjeneste", "aksjekonto"].includes(newType)) return true;
  return currentHidden;
}

export function BankAccountDialogForm({ account, onSave, onCancel, t, isOnlyAccount, chartOfAccounts = [], language = "no" }) {
  const isVi = language === "vi";
  const isEn = language === "en";
  const initialType = (() => {
    const raw = account?.type || "vanlig";
    if (raw === "bank") return "vanlig";
    if (raw === "other") return "annet";
    if (raw === "wallet" || raw === "paymentService") return "betalingstjeneste";
    if (raw === "vipps" || raw === "paypal") return "betalingstjeneste";
    if (raw === "card") return "kredittkort";
    return raw;
  })();
  const initialService =
    account?.provider ||
    account?.subService ||
    (account?.type === "vipps" ? "Vipps" : account?.type === "paypal" ? "PayPal" : "Stripe");

  const [methodType, setMethodType] = useState(initialType);
  const [subService, setSubService] = useState(initialService);
  const [name, setName] = useState(account?.name || "");
  const [accountNumber, setAccountNumber] = useState(account?.accountNumber || "");
  const [emailUsername, setEmailUsername] = useState(account?.emailUsername || "");
  const [identityError, setIdentityError] = useState(false);
  const [hideFromReconciliation, setHideFromReconciliation] = useState(
    Boolean(account?.hideFromReconciliation)
  );
  const [showInternational, setShowInternational] = useState(
    Boolean(account?.iban || account?.bic || initialType === "utenlandsk")
  );
  const [iban, setIban] = useState(account?.iban || "");
  const [bic, setBic] = useState(account?.bic || "");
  const [accountCode, setAccountCode] = useState(
    account?.accountCode || resolveSuggestedKontokode(initialType, initialService)
  );
  const [manualAccountCode, setManualAccountCode] = useState(false);
  const autoMapAccount = shouldAutomaticallyMapBankAccount(account, manualAccountCode, methodType);
  const [isDefault, setIsDefault] = useState(
    account ? Boolean(account.isDefault) : isOnlyAccount
  );

  const handleTypeChange = (newType) => {
    setMethodType(newType);
    const defaultSub =
      newType === "betalingstjeneste"
        ? "Stripe"
        : newType === "aksjekonto"
        ? "Nordnet"
        : "";
    if (defaultSub) setSubService(defaultSub);
    setAccountCode(nextAccountCodeForTypeChange(account, accountCode, newType, defaultSub));
    if (!account) setManualAccountCode(false);
    setHideFromReconciliation(nextReconciliationVisibility(account, hideFromReconciliation, newType));
    if (newType === "utenlandsk") setShowInternational(true);
    if (!account) {
      if (newType === "skattetrekk") setName("Skattetrekkskonto");
      else if (newType === "kassekreditt") setName("Kassekreditt");
      else if (newType === "kredittkort") setName("Firmakort / Kredittkort");
      else if (newType === "aksjekonto") setName("Aksjekonto Nordnet");
      else if (newType === "betalingstjeneste") setName("Stripe / Vipps oppgjørskonto");
      else if (newType === "utenlandsk") setName("Valutakonto EUR/USD");
      else setName("Driftskonto");
    }
  };

  const handleServiceChange = (srv) => {
    setSubService(srv);
    setAccountCode(nextAccountCodeForTypeChange(account, accountCode, methodType, srv));
    if (!account) {
      setName(`${srv} bedriftskonto`);
    }
  };

  const activeTypeInfo =
    BANK_ACCOUNT_TYPE_OPTIONS.find((o) => o.value === methodType) ||
    BANK_ACCOUNT_TYPE_OPTIONS[0];

  const requiredBadge = (
    <span className="ml-2 inline-block rounded bg-rose-600 px-1.5 py-0.5 text-[12px] font-bold uppercase tracking-wide text-white">
      {isVi ? "Bắt buộc" : "Påkrevd"}
    </span>
  );

  return (
    <form
      className="space-y-4 text-slate-900"
      onSubmit={(e) => {
        e.preventDefault();
        const identifier = methodType === "betalingstjeneste"
          ? paymentAccountIdentifier(accountNumber, emailUsername) : accountNumber.trim();
        if (methodType === "betalingstjeneste" && !identifier) {
          setIdentityError(true);
          return;
        }
        onSave({
          id: account?.id,
          type: methodType,
          subService:
            methodType === "betalingstjeneste" || methodType === "aksjekonto" || methodType === "annet"
              ? subService
              : "",
          provider:
            methodType === "betalingstjeneste" || methodType === "aksjekonto" || methodType === "annet"
              ? subService
              : account?.provider || "",
          name: name.trim(),
          accountNumber: identifier,
          emailUsername: emailUsername.trim(),
          hideFromReconciliation,
          accountCode: autoMapAccount ? "" : accountCode,
          autoMapAccount,
          iban: showInternational ? iban.trim() : "",
          bic: showInternational ? bic.trim() : "",
          isDefault,
        });
      }}
    >
      {/* Navn */}
      <div>
        <label className="block text-xs font-semibold text-slate-700">
          {isVi ? "Tên tài khoản (Navn)" : "Navn"}
          {requiredBadge}
        </label>
        <input
          value={name}
          onChange={(e) => setName(e.target.value)}
          required
          maxLength={80}
          placeholder={
            methodType === "skattetrekk"
              ? "f.eks. Skattetrekkskonto DNB"
              : methodType === "betalingstjeneste"
              ? `f.eks. ${subService} Oppgjørskonto`
              : "f.eks. Driftskonto DNB"
          }
          className="mt-1.5 w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 placeholder-slate-400 focus:border-emerald-500 focus:outline-none"
        />
      </div>

      {/* Type */}
      <div>
        <label className="block text-xs font-semibold text-slate-700">
          {isVi ? "Loại tài khoản (Type)" : "Type"}
        </label>
        <select
          value={methodType}
          onChange={(e) => handleTypeChange(e.target.value)}
          className="mt-1.5 w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm font-medium text-slate-900 focus:border-emerald-500 focus:outline-none"
        >
          {BANK_ACCOUNT_TYPE_OPTIONS.map((opt) => (
            <option key={opt.value} value={opt.value} className="bg-surface text-slate-900">
              {isVi ? opt.labelVi : isEn && opt.labelEn ? opt.labelEn : opt.labelNo}
            </option>
          ))}
        </select>
      </div>

      {/* Betalingstjeneste sub-dropdown */}
      {methodType === "betalingstjeneste" && (
        <div className="space-y-3">
          <div>
            <label className="block text-xs font-semibold text-slate-700">
              {isVi ? "Đơn vị thanh toán (Betalingstjeneste)" : "Betalingstjeneste"}
            </label>
            <select
              value={subService}
              onChange={(e) => handleServiceChange(e.target.value)}
              className="mt-1.5 w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 focus:border-emerald-500 focus:outline-none"
            >
              <optgroup label="Vanlige betalingstjenester" className="bg-surface text-emerald-600">
                {PAYMENT_SERVICES_COMMON.map((s) => (
                  <option key={s} value={s} className="bg-surface text-slate-900">
                    {s}
                  </option>
                ))}
              </optgroup>
              <optgroup label="Andre betalingstjenester" className="bg-surface text-slate-500">
                {PAYMENT_SERVICES_OTHER.map((s) => (
                  <option key={s} value={s} className="bg-surface text-slate-900">
                    {s}
                  </option>
                ))}
              </optgroup>
            </select>
          </div>

          <div className="rounded-xl border border-blue-500/30 bg-blue-500/10 p-3.5 text-xs text-slate-700 leading-relaxed">
            {isVi
              ? `Hướng dẫn hạch toán ${subService}: Doanh thu qua ${subService} được ghi nhận vào tài khoản đối soát (${accountCode}) trước khi trừ phí dịch vụ (konto 7770) và rút về tài khoản ngân hàng chính (1920).`
              : `Slik føres regnskap med ${subService}: Salg og innbetalinger bokføres mot oppgjørskonto (${accountCode}), gebyrer føres mot konto 7770, og utbetalinger overføres til driftskonto (1920).`}
          </div>
        </div>
      )}

      {/* Annet: free-text provider (the provider list is open) */}
      {methodType === "annet" && (
        <div>
          <label className="block text-xs font-semibold text-slate-700">
            {isVi ? "Nhà cung cấp / dịch vụ (Leverandør / tjeneste)" : isEn ? "Provider / service" : "Leverandør / tjeneste"}
          </label>
          <input
            type="text"
            value={subService}
            onChange={(e) => setSubService(e.target.value)}
            maxLength={60}
            placeholder={isVi ? "f.eks. Revolut, Wise Business..." : "f.eks. Revolut, Wise Business..."}
            className="mt-1.5 w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 placeholder-slate-400 focus:border-emerald-500 focus:outline-none"
          />
        </div>
      )}

      {/* Aksjekonto/meglerkonto sub-dropdown */}
      {methodType === "aksjekonto" && (
        <div>
          <label className="block text-xs font-semibold text-slate-700">
            {isVi ? "Công ty chứng khoán / Môi giới (Tjeneste)" : "Tjeneste"}
          </label>
          <select
            value={subService}
            onChange={(e) => handleServiceChange(e.target.value)}
            className="mt-1.5 w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 focus:border-emerald-500 focus:outline-none"
          >
            {BROKER_SERVICES.map((b) => (
              <option key={b} value={b} className="bg-surface text-slate-900">
                {b}
              </option>
            ))}
          </select>
        </div>
      )}

      {/* Skjul kontoen fra bankavstemming */}
      {methodType !== "vanlig" && methodType !== "skattetrekk" && (
        <label className="flex items-center gap-2.5 cursor-pointer select-none pt-1">
          <input
            type="checkbox"
            checked={hideFromReconciliation}
            onChange={(e) => setHideFromReconciliation(e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 bg-slate-50 text-emerald-600 focus:ring-emerald-500"
          />
          <span className="text-xs font-medium text-slate-700">
            {isVi
              ? "Ẩn tài khoản này khỏi mục đối chiếu sao kê ngân hàng tự động (Skjul kontoen fra bankavstemming)"
              : "Skjul kontoen fra bankavstemming"}
          </span>
        </label>
      )}

      {/* Brukernavn (e-post) OR Bankkontonummer */}
      {methodType === "betalingstjeneste" ? (
        <div className="grid gap-4 sm:grid-cols-2">
          <div>
            <label className="block text-xs font-semibold text-slate-700">
              {isVi ? "Tài khoản / Email đăng nhập (Brukernavn / e-post)" : "Brukernavn (e-post)"}
            </label>
            <input
              type="text"
              value={emailUsername}
              onChange={(e) => { setIdentityError(false); setEmailUsername(e.target.value); }}
              required={!accountNumber.trim()}
              placeholder={`f.eks. firma@example.org`}
              className="mt-1.5 w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm text-slate-900 placeholder-slate-400 focus:border-emerald-500 focus:outline-none"
            />
          </div>
          <div>
            <label className="block text-xs font-semibold text-slate-700">
              {isVi ? "Mã số / ID định danh (Kundenr / Merchant-ID)" : "Merchant-ID / Kontonummer (valgfritt)"}
            </label>
            <input
              type="text"
              value={accountNumber}
              onChange={(e) => { setIdentityError(false); setAccountNumber(e.target.value); }}
              required={!emailUsername.trim()}
              placeholder="f.eks. 500123 / acct_123"
              className="mt-1.5 w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm font-mono text-slate-900 placeholder-slate-400 focus:border-emerald-500 focus:outline-none"
            />
          </div>
          <p className="text-xs text-slate-500 sm:col-span-2">{isVi ? "Nhập ít nhất một trong hai: tên đăng nhập hoặc mã tài khoản." : isEn ? "Enter at least one: username or account ID." : "Oppgi minst ett av feltene: brukernavn eller konto-ID."}</p>
          {identityError && <p role="alert" className="text-xs text-rose-600 sm:col-span-2">{isVi ? "Nhập email, tên đăng nhập hoặc mã tài khoản thực tế." : isEn ? "Enter the actual email, username or account ID." : "Oppgi faktisk e-post, brukernavn eller konto-ID."}</p>}
        </div>
      ) : (
        <div>
          <label className="block text-xs font-semibold text-slate-700">
            {methodType === "annet"
              ? (isVi ? "Số tài khoản hoặc mã định danh" : isEn ? "Account number or identifier" : "Kontonummer eller identifikator")
              : methodType === "kredittkort"
              ? isVi
                ? "Số tài khoản / 4 số cuối thẻ (Bankkontonummer / Kortnr)"
                : "Bankkontonummer / Kortnummer"
              : isVi
              ? "Số tài khoản ngân hàng 11 số (Bankkontonummer)"
              : "Bankkontonummer"}
            {requiredBadge}
          </label>
          <input
            type="text"
            value={["vanlig", "bank", "kassekreditt", "skattetrekk"].includes(methodType) ? formatBankAccountNumber(accountNumber) : accountNumber}
            onChange={(e) => setAccountNumber(["vanlig", "bank", "kassekreditt", "skattetrekk"].includes(methodType) ? e.target.value.replace(/\D+/g, "").slice(0, 11) : e.target.value)}
            required
            maxLength={35}
            placeholder={methodType === "kredittkort" ? "f.eks. *4589 eller 11 siffer" : "1234.56.78901"}
            className="mt-1.5 w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm font-mono text-slate-900 placeholder-slate-400 focus:border-emerald-500 focus:outline-none"
          />
        </div>
      )}

      {/* Auto-mapped Regnskapskonto (Kontokode) — advanced:
          the app assigns the ledger account automatically; per the
          owner requirement the ordinary flow never asks the user to
          pick a GL code, so the mapping lives behind this toggle. */}
      <details className="rounded-xl border border-emerald-500/30 bg-slate-50 p-4 space-y-2.5">
        <summary className="flex cursor-pointer flex-wrap items-center justify-between gap-2">
          <span className="text-xs font-bold text-emerald-600">
            {isVi
              ? "Nâng cao: tài khoản sổ cái tương ứng chuẩn Mini Regnskap (Tilknyttet regnskapskonto)"
              : "Avansert: tilknyttet regnskapskonto i kontoplanen"}
          </span>
          <span className="rounded-md bg-emerald-500/15 border border-emerald-500/30 px-2 py-0.5 font-mono text-[12px] font-semibold text-emerald-600">
            {autoMapAccount ? (isVi ? "Tự chọn khi lưu" : isEn ? "Assigned when saved" : "Velges automatisk ved lagring") : accountCode}
          </span>
        </summary>

        <select
          value={autoMapAccount ? "" : accountCode}
          onChange={(e) => { setManualAccountCode(true); setAccountCode(e.target.value); }}
          className="w-full rounded-xl border border-slate-200 bg-surface px-3.5 py-2 text-xs font-semibold text-slate-900 focus:border-emerald-500 focus:outline-none"
        >
          {autoMapAccount && <option value="" disabled>{isVi ? "Tự chọn khi lưu" : isEn ? "Assigned when saved" : "Velges automatisk ved lagring"}</option>}
          {!chartOfAccounts.some((item) => String(item.code) === String(accountCode)) && (
            <option value={accountCode}>{accountCode}</option>
          )}
          {chartOfAccounts.filter((item) => /^(1|2)/.test(String(item.code))).map((item) => (
            <option key={item.code} value={item.code}>{item.code} · {item.name}</option>
          ))}
        </select>

        <p className="text-[12px] text-slate-600 leading-relaxed">
          {autoMapAccount
            ? (isVi ? "Ứng dụng chọn tài khoản phù hợp khi lưu." : isEn ? "The app assigns an appropriate ledger account when you save." : "Appen velger en passende regnskapskonto når du lagrer.")
            : methodType === "skattetrekk"
              ? (isVi ? activeTypeInfo.helpVi : isEn ? activeTypeInfo.helpEn : activeTypeInfo.helpNo)
              : (isVi ? "Tên tài khoản lấy từ hệ thống tài khoản của doanh nghiệp." : isEn ? "Account names come from the company chart of accounts." : "Kontonavn hentes fra foretakets kontoplan.")}
        </p>
      </details>

      {/* International payment info (BIC / IBAN) */}
      <div className="space-y-3 pt-1">
        <label className="flex items-center gap-2.5 cursor-pointer select-none">
          <input
            type="checkbox"
            checked={showInternational}
            onChange={(e) => setShowInternational(e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 bg-slate-50 text-emerald-600 focus:ring-emerald-500"
          />
          <span className="text-xs font-medium text-slate-700">
            {isVi
              ? "Thêm thông tin thanh toán quốc tế IBAN / BIC (Jeg vil legge til internasjonal betalingsinformasjon)"
              : "Jeg vil legge til internasjonal betalingsinformasjon"}
          </span>
        </label>

        {showInternational && (
          <div className="space-y-3 rounded-xl border border-slate-200 bg-slate-50 p-4">
            <div className="rounded-lg border border-blue-500/20 bg-blue-500/10 p-3 text-xs text-slate-700 leading-relaxed">
              {isVi
                ? "Để chuyển tiền giữa các ngân hàng khác quốc gia, mã BIC/SWIFT và số IBAN là bắt buộc."
                : "For overføring av penger mellom banker fra ulike land er BIC- og IBAN-nummer nødvendig. Dersom informasjon om din bank ikke blir funnet automatisk kan du legge den inn manuelt."}
            </div>
            <div className="grid gap-3 sm:grid-cols-2">
              <div>
                <label className="block text-xs font-semibold text-slate-700">
                  BIC / SWIFT
                </label>
                <input
                  value={bic}
                  onChange={(e) => setBic(e.target.value)}
                  maxLength={20}
                  placeholder="f.eks. DNBANOKKXXX"
                  className="mt-1 w-full rounded-xl border border-slate-200 bg-surface px-3 py-2 text-xs font-mono text-slate-900 placeholder-slate-400 focus:border-emerald-500 focus:outline-none"
                />
              </div>
              <div>
                <label className="block text-xs font-semibold text-slate-700">
                  IBAN
                </label>
                <input
                  value={iban}
                  onChange={(e) => setIban(e.target.value)}
                  maxLength={40}
                  placeholder="f.eks. NO93 8601 1117 947"
                  className="mt-1 w-full rounded-xl border border-slate-200 bg-surface px-3 py-2 text-xs font-mono text-slate-900 placeholder-slate-400 focus:border-emerald-500 focus:outline-none"
                />
              </div>
            </div>
          </div>
        )}
      </div>

      {/* Default checkbox */}
      <label className="flex items-center gap-2.5 pt-1 cursor-pointer select-none">
        <input
          type="checkbox"
          checked={isDefault}
          onChange={(e) => setIsDefault(e.target.checked)}
          className="h-4 w-4 rounded border-slate-300 bg-slate-50 text-emerald-600 focus:ring-emerald-500"
        />
        <span className="text-xs font-medium text-slate-700">
          {isVi
            ? "Đặt làm tài khoản mặc định trên hóa đơn và phiếu thu/chi"
            : "Bruk som standardkonto for fakturaer og betalinger"}
        </span>
      </label>

      {/* Actions */}
      <div className="flex items-center justify-end gap-3 border-t border-slate-200 pt-4">
        <button
          type="button"
          onClick={onCancel}
          className="rounded-xl px-4 py-2.5 text-xs font-semibold text-slate-600 hover:bg-slate-100 hover:text-slate-900 transition-colors"
        >
          {isVi ? "Hủy (Avbryt)" : "Avbryt"}
        </button>
        <button
          type="submit"
          className="inline-flex items-center gap-2 rounded-xl bg-emerald-600 px-5 py-2.5 text-xs font-bold text-white shadow-sm hover:bg-emerald-500 transition-colors"
        >
          <Check size={14} />
          {account
            ? isVi
              ? "Lưu thay đổi"
              : "Lagre endringer"
            : isVi
            ? "Thêm tài khoản ngân hàng (Legg til ny bankkonto)"
            : "Legg til ny bankkonto"}
        </button>
      </div>
    </form>
  );
}

/**
 * Drop-in dashboard: React + Tailwind CSS + lucide-react; no chart library required.
 * Pass fresh data through props. Callbacks hand navigation and creation to your app.
 * With no callbacks, the component provides a working, in-memory preview.
 */
// UI fix 2026-11-03 (item 5): the dialog size (Standard / Bred /
// Fullskjerm) is remembered per dialog type — Anh's decision 2026-11-01.
// Stored in localStorage, following the sidebar-width pattern in
// useSidebarResize.js; falls back to "normal" when nothing is stored.
const DIALOG_SIZE_STORAGE_PREFIX = "miniregnskap_dialog_size_";
const DIALOG_SIZE_VALUES = ["normal", "wide", "full"];
function readRememberedDialogSize(type) {
  if (!type) return "normal";
  try {
    const value = window.localStorage.getItem(DIALOG_SIZE_STORAGE_PREFIX + type);
    return DIALOG_SIZE_VALUES.includes(value) ? value : "normal";
  } catch {
    return "normal";
  }
}
function rememberDialogSize(type, size) {
  if (!type || !DIALOG_SIZE_VALUES.includes(size)) return;
  try {
    window.localStorage.setItem(DIALOG_SIZE_STORAGE_PREFIX + type, size);
  } catch {
    /* storage unavailable — the size simply will not persist */
  }
}

// FIX3-K: image preview with a view-only rotate button (clockwise, 90°
// steps) for receipts photographed sideways. The rotation is pure CSS on
// the preview element — the stored file is never rewritten (its digest is
// registered in the ledger) and the angle is not persisted. At 90°/270°
// the element is additionally scaled so the whole image stays inside the
// panel instead of overflowing sideways.
function PreviewImage({
  src,
  name,
  rotation = 0,
  onRotate,
  rotateLabel,
  imgClassName = "max-h-[700px] w-full rounded-lg bg-surface object-contain",
  maxHeight = 700,
}) {
  const imgRef = useRef(null);
  const [fitScale, setFitScale] = useState(1);
  useEffect(() => {
    const img = imgRef.current;
    if (!img || rotation % 180 === 0) {
      setFitScale(1);
      return;
    }
    const boxW = img.clientWidth;
    const boxH = img.clientHeight;
    if (boxW > 0 && boxH > 0)
      setFitScale(Math.min(1, boxW / boxH, maxHeight / boxW));
  }, [rotation, src, maxHeight]);
  return (
    <div className="relative">
      <img
        ref={imgRef}
        src={src}
        alt={name}
        className={imgClassName}
        style={{
          transform: `rotate(${rotation}deg) scale(${fitScale})`,
        }}
      />
      <button
        type="button"
        onClick={onRotate}
        title={rotateLabel}
        aria-label={rotateLabel}
        className="absolute right-2 top-2 inline-flex items-center gap-1 rounded-lg bg-surface/90 px-2 py-1.5 text-[12px] font-medium text-slate-600 shadow-sm ring-1 ring-slate-200 transition hover:text-slate-900"
      >
        <RotateCw size={14} />
        {rotateLabel}
      </button>
    </div>
  );
}

export default function AccountingDashboard(props) {
  // FIX3-H wiring: props are destructured in the body so the route layer
  // can also spread the full prop set into ExternalSalesView.
  const {
  companyName = "Mock Company AS",
  orgNumber = "123 456 789",
  currentYear = demoYear,
  currency = "NOK",
  locale,
  language,
  defaultLanguage = "no",
  onLanguageChange,
  financialData = mockFinancialData,
  transactions = mockTransactions,
  pendingActions = mockPendingActions,
  upcomingEvents = mockUpcomingEvents,
  monthlyData = mockMonthlyData,
  languageLabel = "Norsk",
  appearance: savedAppearance,
  onAppearanceChange,
  theme: savedTheme = "standard",
  onThemeChange,
  companyIndustry: savedIndustry = "restaurant",
  sidebarWidth: savedSidebarWidth, onSidebarWidthChange,
  accounts = mockAccounts,
  chartOfAccounts = [],
  accountBalances = {},
  companyVATRegistered = true,
  companyDetails = {},
  interestSettings = {method:"automatic", rates:[]}, onSaveInterestSettings,
  onExportSAFT, onExportArchive, onExportReportCSV, exportYears=[], sourceArchives=[], onImportSourceArchive,onSourceArchiveEntries,onOpenSourceArchiveFile,onPostFreeEntry, onGetReports,
  onPreviewSAFT, onCommitSAFT,
  onIssueInvoice, onExportPDF, onPrepareInvoiceDelivery, onComposeInvoiceEmail, emailClients=[],
  onSaveDraft,onPostPurchase,onPostExternalSale,onRecordPayment,onNonCashCandidates,onPreviewNonCashSettlement,onCreateNonCashSettlement,onReverseNonCashSettlement,onPreviewDebtForgiveness,onCreateDebtForgiveness,onReverseDebtForgiveness,onGetAllocationCandidates,onAllocateExistingPosting,onUnlinkAllocation,onPreviewSupplementaryClaim,onCalculateLateInterest,onIssueSupplementaryClaim,onReverseSupplementaryClaim,onRecordCollectionEvent,onRecordSecurityEvent,onVerifyLegacyVATOrigin,onReversePayment,onCancelPurchase,onSaveCompany,onSaveContact,onDeleteDraft,onOpenNative,
  // FIX-K (K1-F11): read-only allocation capacity evaluation for the re-link form.
  onEvaluateAllocationCapacity,
  contactsData = [],profileID, companyProfiles=[],archivedCompanyProfiles=[],saftPreview,onSwitchProfile,onCreateProfile,onArchiveProfile,onRestoreProfile,onPreviewTransfer,onImportTransfer,onConnectSync, vatPeriods = mockVATPeriods, migratedOpenItems = [], onRecordVATMovement, onCompleteVAT, duplicateDocuments, inboxFiles, onEnqueueFiles, onStartInbox, onRemoveInbox,
  editingSessions = [],onSaveEditorSession,
  bankStatements=[],bankAccounts=[],onPreviewBankStatement,onImportBankStatement,onMatchBankLine,onUnmatchBankLine,onAssignBankStatement,
  paymentAccounts = [{code:"1920",name:"Bankinnskudd"},{code:"1900",name:"Kontanter"}],
  demo = true,
  onNavigate,
  onBack,
  onCreateVoucher,
  onCreateInvoice,
  onOpenTransaction,
  onOpenExternal,
  onOpenAction,
  onToggleEvent,
  } = props;
  const [chosenLanguage, setChosenLanguage] = useState(defaultLanguage);
  const selectedLanguage = language ?? chosenLanguage;
  const L = (no, en, vi) => selectedLanguage === "vi" ? vi : selectedLanguage === "en" ? en : no;
  const t = createTranslator(selectedLanguage);
  const [companyOverride, setCompanyOverride] = useState(null);
  const [localTheme, setLocalTheme] = useState(savedTheme || "standard");
  const currentTheme = savedTheme ?? localTheme;
  const [localIndustry, setLocalIndustry] = useState(companyDetails?.industry || savedIndustry || "restaurant");
  const currentIndustry = companyOverride?.industry ?? companyDetails?.industry ?? savedIndustry ?? localIndustry;
  const sidebar = useSidebarResize(savedSidebarWidth, onSidebarWidthChange);
  const [localAppearance, setLocalAppearance] = useState("light");
  const appearance = savedAppearance ?? localAppearance;
  const currentMode = resolvedTheme(appearance);
  const toggleAppearance = () => {
    const next = currentMode === "dark" ? "light" : "dark";
    setLocalAppearance(next);
    onAppearanceChange?.(next);
  };
  useEffect(() => {
    const mode = resolvedTheme(appearance);
    document.documentElement.dataset.mode = mode;
    document.documentElement.dataset.theme = currentTheme;
    document.documentElement.style.colorScheme = mode;
    document.documentElement.classList.toggle("dark", mode === "dark");
  }, [appearance, currentTheme]);
  // Follow-system er fjernet: en lagret "system"-verdi migreres én gang til
  // gjeldende systemmodus og lagres deretter som et eksplisitt lys/mørk-valg.
  useEffect(() => {
    if (savedAppearance !== "system") return;
    const migrated = window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
    setLocalAppearance(migrated);
    onAppearanceChange?.(migrated);
  }, [savedAppearance]);
  const numberLocale =
    locale ??
    {
      no: "nb-NO",
      en: "en-GB",
      vi: "vi-VN",
    }[selectedLanguage];
  const changeLanguage = (value) => {
    setChosenLanguage(value);
    onLanguageChange?.(value);
  };
  const languageSelect = (compact = false) => (
    <select
      aria-label={t("Ngôn ngữ:")}
      value={selectedLanguage}
      onChange={(event) => changeLanguage(event.target.value)}
      className={
        compact
          ? "select-compact min-w-0 rounded-md bg-transparent py-1 text-[13px] text-slate-500 outline-none focus:ring-2 focus:ring-blue-200"
          : inputClass
      }
    >
      {languageOptions.map((option) => (
        <option key={option.value} value={option.value}>
          {option.label}
        </option>
      ))}
    </select>
  );
  const [route, setRoute] = useState("overview");
  const [reportView, setReportView] = useState({ tab: "hub", year: currentYear });
  const [routeHistory, setRouteHistory] = useState([]);
  const [forwardHistory,setForwardHistory] = useState([]);
  const [sidebarCollapsed,setSidebarCollapsed] = useState(false);
  const [eventsCollapsed,setEventsCollapsed]=useState(false);
  const [selectedBankAccount,setSelectedBankAccount]=useState(null);
  // Round 9 (P1-B1): the bank tile also carries the bank's stable
  // id, so the workspace opens the exact bank the user clicked —
  // two banks sharing one GL code are no longer indistinguishable.
  const [selectedBankID,setSelectedBankID]=useState(null);
  const [showAllEvents,setShowAllEvents]=useState(false);
  const [expandedGroups, setExpandedGroups] = useState({});
  const [statusFilter, setStatusFilter] = useState("all");
  const [localContacts, setLocalContacts] = useState([]);
  const [attachmentQueue, setAttachmentQueue] = useState([]);
  const [editorFiles, setEditorFiles] = useState([]);
  const [previewFileId, setPreviewFileId] = useState(null);
  // FIX3-K: per-file view rotation for image previews (degrees, UI-only).
  // Keyed by id when the file has one, else by url/name (dialog attachment
  // objects do not always carry an id).
  const [previewRotations, setPreviewRotations] = useState({});
  const previewRotationKey = (file) => file.id ?? file.url ?? file.name;
  const previewRotationFor = (file) =>
    previewRotations[previewRotationKey(file)] ?? 0;
  const rotatePreviewFile = (file) =>
    setPreviewRotations((prev) => ({
      ...prev,
      [previewRotationKey(file)]:
        ((prev[previewRotationKey(file)] ?? 0) + 90) % 360,
    }));
  const [editor, setEditor] = useState({
    name: "",
    amount: "",
    reference: "",
    date: dateAfter(0),
    dueDate: dateAfter(14),
    dueDateManual: false,
    description: "",
    account: "4000",
    vat: 25,
    paid: false,
    paymentDate: dateAfter(0),
    paymentAccount: "1920",
    id: null,
  });
  const [invoiceTemplate, setInvoiceTemplate] = useState(1);
  const [invoiceLines, setInvoiceLines] = useState([
    {
      id: "line-initial",
      description: "",
      quantity: "1",
      unitPrice: "",
      discountPercent: "0",
      account: "3000",
      vatRate: companyVATRegistered ? 25 : 0,
    },
  ]);
  const [pdfLanguage, setPdfLanguage] = useState("no");
  const [pdfBusy, setPdfBusy] = useState(false);
  const issueAttempt = useRef(null);
  const issuedSnapshot = useRef(null);
  const [lastDelivery,setLastDelivery]=useState(null);
  const invoiceSummary = invoiceTotals(invoiceLines);
  const [purchaseLines, setPurchaseLines] = useState([
    {
      id: "pline-1",
      description: "",
      account: "4000",
      vatRate: companyVATRegistered ? 25 : 0,
      amount: "",
    },
  ]);
  const [purchaseGrossMode, setPurchaseGrossMode] = useState(true);
  const [purchasePaymentMethod, setPurchasePaymentMethod] = useState("unpaid");
  const [purchasePostingBusy, setPurchasePostingBusy] = useState(false);
  const [paymentAmount, setPaymentAmount] = useState("");
  const [paymentDate, setPaymentDate] = useState(dateAfter(0));
  const [paymentAccount, setPaymentAccount] = useState("1920");
  const [paymentReference, setPaymentReference] = useState("");
  const [paymentBusy, setPaymentBusy] = useState(false);
  const [claimReverseDate, setClaimReverseDate] = useState(dateAfter(0));
  const [manualPaymentAllocation, setManualPaymentAllocation] = useState(null);
  const purchaseSummary = useMemo(() => {
    let totalNetOre = 0;
    let totalVatOre = 0;
    let totalGrossOre = 0;
    const lines = purchaseLines.map((line) => {
      const val = parseFloat(String(line.amount || "0").replace(",", ".")) || 0;
      const vatRate = Number(line.vatRate ?? 0);
      let netOre = 0;
      let vatOre = 0;
      let grossOre = 0;
      if (purchaseGrossMode) {
        grossOre = Math.round(val * 100);
        netOre = Math.round(grossOre / (1 + vatRate / 100));
        vatOre = grossOre - netOre;
      } else {
        netOre = Math.round(val * 100);
        vatOre = Math.round((netOre * vatRate) / 100);
        grossOre = netOre + vatOre;
      }
      totalNetOre += netOre;
      totalVatOre += vatOre;
      totalGrossOre += grossOre;
      return {
        ...line,
        netOre,
        vatOre,
        grossOre,
      };
    });
    return {
      lines,
      totalNetOre,
      totalVatOre,
      totalGrossOre,
    };
  }, [purchaseLines, purchaseGrossMode]);
  const currentVATPeriod = vatPeriods.find(period=>period.startDate<=dateAfter(0)&&period.endDate>=dateAfter(0)) ?? vatPeriods.filter(period=>period.endDate<=dateAfter(0)).slice().sort((a,b)=>a.endDate.localeCompare(b.endDate)).at(-1) ?? vatPeriods[0];
  // Round 8B addendum: the Overview "Bank reconciliation" tiles are
  // derived below, after configuredBankAccounts — the card lists
  // configured bank accounts only, never GL payment accounts. (The
  // previous fallback turned chart templates and cash into tiles.)
  const objectURLs = useRef(new Set());
  const [query, setQuery] = useState("");
  const [mobileNavOpen, setMobileNavOpen] = useState(false);
  const [mobileSearchOpen, setMobileSearchOpen] = useState(false);
  const [hoveredMonth, setHoveredMonth] = useState(null);
  const [dialog, setDialog] = useState(null);
  const [dialogDirty, setDialogDirty] = useState(false);
  const [confirmDiscardDialog, setConfirmDiscardDialog] = useState(false);
  const dialogTriggerRef = useRef(null);
  const discardDialogRef = useRef(null);
  const returningToParentRef = useRef(false);
  const closeTopDialog = (force = false) => {
    if (!force && dialogDirty && dialog?.parentDialog) {
      setConfirmDiscardDialog(true);
      return;
    }
    returningToParentRef.current = Boolean(dialog?.parentDialog);
    setConfirmDiscardDialog(false);
    setDialogDirty(false);
    setDialog(current => current?.parentDialog ?? null);
  };
  const dialogCloseRef = useRef(closeTopDialog);
  dialogCloseRef.current = closeTopDialog;
  const discardConfirmationRef = useRef(confirmDiscardDialog);
  discardConfirmationRef.current = confirmDiscardDialog;
  const [dialogSize, setDialogSize] = useState("normal");
  // FIX3-J: bulk-delete selection for the documents-to-process queue.
  // Pure UI state, kept per queue kind so the Salg and Kjøp selections
  // never interfere; it never touches the queue data itself.
  const [inboxSelection, setInboxSelection] = useState({
    sale: new Set(),
    purchase: new Set(),
  });
  const [inboxBulkBusy, setInboxBulkBusy] = useState(false);
  const [dialogOffset, setDialogOffset] = useState({ x: 0, y: 0 });
  const [dialogCustomSize, setDialogCustomSize] = useState({ width: null, height: null });
  const [reportTargetAccount, setReportTargetAccount] = useState("");
  const [drafts, setDrafts] = useState([]);
  const [eventOverrides, setEventOverrides] = useState({});
  const [toast, setToastRaw] = useState("");
  const [toastKind, setToastKind] = useState("success");
  // FIX2-E (K1-F22): the toast states its kind — an error message never
  // wears the success icon.
  const setToast = (text, kind = "success") => {
    setToastRaw(text);
    setToastKind(kind);
  };
  const [selectedSupplier, setSelectedSupplier] = useState(null);
  const [selectedPurchase, setSelectedPurchase] = useState(null);
  const [selectedBookkeeping, setSelectedBookkeeping] = useState(null);
  const [widePdfPanel, setWidePdfPanel] = useState(false);
  const [showDocPreview, setShowDocPreview] = useState(false);
  const [selectedDocFileIndex, setSelectedDocFileIndex] = useState(0);
  const [showPaymentForm, setShowPaymentForm] = useState(false);
  const [showPostingsDetail, setShowPostingsDetail] = useState(false);
  const [reversingPaymentId, setReversingPaymentId] = useState(null);
  const [confirmCancelPurchase, setConfirmCancelPurchase] = useState(false);
  const [cancelPurchaseReason, setCancelPurchaseReason] = useState("");
  const [cancelPurchaseBusy, setCancelPurchaseBusy] = useState(false);

  const defaultPaymentAccountCode = useMemo(() => {
    const preferred = ["1920", "1900", "1930", "1905", "1925", "1926", "1950", "1980"];
    for (const code of preferred) {
      if (paymentAccounts.some((a) => String(a.code) === code)) return code;
    }
    return paymentAccounts[0]?.code || "1920";
  }, [paymentAccounts]);

  // FIX3-C (F26): the size preference belongs to the ACTIVE (top) dialog's
  // own type — never the parent's. A child dialog (e.g. the link-existing
  // form opened from an invoice dialog) must neither read nor overwrite the
  // parent dialog's remembered size. The effective-size bump (pdf /
  // account-guide / doc-preview render at least "wide") stays display-only
  // and is never persisted.
  const activeDialogType = dialog?.type;
  useEffect(() => {
    setDialogSize(readRememberedDialogSize(activeDialogType));
    setDialogOffset({ x: 0, y: 0 });
    setDialogCustomSize({ width: null, height: null });
    setShowDocPreview(false);
    setSelectedDocFileIndex(0);
    setShowPaymentForm(false);
    setShowPostingsDetail(false);
    setReversingPaymentId(null);
    setConfirmCancelPurchase(false);
    setCancelPurchaseReason("");
  }, [activeDialogType, dialog?.data?.id]);

  const startDialogDrag = (e) => {
    if (e.target.closest("button, input, select, a")) return;
    e.preventDefault();
    const startX = e.clientX - dialogOffset.x;
    const startY = e.clientY - dialogOffset.y;
    const onMove = (moveEvent) => {
      setDialogOffset({
        x: moveEvent.clientX - startX,
        y: moveEvent.clientY - startY,
      });
    };
    const onUp = () => {
      window.removeEventListener("mousemove", onMove);
      window.removeEventListener("mouseup", onUp);
    };
    window.addEventListener("mousemove", onMove);
    window.addEventListener("mouseup", onUp);
  };

  const startDialogResize = (e, direction = "both") => {
    e.preventDefault();
    e.stopPropagation();
    const rect = dialogRef.current?.getBoundingClientRect();
    const startWidth = rect ? rect.width : 768;
    const startHeight = rect ? rect.height : 560;
    const startX = e.clientX;
    const startY = e.clientY;
    const onMove = (moveEvent) => {
      const nextWidth =
        direction === "vertical"
          ? dialogCustomSize.width || startWidth
          : Math.max(420, Math.min(window.innerWidth - 24, startWidth + (moveEvent.clientX - startX) * 2));
      const nextHeight =
        direction === "horizontal"
          ? dialogCustomSize.height || startHeight
          : Math.max(320, Math.min(window.innerHeight - 20, startHeight + (moveEvent.clientY - startY)));
      setDialogCustomSize({ width: nextWidth, height: nextHeight });
    };
    const onUp = () => {
      window.removeEventListener("mousemove", onMove);
      window.removeEventListener("mouseup", onUp);
    };
    window.addEventListener("mousemove", onMove);
    window.addEventListener("mouseup", onUp);
  };

  useEffect(() => {
    const handleOpenAccountGuide = (event) => {
      const kind = event?.detail?.kind || "all";
      // No forced size: the dialog-change effect applies the remembered
      // size for this dialog type, and the shell's effective-size bump
      // still opens the guide at least "wide" on first use.
      setDialog({
        type: "account-guide-modal",
        title: "Kontoplan & veiledning – basert på norsk kontoplanstruktur",
        kind,
      });
    };
    window.addEventListener("open-account-guide", handleOpenAccountGuide);
    return () => window.removeEventListener("open-account-guide", handleOpenAccountGuide);
  }, []);

  const configuredBankAccounts = useMemo(() => {
    if (companyOverride?.bankAccounts) return companyOverride.bankAccounts;
    if (companyDetails?.bankAccounts && companyDetails.bankAccounts.length > 0) return companyDetails.bankAccounts;
    if (companyDetails?.bankAccount) {
      return [{
        id: "primary",
        type: "vanlig",
        name: "Driftskonto",
        accountNumber: companyDetails.bankAccount,
        accountCode: "1920",
        isDefault: true,
      }];
    }
    return [];
  }, [companyOverride, companyDetails]);

  // Round 8B addendum (bankavstemming): tiles for the Overview card
  // come from the snapshot's configured-bank rows (built in Swift
  // from Company.effectiveBankAccounts). Banks the user explicitly
  // hid from reconciliation in the company settings are excluded by
  // their stable bank id. `displayedBankAccounts` is the full tile
  // list (the "View all" count); the card itself shows the first 3.
  const displayedBankAccounts = buildBankReconciliationTiles(
    bankAccounts,
    configuredBankAccounts.filter((account) => account.hideFromReconciliation).map((account) => account.id),
  );
  const dashboardBankAccounts = displayedBankAccounts.slice(0, 3);

  const formatBankAcctNum = (raw) => {
    const digits = String(raw || "").replace(/\D+/g, "");
    if (digits.length === 11) {
      return `${digits.slice(0, 4)}.${digits.slice(4, 6)}.${digits.slice(6)}`;
    }
    return String(raw || "").trim();
  };

  const resolveBankNumberForCode = (code) => {
    const strCode = String(code || "");
    const matchedBank =
      configuredBankAccounts.find((b) => String(b.accountCode) === strCode) ||
      (strCode.startsWith("1920")
        ? configuredBankAccounts.find((b) => b.isDefault) || configuredBankAccounts[0]
        : null);
    if (matchedBank?.accountNumber) {
      return formatBankAcctNum(matchedBank.accountNumber);
    }
    if (strCode.startsWith("1920") && (companyOverride?.bankAccount || companyDetails?.bankAccount)) {
      return formatBankAcctNum(companyOverride?.bankAccount || companyDetails?.bankAccount);
    }
    const payAcc = (paymentAccounts || []).find((a) => String(a.code) === strCode);
    const digitMatch = String(payAcc?.name || "").match(/\b(\d[\d.\s]{9,13}\d)\b/);
    if (digitMatch) return formatBankAcctNum(digitMatch[1]);
    return "";
  };

  const formatPaymentAccountOption = (accOrCode, includeCode = true) => {
    const code = typeof accOrCode === "object" ? String(accOrCode?.code || "") : String(accOrCode || "");
    const payAcc = typeof accOrCode === "object" ? accOrCode : (paymentAccounts || []).find((a) => String(a.code) === code);
    const rawName = t(payAcc?.name || "Bankinnskudd");
    const cleanName = String(rawName).replace(/^\d{4}\s*[-·:]\s*/, "");
    const bankNum = resolveBankNumberForCode(code);
    const hasNumAlready = bankNum && cleanName.includes(bankNum);
    const labelWithBank = bankNum && !hasNumAlready ? `${cleanName} (${bankNum})` : cleanName;
    return includeCode ? `${code} · ${labelWithBank}` : labelWithBank;
  };

  const handleSaveBankAccount = async (newAccount) => {
    let updated = [...configuredBankAccounts];
    if (newAccount.isDefault) {
      updated = updated.map((a) => ({ ...a, isDefault: false }));
    }
    const fullAccount = {
      // Round 9 (P1-B1): new bank rows get a real UUID — the
      // Round 8B editor minted "account-<timestamp>-<random>"
      // strings that the bridge could not parse as UUIDs, so the
      // saved bank silently received a different random identity
      // than the one the UI had shown.
      id: newAccount.id || (globalThis.crypto?.randomUUID ? globalThis.crypto.randomUUID() : `account-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`),
      type: newAccount.type || "vanlig",
      subService: newAccount.subService || "",
      provider: (newAccount.provider || "").trim(),
      name: (newAccount.name || "").trim(),
      accountNumber: (newAccount.accountNumber || "").trim(),
      emailUsername: (newAccount.emailUsername || "").trim(),
      hideFromReconciliation: Boolean(newAccount.hideFromReconciliation),
      accountCode: newAccount.autoMapAccount ? "" : (newAccount.accountCode || resolveSuggestedKontokode(newAccount.type, newAccount.subService)),
      autoMapAccount: Boolean(newAccount.autoMapAccount),
      iban: (newAccount.iban || "").trim(),
      bic: (newAccount.bic || "").trim(),
      isDefault: Boolean(newAccount.isDefault) || updated.length === 0,
    };

    const existingIdx = updated.findIndex((a) => a.id === fullAccount.id);
    if (existingIdx >= 0) {
      updated[existingIdx] = fullAccount;
    } else {
      updated.push(fullAccount);
    }

    const defAcc = updated.find((a) => a.isDefault) || updated[0];
    const savedCompany = {
      ...companyDetails,
      ...companyOverride,
      bankAccounts: updated,
      bankAccount: defAcc ? defAcc.accountNumber : (companyDetails.bankAccount || ""),
    };

    let authoritativeCompany;
    if (onSaveCompany) {
      try {
        authoritativeCompany = await onSaveCompany(savedCompany);
      } catch (err) {
        setToast(err.message, "error");
        return;
      }
    }
    // The bridge assigns ledger codes atomically. Never cache the submitted
    // placeholder as if it were the saved company.
    if (authoritativeCompany && Array.isArray(authoritativeCompany.bankAccounts)) {
      setCompanyOverride({ ...savedCompany, ...authoritativeCompany });
    } else if (!onSaveCompany && !newAccount.autoMapAccount) {
      setCompanyOverride(savedCompany);
    } else {
      setCompanyOverride(null);
    }
    setToast(newAccount.id ? t("Đã cập nhật phương thức thanh toán.") : t("Đã thêm tài khoản ngân hàng."));
    setDialog(null);
  };

  const handleDeleteBankAccount = async (id) => {
    let updated = configuredBankAccounts.filter((a) => a.id !== id);
    if (updated.length > 0 && !updated.some((a) => a.isDefault)) {
      updated[0].isDefault = true;
    }
    const defAcc = updated.find((a) => a.isDefault) || updated[0];
    const savedCompany = {
      ...companyDetails,
      ...companyOverride,
      bankAccounts: updated,
      bankAccount: defAcc ? defAcc.accountNumber : "",
    };
    if (onSaveCompany) {
      try {
        await onSaveCompany(savedCompany);
      } catch (err) {
        setToast(err.message, "error");
        return;
      }
    }
    setCompanyOverride(savedCompany);
    setToast(t("Đã xóa tài khoản ngân hàng."));
  };

  const handleSetDefaultBankAccount = async (id) => {
    const updated = configuredBankAccounts.map((a) => ({
      ...a,
      isDefault: a.id === id,
    }));
    const defAcc = updated.find((a) => a.id === id);
    const savedCompany = {
      ...companyDetails,
      ...companyOverride,
      bankAccounts: updated,
      bankAccount: defAcc ? defAcc.accountNumber : (companyDetails.bankAccount || ""),
    };
    if (onSaveCompany) {
      try {
        await onSaveCompany(savedCompany);
      } catch (err) {
        setToast(err.message, "error");
        return;
      }
    }
    setCompanyOverride(savedCompany);
    setToast(t("Đã đặt làm tài khoản mặc định."));
  };

  const allAvailableAccounts = useMemo(() => {
    const map = new Map();
    coreDefaultAccounts.forEach((acc) => map.set(acc.code, acc));
    (paymentAccounts || []).forEach((acc) => {
      const standard = map.get(acc.code);
      map.set(acc.code, {
        ...standard,
        ...acc,
        name_no: acc.name || standard?.name_no,
      });
    });
    (accounts || []).forEach((acc) => {
      const standard = map.get(acc.code);
      const defaultVAT = (acc.defaultVAT !== undefined && acc.defaultVAT > 0)
        ? acc.defaultVAT
        : (standard?.defaultVAT ?? acc.defaultVAT ?? 0);
      map.set(acc.code, {
        ...standard,
        ...acc,
        defaultVAT,
      });
    });
    return Array.from(map.values()).sort((a, b) => a.code.localeCompare(b.code, undefined, { numeric: true }));
  }, [accounts, paymentAccounts]);
  const editorBuffers=useRef(new Map(editingSessions.map(session=>[String(session.id).toLowerCase(),session])));
  const activeEditors=useRef(Object.fromEntries(editingSessions.map(session=>[session.kind,String(session.id).toLowerCase()])));
  const pausedEditors=useRef(new Set());
  const editorSaveTimer=useRef(null);
  const [autosaveStatus,setAutosaveStatus]=useState('');
  const currentEditorSession=()=>{
    if(!['invoice-new','purchase-new'].includes(route)||!editor.id||pausedEditors.current.has(String(editor.id).toLowerCase()))return null;
    const {paymentQRCode,files,lines,...fields}=editor;
    const hasName = Boolean(editor.name && editor.name.trim());
    const hasRef = Boolean(editor.reference && editor.reference.trim());
    const hasDesc = Boolean(editor.description && editor.description.trim());
    const hasAmount = Number(editor.amount) > 0;
    const hasFiles = editorFiles.length > 0;
    const hasLines = (route === "invoice-new" ? invoiceLines : purchaseLines).some(l => (l.description && l.description.trim()) || Number(l.amount || l.unitPrice) > 0);
    const meaningful = hasName || hasRef || hasDesc || hasAmount || hasFiles || hasLines || Boolean(paymentQRCode?.name);
    if(!meaningful)return null;
    return {id:editor.id,kind:route==='invoice-new'?'sale':'purchase',fields:{editor:fields,lines:route==='invoice-new'?invoiceLines:purchaseLines,purchaseGrossMode,purchasePaymentMethod,template:invoiceTemplate,pdfLanguage,previewAmount:route==='invoice-new'&&Number.isFinite(invoiceSummary.grossOre)?invoiceSummary.grossOre/100:Number.isFinite(purchaseSummary.totalGrossOre)?purchaseSummary.totalGrossOre/100:Number(editor.amount)||0},files:editorFiles,paymentQRCode};
  };
  const rememberEditor=()=>{
    const session=currentEditorSession();if(!session)return null;
    const key=String(session.id).toLowerCase();editorBuffers.current.set(key,session);activeEditors.current[session.kind]=key;return session;
  };
  const persistEditor=async session=>{
    if(!session)return;
    if(onSaveEditorSession){setAutosaveStatus('saving');try{await onSaveEditorSession(session);setAutosaveStatus('saved');}catch(error){setAutosaveStatus('error');setToast(error.message, "error");return false;}}
  };
  const flushEditor=()=>{clearTimeout(editorSaveTimer.current);const session=rememberEditor();return persistEditor(session);};
  const pauseEditor=()=>{clearTimeout(editorSaveTimer.current);pausedEditors.current.add(String(editor.id).toLowerCase());};
  const forgetEditor=()=>{const key=String(editor.id).toLowerCase();pauseEditor();editorBuffers.current.delete(key);for(const kind of ['sale','purchase'])if(activeEditors.current[kind]===key)delete activeEditors.current[kind];setAutosaveStatus('');};
  useEffect(()=>{
    const session=rememberEditor();if(!session)return;
    editorSaveTimer.current=setTimeout(()=>{persistEditor(session);},500);
    return()=>clearTimeout(editorSaveTimer.current);
  },[route,editor,invoiceLines,invoiceTemplate,pdfLanguage,editorFiles]);
  const openNativeSafely=async(section,period)=>{if(await flushEditor()!==false)onOpenNative?.(section,period);};
  const dialogRef = useRef(null);
  const searchRef = useRef(null);
  const bodyRef = useRef(null);
  const gradientId = `profit-${useId().replace(/:/g, "")}`;
  const displayCompany = companyOverride?.name ?? companyName;
  const displayOrgNumber = companyOverride?.orgNumber ?? orgNumber;
  const initials =
    displayCompany
      .split(/\s+/)
      .filter((part) => !/^(AS|ASA|ENK)$/i.test(part))
      .slice(0, 2)
      .map((part) => part[0])
      .join("")
      .toUpperCase() || "CO";
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  const money = (amount, decimals = 0) => formatMoney(amount, numberLocale, currency, decimals);
  const dateLabel = (
    date,
    options = {
      day: "numeric",
      month: "short",
    },
  ) =>
    new Intl.DateTimeFormat(numberLocale, options).format(
      new Date(`${date}T12:00:00`),
    );
  const percent = (value) =>
    `${value >= 0 ? "+" : ""}${new Intl.NumberFormat(numberLocale, {
      maximumFractionDigits: 1,
    }).format(value)}%`;
  const matchesQuery = (item) =>
    `${item.name ?? ""} ${item.reference ?? ""} ${item.amount ?? ""}`
      .toLocaleLowerCase()
      .includes(query.trim().toLocaleLowerCase());
  const allTransactions = useMemo(
    () =>
      [...drafts, ...transactions].sort((a, b) => {
        const dateA = String(a.date || a.invoiceDate || "");
        const dateB = String(b.date || b.invoiceDate || "");
        if (dateA !== dateB) return dateB.localeCompare(dateA);
        const numA = Number(a.number) || 0;
        const numB = Number(b.number) || 0;
        if (numA !== numB) return numB - numA;
        return 0;
      }),
    [drafts, transactions],
  );
  const recentDocuments = useMemo(() => selectRecentDocuments(allTransactions, currentYear, query), [allTransactions, currentYear, query]);
  const receivables = pendingActions.filter(
    (action) => action.type === "receivable",
  );
  const payables = pendingActions.filter((action) => action.type === "payable");
  const actionCounts=workspaceCounts(allTransactions,pendingActions,inboxFiles??attachmentQueue);
  const counters={purchases:actionCounts.purchases.total,sales:actionCounts.sales.total,'purchase-inbox':actionCounts.purchases.inbox,'sales-inbox':actionCounts.sales.inbox,'purchase-open':actionCounts.purchases.unpaid,'sales-open':actionCounts.sales.unpaid,'purchase-drafts':actionCounts.purchases.drafts,'sales-drafts':actionCounts.sales.drafts};
  const isCompleted = (event) =>
    eventOverrides[event.id] ?? Boolean(event.completed);
  const events = [...upcomingEvents]
    .filter(
      (event) =>
        !(isCompleted(event) && new Date(`${event.date}T23:59:59`) < today),
    )
    .sort((a, b) => a.date.localeCompare(b.date));
  const displayMonthlyData = monthlyData.map((month, index) => ({
    ...month,
    label:
      monthlyData === mockMonthlyData
        ? new Intl.DateTimeFormat(numberLocale, {
            month: "short",
          }).format(new Date(currentYear, index, 1))
        : month.label,
  }));
  const chartPoints = useMemo(() => {
    const low = Math.min(0, ...monthlyData.map((month) => month.value));
    const high = Math.max(1, ...monthlyData.map((month) => month.value));
    return displayMonthlyData.map((month, index) => ({
      ...month,
      x:
        monthlyData.length === 1
          ? 500
          : 20 + (index / (monthlyData.length - 1)) * 960,
      y: 200 - ((month.value - low) / (high - low)) * 155,
    }));
  }, [monthlyData, numberLocale, currentYear]);
  const chartLine = smoothPath(chartPoints);
  const chartArea = chartPoints.length
    ? `${chartLine} L ${chartPoints.at(-1).x},220 L ${chartPoints[0].x},220 Z`
    : "";
  const activeMonth = chartPoints[hoveredMonth];
  const isReportRoute = Object.hasOwn(reportRouteToTab, route);
  const activeSection = isReportRoute ? "reports" :
    allNavItems.find(
      (item) =>
        item.id === route || item.children?.some((child) => child.id === route),
    )?.id ?? (route === "contact-new" ? "contacts" : route);
  const activeSidebarRoute = isReportRoute ? "reports" : route;
  const activeTitle = isReportRoute
    ? (reportTabTitles[reportView.tab] ?? routeLabels[route] ?? t("Báo cáo"))
    : (routeLabels[route] ?? t("Tổng quan"));
  const isInvoiceEditor = route === "invoice-new";
  const editingDocument = route === "purchase-new" || isInvoiceEditor;
  const previewFile =
    editorFiles.find((file) => file.id === previewFileId) ?? editorFiles[0];
  const accountOptions = accounts.filter(
    (account) => account.kind === (isInvoiceEditor ? "income" : "expense"),
  );
  const netAmount = Number(editor.amount || 0) / (1 + Number(editor.vat) / 100);
  const duplicateDocument = !isInvoiceEditor && (duplicateDocuments ?? allTransactions).find(item=>
    item.id !== editor.id && editor.reference.trim() && item.reference?.trim().toLowerCase() === editor.reference.trim().toLowerCase() && item.name.trim().toLowerCase() === editor.name.trim().toLowerCase());
  useEffect(
    () => () => {
      objectURLs.current.forEach((url) => URL.revokeObjectURL(url));
    },
    [],
  );
  useEffect(() => {
    if (!toast) return undefined;
    const timeout = setTimeout(() => setToast(""), 4000);
    return () => clearTimeout(timeout);
  }, [toast]);
  useEffect(() => {
    if (!dialog && !mobileNavOpen && !mobileSearchOpen) return undefined;
    const previousFocus = document.activeElement;
    const frame = requestAnimationFrame(() => {
      const scope = discardConfirmationRef.current ? discardDialogRef.current : dialog
        ? dialogRef.current
        : mobileSearchOpen
          ? searchRef.current
          : document.getElementById("dashboard-navigation");
      if (returningToParentRef.current && dialogTriggerRef.current?.isConnected) {
        dialogTriggerRef.current.focus();
        returningToParentRef.current = false;
        dialogTriggerRef.current = null;
        return;
      }
      (
        scope?.querySelector("input") ||
        scope?.querySelector('button, select, [tabindex="0"]')
      )?.focus();
    });
    const onKeyDown = (event) => {
      if (event.key === "Escape") {
        if (discardConfirmationRef.current) setConfirmDiscardDialog(false);
        else dialogCloseRef.current();
        setMobileNavOpen(false);
        setMobileSearchOpen(false);
      }
      const scope = discardConfirmationRef.current ? discardDialogRef.current : dialog
        ? dialogRef.current
        : mobileNavOpen
          ? document.getElementById("dashboard-navigation")
          : null;
      if (event.key !== "Tab" || !scope) return;
      const elements = [...scope.querySelectorAll(
        'button:not(:disabled), input:not(:disabled):not([type="hidden"]), select:not(:disabled), textarea:not(:disabled), a[href], [tabindex="0"]',
      )].filter(element => element.getClientRects().length > 0 && !element.closest('[inert], [aria-hidden="true"]'));
      if (!elements.length) return;
      const index = elements.indexOf(document.activeElement);
      const next = index < 0 ? (event.shiftKey ? elements.length - 1 : 0)
        : (index + (event.shiftKey ? -1 : 1) + elements.length) % elements.length;
      event.preventDefault();
      elements[next].focus();
    };
    document.addEventListener("keydown", onKeyDown);
    return () => {
      cancelAnimationFrame(frame);
      document.removeEventListener("keydown", onKeyDown);
      if (previousFocus instanceof HTMLElement && previousFocus.isConnected)
        previousFocus.focus();
    };
  }, [dialog?.type, mobileNavOpen, mobileSearchOpen]);
  useEffect(() => {
    const desktopNav = window.matchMedia("(min-width: 1024px)");
    const desktopSearch = window.matchMedia("(min-width: 1280px)");
    const closeDesktopOverlays = () => {
      if (desktopNav.matches) setMobileNavOpen(false);
      if (desktopSearch.matches) setMobileSearchOpen(false);
    };
    desktopNav.addEventListener("change", closeDesktopOverlays);
    desktopSearch.addEventListener("change", closeDesktopOverlays);
    return () => {
      desktopNav.removeEventListener("change", closeDesktopOverlays);
      desktopSearch.removeEventListener("change", closeDesktopOverlays);
    };
  }, []);
  useEffect(() => {
    if (!mobileSearchOpen) return undefined;
    const closeOnOutside = (event) => {
      if (
        !searchRef.current?.contains(event.target) &&
        !event.target.closest("[data-search-toggle]")
      )
        setMobileSearchOpen(false);
    };
    document.addEventListener("pointerdown", closeOnOutside);
    return () => document.removeEventListener("pointerdown", closeOnOutside);
  }, [mobileSearchOpen]);
  const navigate = (nextRoute) => {
    if (Object.hasOwn(reportRouteToTab, nextRoute)) {
      setReportView((view) => ({ ...view, tab: reportRouteToTab[nextRoute] }));
    }
    flushEditor();
    setMobileNavOpen(false);
    setMobileSearchOpen(false);
    setDialog(null);
    setQuery("");
    setStatusFilter("all");
    setForwardHistory([]);
    if (nextRoute !== route) setRouteHistory((history) => [...history, route]);
    setRoute(nextRoute);
    const parent = allNavItems.find(
      (item) =>
        item.id === nextRoute ||
        item.children?.some((child) => child.id === nextRoute),
    );
    if (parent?.children)
      setExpandedGroups((groups) => ({
        ...groups,
        [parent.id]: true,
      }));
    bodyRef.current?.scrollTo({
      top: 0,
    });
    onNavigate?.(nextRoute);
  };
  const restoreEditorRoute=nextRoute=>{
    const kind=nextRoute==='invoice-new'?'sale':nextRoute==='purchase-new'?'purchase':null;
    const session=kind&&editorBuffers.current.get(activeEditors.current[kind]);
    if(session){
      setEditor({...session.fields.editor,id:session.id,paymentQRCode:session.paymentQRCode});
      if(kind==='invoice'||nextRoute==='invoice-new'){
        setInvoiceLines(session.fields.lines);setInvoiceTemplate(session.fields.template);setPdfLanguage(session.fields.pdfLanguage);
      } else {
        setPurchaseLines(session.fields.lines || []);
        if(session.fields.purchaseGrossMode !== undefined) setPurchaseGrossMode(session.fields.purchaseGrossMode);
        if(session.fields.purchasePaymentMethod) setPurchasePaymentMethod(session.fields.purchasePaymentMethod);
      }
      setEditorFiles(session.files);
    }
  };
  const goBack = () => {
    flushEditor();
    if (onBack) {
      onBack();
      return;
    }
    if (!routeHistory.length) return;
    setForwardHistory(history=>[...history,route]);
    const previous = routeHistory.at(-1);
    setRouteHistory((history) => history.slice(0, -1));
    restoreEditorRoute(previous);setRoute(previous);
    setQuery("");
    setStatusFilter("all");
    bodyRef.current?.scrollTo({
      top: 0,
    });
  };
  const goForward=()=>{if(!forwardHistory.length)return;flushEditor();setRouteHistory(history=>[...history,route]);restoreEditorRoute(forwardHistory.at(-1));setRoute(forwardHistory.at(-1));setForwardHistory(history=>history.slice(0,-1));setQuery("");setStatusFilter("all");bodyRef.current?.scrollTo({top:0});};
  const createDocument = (kind, existing, files = []) => {
    flushEditor();
    const sessionKind=kind==='invoice'?'sale':'purchase';
    const resume=editorBuffers.current.get(existing ? String(existing.id).toLowerCase() : files.length ? null : activeEditors.current[sessionKind]);
    if(resume){
      pausedEditors.current.delete(String(resume.id).toLowerCase());
      setEditor({...resume.fields.editor,id:resume.id,paymentQRCode:resume.paymentQRCode});
      if(kind==='invoice'){
        setInvoiceLines(resume.fields.lines);setInvoiceTemplate(resume.fields.template);setPdfLanguage(resume.fields.pdfLanguage);
      } else {
        setPurchaseLines(resume.fields.lines || []);
        if(resume.fields.purchaseGrossMode !== undefined) setPurchaseGrossMode(resume.fields.purchaseGrossMode);
        if(resume.fields.purchasePaymentMethod) setPurchasePaymentMethod(resume.fields.purchasePaymentMethod);
      }
      setEditorFiles(resume.files);setPreviewFileId(null);setAutosaveStatus(onSaveEditorSession?'saved':'');
      navigate(kind==='invoice'?'invoice-new':'purchase-new');return;
    }
    if(existing)pausedEditors.current.delete(String(existing.id).toLowerCase());
    setAutosaveStatus('');
    const callback = kind === "invoice" ? onCreateInvoice : onCreateVoucher;
    if (callback && !existing) {
      callback();
      return;
    }
    const account = accounts.find(
      (item) => item.kind === (kind === "invoice" ? "income" : "expense"),
    );
    setEditor({
      name: "",
      amount: "",
      reference: "",
      description: "",
      date: dateAfter(0),
      dueDate: dateAfter(14),
      dueDateManual: false,
      paid: false,
      paymentDate: dateAfter(0),
      paymentAccount: defaultPaymentAccountCode,
      account: account?.code ?? "",
      vat: companyVATRegistered ? (account?.defaultVAT ?? 0) : 0,
      id: crypto.randomUUID(),
      existing: Boolean(existing),
      customerPostalCode: "",
      customerCity: "",
      customerAddress: "",
      customerOrgNumber: "",
      customerEmail: "",
      note: "",
      paymentQRCode: null,
      ...existing,
    });
    const revenueAccount = accounts.find((item) => item.kind === "income");
    setInvoiceLines(
      existing?.lines ?? [
        {
          id: crypto.randomUUID(),
          description: existing?.description ?? "",
          quantity: "1",
          unitPrice: existing
            ? String(existing.amount / (1 + Number(existing.vat ?? 0) / 100))
            : "",
          discountPercent: "0",
          account: revenueAccount?.code ?? "",
          vatRate: companyVATRegistered ? (revenueAccount?.defaultVAT ?? 0) : 0,
        },
      ],
    );
    setInvoiceTemplate(existing?.pdfTemplate ?? existing?.template ?? 1);
    setPdfLanguage(
      existing?.pdfLanguage ?? (selectedLanguage === "en" ? "en" : "no"),
    );
    const expenseAccount = accounts.find((item) => item.kind === "expense");
    setPurchaseLines(
      existing?.lines?.length
        ? existing.lines.map((line) => ({
            id: line.id || crypto.randomUUID(),
            description: line.description || "",
            account: line.account || line.expenseAccount || expenseAccount?.code || "4000",
            vatRate: Number(line.vatRate ?? line.vat ?? (companyVATRegistered ? 25 : 0)),
            amount: line.amount != null ? String(line.amount) : line.grossAmount != null ? String(line.grossAmount) : "",
          }))
        : [
            {
              id: crypto.randomUUID(),
              description: existing?.description ?? "",
              account: existing?.account ?? expenseAccount?.code ?? "4000",
              vatRate: companyVATRegistered ? (existing?.vat ?? expenseAccount?.defaultVAT ?? 25) : 0,
              amount: existing?.amount ? String(existing.amount) : "",
            },
          ]
    );
    setPurchaseGrossMode(true);
    setPurchasePaymentMethod(
      existing?.paid
        ? "bank"
        : (existing?.paymentMethod || "unpaid")
    );
    issueAttempt.current = crypto.randomUUID();
    issuedSnapshot.current = null;
    setEditorFiles(existing?.files ?? files);
    setPreviewFileId(null);
    navigate(kind === "invoice" ? "invoice-new" : "purchase-new");
  };
  const collectFiles = (files, toQueue = false) => {
    const supported = [...files].filter(
      (file) =>
        file.type === "application/pdf" || file.type.startsWith("image/"),
    );
    const imported = supported.map((file) => {
      const url = URL.createObjectURL(file);
      objectURLs.current.add(url);
      return {
        id: `file-${crypto.randomUUID()}`,
        name: file.name,
        size: file.size,
        type: file.type,
        file,
        url,
      };
    });
    if (toQueue) {
      const kind=route.startsWith("sales")?"sale":"purchase";
      if(onEnqueueFiles){onEnqueueFiles(imported,kind).catch(error=>setToast(error.message, "error"));}
      else setAttachmentQueue(previous=>[...previous,...imported.map(file=>({...file,kind}))]);
    }
    else setEditorFiles((previous) => [...previous, ...imported]);
    if (supported.length !== files.length)
      setToast("Chỉ nhận PDF và ảnh. Các tệp phù hợp đã được thêm.");
  };
  const saveDocumentDraft = async (event,post=false) => {
    event?.preventDefault?.();
    const amount = isInvoiceEditor
      ? invoiceSummary.grossOre / 100
      : (purchaseSummary.totalGrossOre / 100 || Number(editor.amount) || 0);
    if (
      !editor.name.trim() ||
      !Number.isFinite(amount) ||
      amount <= 0 ||
      duplicateDocument
    )
      return;
    if (post && !isInvoiceEditor && !editorFiles.length) {
      setToast(t("Vui lòng tải lên chứng từ (PDF hoặc ảnh) trước khi ghi sổ."));
      return;
    }
    const isPaid = Boolean(editor.paid) || (!isInvoiceEditor && ["bank", "card"].includes(purchasePaymentMethod));
    const paymentAcc = editor.paymentAccount || defaultPaymentAccountCode;
    const draft = {
      ...editor,
      id: editor.id ?? `draft-${crypto.randomUUID()}`,
      name: editor.name.trim(),
      customer: {name:editor.name.trim(),address:editor.customerAddress,postalCode:editor.customerPostalCode,city:editor.customerCity,orgNumber:editor.customerOrgNumber,email:editor.customerEmail},
      amount,
      paid: isPaid,
      paymentAccount: paymentAcc,
      isCashPurchase: !isInvoiceEditor ? isPaid : false,
      ...(isInvoiceEditor
        ? {
            lines: invoiceLines,
            pdfLanguage,pdfTemplate:invoiceTemplate,
            paymentQRCode:editor.paymentQRCode,
          }
        : {
            lines: purchaseSummary.lines.map(({ netOre, vatOre, grossOre, ...line }) => ({
              ...line,
              description: line.description.trim() || (editor.description || "").trim() || "Varekjøp",
              account: line.account || "4000",
              vatRate: Number(line.vatRate ?? 0),
              vat: Number(line.vatRate ?? 0),
              amount: (grossOre / 100).toFixed(2),
            })),
            paymentMethod: purchasePaymentMethod,
          }),
      reference: editor.reference.trim(),
      type: isInvoiceEditor ? "income" : "expense",
      status: "draft",
      files: editorFiles,
    };
    if(onSaveDraft){
      pauseEditor();
      try{
        if(post){
          setPurchasePostingBusy(true);
          await onPostPurchase(draft);
          setPurchasePostingBusy(false);
        } else {
          await onSaveDraft(draft);
        }
        forgetEditor();
        navigate(isInvoiceEditor?"sales-drafts":"purchases");
        setToast(post?t("Đã ghi sổ khoản mua."):t("Đã lưu bản nháp."));
      } catch(error){
        setPurchasePostingBusy(false);
        pausedEditors.current.delete(String(editor.id).toLowerCase());
        setToast(error.message, "error");
      }
      return;
    }
    forgetEditor();
    setDrafts((previous) => [
      draft,
      ...previous.filter((item) => item.id !== draft.id),
    ]);
    setAttachmentQueue((previous) =>
      previous.filter(
        (file) => !editorFiles.some((entry) => entry.id === file.id),
      ),
    );
    navigate(isInvoiceEditor ? "sales-drafts" : "purchases");
    setToast(t("Đã lưu bản nháp trong phiên xem thử."));
  };
  const invoicePayload = () => ({
    company: {
      ...companyDetails,
      name: displayCompany,
      orgNumber: displayOrgNumber,
      vatRegistered: companyVATRegistered,
      ...companyOverride,
    },
    customer: {
      name: editor.name.trim(),
      address: editor.customerAddress || "",
      orgNumber: editor.customerOrgNumber || "",
      email: editor.customerEmail || "",
      postalCode: editor.customerPostalCode || "",
      city: editor.customerCity || "",
    },
    id: editor.id,
    date: editor.date,
    dueDate: editor.dueDate,
    reference: editor.reference,
    note: editor.note || "",
    currency,
    language: pdfLanguage,
    template: invoiceTemplate,
    paymentQRCode:editor.paymentQRCode,
    lines: invoiceLines.map(({ id, ...line }) => ({
      ...line,
      quantity: Number(line.quantity),
      unitPrice: Number(line.unitPrice),
      discountPercent: Number(line.discountPercent || 0),
    })),
    files:editorFiles,paid:editor.paid,paymentDate:editor.paymentDate,paymentAccount:editor.paymentAccount,
    draft: true,
  });
  const exportInvoicePDF = async (mode, form) => {
    if (pdfBusy || (form && !form.reportValidity())) return;
    if (
      !invoiceLines.length ||
      invoiceSummary.grossOre <= 0 ||
      invoiceLines.some(
        (line) =>
          !line.description.trim() ||
          Number(line.quantity) <= 0 ||
          Number(line.unitPrice) < 0 || !Number.isFinite(Number(line.discountPercent || 0)) || Number(line.discountPercent || 0) < 0 || Number(line.discountPercent || 0) > 100,
      )
    ) {
      setToast("Kiểm tra nội dung và số tiền từng dòng hàng.");
      return;
    }
    setPdfBusy(true);
    try {
      const fonts = await loadInvoiceFonts();
      let payload = await loadInvoicePaymentQR(invoicePayload());
      let doc = createInvoicePDF(payload, fonts);
      if (mode === "issue") {
        if (!onIssueInvoice)
          throw new Error("Chưa kết nối chức năng phát hành.");
        if (!issuedSnapshot.current) {
          pauseEditor();
          const result = await onIssueInvoice(payload, {
            idempotencyKey: issueAttempt.current,
          });
          if (
            !result?.number ||
            !result?.id ||
            !result?.company ||
            !result?.customer ||
            !result?.lines?.length
          )
            throw new Error("Máy chủ chưa trả về hóa đơn đã phát hành hợp lệ.");
          issuedSnapshot.current = {
            ...result,
            language: pdfLanguage,
            draft: false,
          };
        }
        payload = await loadInvoicePaymentQR(issuedSnapshot.current);
        doc = createInvoicePDF(payload, fonts);
      }
      const filename = `${payload.draft ? (payload.language === "en" ? "Draft" : "Utkast") : payload.language === "en" ? "Invoice" : "Faktura"}-${
        payload.number ??
        editor.name
          .trim()
          .replace(/[^\p{L}\p{N} _-]/gu, "")
          .slice(0, 60)
      }.pdf`;
      if (mode === "preview") {
        const url = URL.createObjectURL(doc.output("blob"));
        objectURLs.current.add(url);
        setDialog({
          type: "pdf",
          title: "Xem trước hóa đơn PDF",
          url,
          filename,
        });
      } else if (mode === "issue") {
        const pdf={filename,documentID:payload.id,data:doc.output("datauristring").split(",")[1]};
        // Archive the selected layout before offering delivery; issuing is never repeated here.
        await onPrepareInvoiceDelivery?.(pdf);
        const delivery={invoice:payload,pdf};
        setLastDelivery(delivery);
        forgetEditor();
        setDrafts(items=>items.filter(item=>item.id!==editor.id));
        navigate("sales");
        setDialog({type:"invoice-delivery",title:"Gửi hóa đơn",delivery});
      } else {
        const exported = onExportPDF ? await onExportPDF({filename,documentID:payload.draft?undefined:payload.id,data:doc.output("datauristring").split(",")[1]}) : (doc.save(filename),true);
        if(exported) setToast("Đã tải PDF nháp. Hóa đơn chưa được phát hành.");
      }
    } catch (error) {
      if(!issuedSnapshot.current)pausedEditors.current.delete(String(editor.id).toLowerCase());
      setToast(error.message || "Không xuất được PDF. Vui lòng thử lại.", "error");
    } finally {
      setPdfBusy(false);
    }
  };
  const openTransaction = (transaction) => {
    if (!transaction) return;
    if (transaction.status === "draft") {
      createDocument(
        transaction.type === "income" ? "invoice" : "voucher",
        transaction
      );
      return;
    }
    setSelectedPurchase(null);
    setSelectedBookkeeping(null);
    const fullTx =
      allTransactions.find(
        (item) =>
          item.id === transaction.id ||
          (transaction.journalID && item.journalID === transaction.journalID) ||
          (transaction.purchaseID && item.purchaseID === transaction.purchaseID) ||
          (transaction.documentID && item.documentID === transaction.documentID)
      ) || transaction;
    const isIncomeTx =
      fullTx.type === "income" ||
      fullTx.type === "receivable" ||
      ["invoice", "creditNote", "externalSale", "migratedCustomerOpenItem"].includes(fullTx.source);
    const titleLabel =
      selectedLanguage === "vi"
        ? isIncomeTx
          ? "Chi tiết hóa đơn bán"
          : "Chi tiết chứng từ mua"
        : selectedLanguage === "en"
        ? isIncomeTx
          ? "Invoice details"
          : "Purchase details"
        : isIncomeTx
        ? "Fakturadetaljer"
        : "Kjøpsdetaljer";
    setDialog((prev) => ({
      type: "transaction",
      data: fullTx,
      previousDialog: prev?.type === "contact-detail" ? prev : null,
      title: titleLabel,
    }));
  };
  const openPaymentModal = (tx) => {
    dialogTriggerRef.current = document.activeElement;
    setDialogDirty(false);
    setManualPaymentAllocation(null);
    const original = allTransactions.find((item) =>
      (tx.purchaseID && item.purchaseID === tx.purchaseID && item.source === "purchase") ||
      (tx.documentID && item.documentID === tx.documentID && item.source === "invoice") ||
      (item.id === tx.id && ["purchase", "invoice"].includes(item.source))
    ) || tx;
    const open =
      payables.find((p) => p.id === tx.id || p.id === tx.journalID || p.id === tx.purchaseID) ||
      receivables.find((r) => r.id === tx.id || r.id === tx.journalID || r.id === tx.documentID);
    const balance = original.remainingAmount ?? open?.amount ?? tx._utestaende ?? tx.totalAmount ?? tx.amount ?? 0;
    setPaymentAmount(balance > 0 ? String(balance) : "");
    setPaymentDate(dateAfter(0));
    setPaymentAccount(defaultPaymentAccountCode);
    setPaymentReference(tx.reference ?? tx.invoiceNumber ?? "");
    const isSale =
      ["invoice", "creditNote", "externalSale", "migratedCustomerOpenItem"].includes(tx.source) ||
      tx.type === "income";
    setDialog(previous => ({
      type: "record-payment",
      data: original,
      parentDialog: ["transaction", "action", "invoice-detail"].includes(previous?.type) ? previous : null,
      title: isSale
        ? selectedLanguage === "vi"
          ? "Ghi nhận thu tiền hóa đơn"
          : "Registrer innbetaling på faktura"
        : t("Ghi nhận thanh toán khoản mua"),
    }));
  };
  const openSupplementaryClaim = (tx, side) => {
    dialogTriggerRef.current = document.activeElement;
    setDialogDirty(false);
    setDialog(previous => ({ type: "supplementary-claim", data: tx, side,
      parentDialog: ["transaction", "action", "invoice-detail"].includes(previous?.type) ? previous : null,
      title: selectedLanguage === "vi" ? "Lãi và phí phát sinh" : selectedLanguage === "en" ? "Interest and fees" : "Renter og gebyrer" }));
  };
  const openNonCash = (tx, side) => { dialogTriggerRef.current = document.activeElement; setDialogDirty(false); setDialog(previous => ({ type: "noncash-settlement", data: tx, side,
    parentDialog: ["transaction", "action", "invoice-detail"].includes(previous?.type) ? previous : null,
    title: selectedLanguage === "vi" ? "Các cách tất toán khác" : selectedLanguage === "en" ? "Other ways to settle" : "Andre måter å gjøre opp på" })); };
  const openLinkExisting = (tx, side) => {
    dialogTriggerRef.current = document.activeElement;
    setDialogDirty(false);
    setDialog(previous => ({
      type: "link-existing-posting",
      data: tx,
      side,
      parentDialog: ["transaction", "action", "invoice-detail"].includes(previous?.type) ? previous : null,
      title: selectedLanguage === "vi" ? "Gắn thanh toán đã có trong sổ sách" : selectedLanguage === "en" ? "Link existing posting" : "Koble til eksisterende bilag"
    }));
  };
  const openUnlinkAllocation = (alloc) => {
    dialogTriggerRef.current = document.activeElement;
    setDialogDirty(false);
    setDialog(previous => ({
      type: "unlink-allocation",
      data: alloc,
      parentDialog: ["transaction", "action", "invoice-detail"].includes(previous?.type) ? previous : null,
      title: selectedLanguage === "vi" ? "Hủy liên kết bút toán" : selectedLanguage === "en" ? "Unlink allocation" : "Angre kobling til bilag"
    }));
  };
  const claimKindLabel = kind => ({
    lateInterest: ["Forsinkelsesrenter", "Late-payment interest", "Lãi trả chậm"],
    reminderFee: ["Purregebyr", "Reminder fee", "Phí nhắc nợ"],
    ownCollectionFee: ["Egeninkasso", "Own collection fee", "Phí tự thu hồi nợ"],
    supplierCollectionCost: ["Inkassosalær", "Collection fee", "Phí thu hồi nợ"],
    businessCompensation: ["Standardkompensasjon", "Business compensation", "Bồi thường doanh nghiệp"],
  }[kind] || [kind, kind, kind])[selectedLanguage === "vi" ? 2 : selectedLanguage === "en" ? 1 : 0];
  const paymentAllocation = (tx, totalValue) => {
    let left = Math.round(Number(totalValue || 0) * 100);
    const principal = Math.min(Math.max(0, Math.round(Number(tx.principalRemainingAmount ?? tx.remainingAmount ?? 0) * 100)), left);
    left -= principal;
    const claimAllocations = (tx.claims || []).filter(c => !c.reversed && c.date <= paymentDate && Number(c.remainingAmount) > 0)
      .sort((a, b) => String(a.date).localeCompare(String(b.date))).map(c => {
        const ore = Math.min(left, Math.round(Number(c.remainingAmount) * 100));
        left -= ore;
        return ore > 0 ? { claimID: c.id, amount: (ore / 100).toFixed(2), kind: c.kind } : null;
      }).filter(Boolean);
    return { principalAmount: (principal / 100).toFixed(2), claimAllocations, unallocatedOre: left };
  };
  const resolvedPaymentAllocation = (tx, totalValue) => {
    if (manualPaymentAllocation === null) return paymentAllocation(tx, totalValue);
    const toOre = value => {
      if (value === "" || value == null) return 0;
      const number = Number(value);
      return Number.isFinite(number) && number >= 0 && Math.abs(number * 100 - Math.round(number * 100)) < 0.0001
        ? Math.round(number * 100) : NaN;
    };
    const principal = toOre(manualPaymentAllocation.principal);
    let invalid = !Number.isFinite(principal) || principal > Math.round(Number(tx.principalRemainingAmount ?? tx.remainingAmount ?? 0) * 100);
    const claims = (tx.claims || []).filter(c => !c.reversed && Number(c.remainingAmount) > 0);
    const claimAllocations = claims.map(claim => {
      const ore = toOre(manualPaymentAllocation[claim.id]);
      if (!Number.isFinite(ore) || ore > Math.round(Number(claim.remainingAmount) * 100) || (ore > 0 && claim.date > paymentDate)) invalid = true;
      return ore > 0 ? { claimID: claim.id, amount: (ore / 100).toFixed(2), kind: claim.kind } : null;
    }).filter(Boolean);
    const sum = principal + claimAllocations.reduce((n, item) => n + Math.round(Number(item.amount) * 100), 0);
    return { principalAmount: (principal / 100).toFixed(2), claimAllocations,
      unallocatedOre: invalid ? NaN : Math.round(Number(totalValue || 0) * 100) - sum };
  };
  const changePreviewTemplate = async value => {
    setPdfBusy(true);
    try{const fonts=await loadInvoiceFonts();const doc=createInvoicePDF(await loadInvoicePaymentQR({...invoicePayload(),template:value}),fonts);const url=URL.createObjectURL(doc.output("blob"));objectURLs.current.add(url);setInvoiceTemplate(value);setDialog(previous=>({...previous,url}));}
    catch(error){setToast(error.message, "error");}finally{setPdfBusy(false);}
  };
  const templateSelector = () => <div role="tablist" aria-label={t("Mẫu hóa đơn")} className="mb-5 grid grid-cols-3 gap-2">{[[1,"Tiêu chuẩn"],[2,"Hiện đại"],[3,"Chi tiết"]].map(([value,label])=><button role="tab" aria-selected={invoiceTemplate===value} key={value} disabled={pdfBusy} onClick={()=>changePreviewTemplate(value)} className={`rounded-lg border px-3 py-3 text-sm font-medium ${invoiceTemplate===value?"border-blue-300 bg-blue-50 text-blue-700":"border-slate-200 text-slate-600 hover:bg-slate-50"}`}>{t(label)}</button>)}</div>;
  const openAction = (action) => {
    if (onOpenAction) return onOpenAction(action);
    const fullTx =
      allTransactions.find(
        (item) =>
          item.id === action.id ||
          item.journalID === action.id ||
          item.purchaseID === action.id ||
          item.documentID === action.id
      ) || action;
    const isPayableAction = action.type === "payable" || fullTx.type === "expense";
    const titleLabel =
      selectedLanguage === "vi"
        ? isPayableAction
          ? "Chi tiết chứng từ mua"
          : "Chi tiết hóa đơn bán"
        : selectedLanguage === "en"
        ? isPayableAction
          ? "Purchase details"
          : "Invoice details"
        : isPayableAction
        ? "Kjøpsdetaljer"
        : "Fakturadetaljer";
    setDialog((prev) => ({
      type: "action",
      data: { ...fullTx, ...action, remainingAmount: action.amount ?? fullTx.remainingAmount },
      previousDialog: prev?.type === "contact-detail" ? prev : null,
      title: titleLabel,
    }));
  };
  const toggleEvent = (event) => {
    if(event.kind === "vatPayment" && !isCompleted(event) && !event.canComplete){navigate("mva");setToast("Đăng ký đủ thanh toán MVA trước khi đánh dấu hoàn tất.");return;}
    const nextValue = !isCompleted(event);
    if (onToggleEvent) onToggleEvent(event.id, nextValue);
    else
      setEventOverrides((previous) => ({
        ...previous,
        [event.id]: nextValue,
      }));
  };
  const downloadReport = () => {
    const csvCell = (value) => `"${String(value).replace(/"/g, '""')}"`;
    const rows = [
      [t("Công ty"), displayCompany],
      ["Org.nr.", displayOrgNumber],
      [t("Năm"), currentYear],
      [t("Chỉ tiêu"), currency],
      [t("Thu nhập"), financialData.income],
      [t("Chi phí"), financialData.expenses],
      [t("Kết quả"), financialData.result],
    ];
    const url = URL.createObjectURL(
      new Blob(
        ["\uFEFF" + rows.map((row) => row.map(csvCell).join(";")).join("\r\n")],
        {
          type: "text/csv;charset=utf-8;",
        },
      ),
    );
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = `financial-summary-${currentYear}.csv`;
    anchor.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
    setToast("Đã xuất báo cáo tổng hợp.");
  };

  // Reusable company profile block, also used in the profile dialog.
  const companyProfile = (large = false) => {
    const industryMeta = getIndustryMeta(currentIndustry);
    const IndIcon = industryMeta.icon;
    return (
      <span className="flex min-w-0 items-center gap-3">
        <span
          className={`flex shrink-0 items-center justify-center rounded-xl bg-blue-600 font-semibold tracking-tight text-white ${large ? "size-12 text-lg" : "size-10 text-[16px]"}`}
          title={t(industryMeta.labelKey)}
        >
          <IndIcon size={large ? 24 : 18} />
        </span>
        <span className="rail-hide min-w-0 text-left">
          <span
            className="block truncate text-[16px] font-semibold text-slate-900"
            title={displayCompany}
          >
            {displayCompany}
          </span>
          <span className="mt-1 block truncate text-[13px] tracking-[0.01em] text-slate-500">
            Org.nr. {displayOrgNumber}
          </span>
        </span>
      </span>
    );
  };
  const transactionRow = (transaction) => {
    const status = statusStyles[transaction.status] ?? statusStyles.draft;
    const income = transaction.type === "income";
    const signedAmount = transaction.signedAmount ?? (income ? transaction.amount : -transaction.amount);
    const Icon = income ? ArrowDownLeft : ArrowUpRight;
    return (
      <button
        key={transaction.id}
        onClick={() => openTransaction(transaction)}
        className={`group grid w-full grid-cols-[minmax(0,1fr)_auto] items-center gap-x-3 px-5 py-4 text-left transition-colors hover:bg-slate-50 sm:grid-cols-[minmax(0,1fr)_auto_116px] sm:gap-x-5 sm:px-6 ${focusClass}`}
      >
        <span className="flex min-w-0 items-center gap-3">
          <span
            className={`flex size-9 shrink-0 items-center justify-center rounded-lg ${income ? "bg-emerald-50 text-emerald-600" : "bg-slate-100 text-slate-500"}`}
          >
            <Icon size={17} strokeWidth={1.8} />
          </span>
          <span className="min-w-0">
            <span className="block truncate text-[15px] font-semibold text-slate-900">
              {transaction.name}
            </span>
            <span className="mt-1 block truncate text-[13px] text-slate-500">
              {transaction.number ? (
                <>
                  <span className="font-mono font-medium text-slate-600">Bilag #{transaction.number}</span>
                  {transaction.reference && transaction.reference !== `#${transaction.number}` ? (
                    <>
                      <span className="px-1 text-slate-300">·</span>
                      <span>{transaction.reference}</span>
                    </>
                  ) : null}
                </>
              ) : (
                transaction.reference || t("Bản nháp chưa đánh số")
              )}{" "}
              <span className="px-1 text-slate-300">·</span>{" "}
              {dateLabel(transaction.date)}
            </span>
            <span
              className={`mt-1.5 inline-flex rounded-md px-2 py-0.5 text-[12px] font-medium ring-1 ring-inset sm:hidden ${status.className}`}
            >
              {t(status.label)}
            </span>
          </span>
        </span>
        <span
          className={`whitespace-nowrap text-right text-[15px] font-medium tabular-nums ${income ? "text-emerald-700" : "text-slate-800"}`}
        >
          {signedAmount >= 0 ? "+" : "−"}
          {money(Math.abs(signedAmount), 2)}
        </span>
        <span
          className={`hidden justify-self-end whitespace-nowrap rounded-md px-2 py-1 text-[12px] font-medium ring-1 ring-inset sm:inline-flex ${status.className}`}
        >
          {t(status.label)}
        </span>
      </button>
    );
  };
  const actionRow = (action) => (
    <button
      key={action.id}
      onClick={() => openAction(action)}
      className={`group flex w-full items-start justify-between gap-3 rounded-lg py-2 text-left ${focusClass}`}
    >
      <span className="min-w-0">
        <span className="block truncate text-[14px] font-medium text-slate-700 group-hover:text-blue-700">
          {action.name}
        </span>
        <span
          className="mt-1 block truncate text-[13px] text-slate-500"
          title={`${action.reference} · ${dateLabel(action.dueDate)}`}
        >
          {action.reference} <span className="px-0.5 text-slate-300">·</span>{" "}
          {dateLabel(action.dueDate)}
        </span>
      </span>
      <ChevronRight
        size={14}
        className="mt-0.5 shrink-0 text-slate-400 transition-transform group-hover:translate-x-0.5 group-hover:text-blue-600"
      />
    </button>
  );
  const contacts = useMemo(() => {
    const list = [...(contactsData || []), ...(localContacts || [])];
    const map = new Map();
    for (const c of list) {
      if (!c || !c.name || !c.name.trim()) continue;
      const trimmed = c.name.trim();
      if (/^(Tilbakeføring|Betaling|Kjøp fra|Faktura \d+)/i.test(trimmed)) continue;
      const key = `${c.type || ""}:${trimmed.toLowerCase()}`;
      if (!map.has(key)) {
        map.set(key, { ...c, name: trimmed });
      }
    }
    for (const tx of allTransactions) {
      if (tx.source === "purchase" && tx.partnerName && tx.partnerName.trim()) {
        const name = tx.partnerName.trim();
        const key = `Nhà cung cấp:${name.toLowerCase()}`;
        if (!map.has(key)) {
          map.set(key, { id: `sup-${name}`, name, type: "Nhà cung cấp" });
        }
      } else if (tx.source === "invoice" && tx.partnerName && tx.partnerName.trim()) {
        const name = tx.partnerName.trim();
        const key = `Khách hàng:${name.toLowerCase()}`;
        if (!map.has(key)) {
          map.set(key, { id: `cust-${name}`, name, type: "Khách hàng" });
        }
      }
    }
    if (map.size === 0 && demo) {
      return [
        { id: "c1", name: "Acme Corp", type: "Khách hàng", email: "post@acme.example" },
        { id: "c2", name: "Nordic Supplies AS", type: "Nhà cung cấp", email: "faktura@nordic.example" },
      ];
    }
    return Array.from(map.values());
  }, [contactsData, localContacts, allTransactions, demo]);
  const emptyState = (title, description, Icon = FolderOpen) => (
    <div className="flex flex-col items-center px-6 py-14 text-center">
      <span className="mb-4 flex size-12 items-center justify-center rounded-xl bg-slate-50 text-slate-400">
        <Icon size={22} strokeWidth={1.5} />
      </span>
      <p className="text-[16px] font-medium text-slate-700">{t(title)}</p>
      <p className="mt-2 max-w-sm text-[14px] leading-6 text-slate-400">
        {t(description)}
      </p>
    </div>
  );
  const pageHeading = (title, description, action) => (
    <div className="mb-6 flex flex-wrap items-start justify-between gap-4">
      <div className="min-w-0">
        <div className="mb-2 flex flex-wrap items-center gap-2.5">
          <h1 className="text-[25px] font-semibold tracking-[-0.035em] text-slate-900 sm:text-[28px]">
            {t(title)}
          </h1>
          {demo && (
            <span className="rounded-md border border-slate-200 bg-surface px-2 py-0.5 text-[12px] font-medium text-slate-500">
              {t("Dữ liệu mẫu")}
            </span>
          )}
        </div>
        <p className="max-w-xl text-[14px] leading-6 text-slate-500 sm:text-[15px]">
          {t(description)}
        </p>
      </div>
      {action ?? (
        <span className="flex shrink-0 items-center gap-2 rounded-lg border border-slate-200 bg-surface px-3 py-2 text-[14px] text-slate-600">
          <CalendarDays size={14} className="text-slate-400" />
          {currentYear}
        </span>
      )}
    </div>
  );
  const smallMetric = (label, value, Icon, tone = "blue") => (
    <div key={t(label)} className={`${cardClass} min-w-0 p-5`}>
      <div className="mb-4 flex items-center justify-between gap-3">
        <p className="text-[14px] text-slate-500">{t(label)}</p>
        <span
          className={`flex size-8 shrink-0 items-center justify-center rounded-lg ${tone === "rose" ? "bg-rose-50 text-rose-600" : tone === "emerald" ? "bg-emerald-50 text-emerald-600" : "bg-blue-50 text-blue-600"}`}
        >
          <Icon size={16} strokeWidth={1.7} />
        </span>
      </div>
      <p className="break-words text-xl font-semibold tracking-tight tabular-nums text-slate-900">
        {value}
      </p>
    </div>
  );
  const filterTabs = (options) => (
    <div
      role="tablist"
      aria-label={t("Lọc danh sách")}
      className="flex max-w-full gap-1 overflow-x-auto rounded-lg bg-slate-100/80 p-1"
    >
      {options.map(([id, label, count]) => (
        <button
          key={id}
          role="tab"
          aria-selected={statusFilter === id}
          onClick={() => setStatusFilter(id)}
          className={`flex shrink-0 items-center gap-2 rounded-md px-3 py-2 text-[13px] font-medium transition ${focusClass} ${statusFilter === id ? "bg-surface text-slate-900 shadow-xs" : "text-slate-500 hover:text-slate-800"}`}
        >
          {t(label)}{" "}
          {count !== undefined && (
            <span className="text-[12px] tabular-nums text-slate-400">
              {count}
            </span>
          )}
        </button>
      ))}
    </div>
  );
  const searchField = (placeholder = t("Tìm theo tên hoặc số chứng từ…")) => (
    <label className="relative block min-w-0 sm:w-64">
      <Search
        size={15}
        className="absolute left-3 top-1/2 -translate-y-1/2 text-slate-400"
      />
      <input
        aria-label={placeholder}
        value={query}
        onChange={(event) => setQuery(event.target.value)}
        placeholder={placeholder}
        className={`${inputClass} h-9 pl-9 text-[14px]`}
      />
    </label>
  );
  const uploadZone = (toQueue = false) => (
    <div
      onDragOver={(event) => event.preventDefault()}
      onDrop={(event) => {
        event.preventDefault();
        collectFiles(event.dataTransfer.files, toQueue);
      }}
      className="flex flex-wrap items-center justify-between gap-4 rounded-xl border border-dashed border-slate-300 bg-slate-50/60 px-5 py-6"
    >
      <div className="flex min-w-0 items-center gap-3">
        <span className="flex size-10 shrink-0 items-center justify-center rounded-lg bg-blue-50 text-blue-600">
          <UploadCloud size={21} strokeWidth={1.6} />
        </span>
        <div>
          <p className="text-[14px] font-medium text-slate-700">
            {t("Kéo PDF hoặc ảnh vào đây")}
          </p>
          <p className="mt-1.5 text-[13px] text-slate-400">
            {t("Chọn nhiều tệp cùng lúc · Giữ nguyên tên gốc")}
          </p>
        </div>
      </div>
      <label
        className={`${secondaryButtonClass} relative cursor-pointer ${focusClass}`}
      >
        <Plus size={14} />
        {t("Chọn tệp")}
        <input
          aria-label={
            toQueue ? t("Thêm chứng từ chờ xử lý") : t("Thêm tệp đính kèm")
          }
          type="file"
          accept="application/pdf,image/*"
          multiple
          onChange={(event) => {
            collectFiles(event.target.files, toQueue);
            event.target.value = "";
          }}
          className="absolute inset-0 w-full cursor-pointer opacity-0"
        />
      </label>
    </div>
  );
  const handleOpenExternalFile = async (file) => {
    if (!file) return;
    try {
      let contentBase64 = file.contentBase64;
      if (!contentBase64 && file.file) {
        const buffer = await file.file.arrayBuffer();
        const bytes = new Uint8Array(buffer);
        let binary = "";
        for (let i = 0; i < bytes.length; i += 8192) {
          binary += String.fromCharCode(...bytes.subarray(i, i + 8192));
        }
        contentBase64 = btoa(binary);
      } else if (!contentBase64 && file.url && typeof fetch === "function") {
        try {
          const res = await fetch(file.url);
          const blob = await res.blob();
          const buffer = await blob.arrayBuffer();
          const bytes = new Uint8Array(buffer);
          let binary = "";
          for (let i = 0; i < bytes.length; i += 8192) {
            binary += String.fromCharCode(...bytes.subarray(i, i + 8192));
          }
          contentBase64 = btoa(binary);
        } catch (fetchErr) {
          console.warn("Could not fetch file for base64:", fetchErr);
        }
      }
      if (onOpenExternal) {
        await onOpenExternal({
          url: file.url,
          nativePath: file.nativePath,
          name: file.name,
          filename: file.name,
          contentBase64,
        });
      } else if (file.url) {
        window.open(file.url, "_blank");
      }
    } catch (err) {
      setToast(err.message || t("Kunne ikke åpne filen eksternt."));
    }
  };

  // FIX3-J helpers: one selection bucket per queue kind, bulk delete via
  // the same per-file removal path as the row's own delete button.
  const inboxKindOf = (file) => (file.kind === "sale" ? "sale" : "purchase");
  const toggleInboxFile = (file) => {
    const kind = inboxKindOf(file);
    setInboxSelection((prev) => {
      const next = new Set(prev[kind]);
      if (next.has(file.id)) next.delete(file.id);
      else next.add(file.id);
      return { ...prev, [kind]: next };
    });
  };
  const deleteSelectedInboxFiles = async (files) => {
    setInboxBulkBusy(true);
    const failed = [];
    try {
      if (onRemoveInbox) {
        for (const file of files) {
          try {
            await onRemoveInbox(file);
          } catch {
            failed.push(file);
          }
        }
      } else {
        const ids = new Set(files.map((f) => f.id));
        setAttachmentQueue((items) => items.filter((item) => !ids.has(item.id)));
      }
    } finally {
      setInboxBulkBusy(false);
    }
    // Deleted files leave the selection; failures stay selected so the
    // user sees exactly what is still in the list.
    setInboxSelection((prev) => {
      const next = { sale: new Set(prev.sale), purchase: new Set(prev.purchase) };
      for (const file of files)
        if (!failed.includes(file)) next[inboxKindOf(file)].delete(file.id);
      return next;
    });
    setDialog(null);
    if (failed.length) {
      setToast(
        L(
          `Kunne ikke slette ${failed.length} av ${files.length} dokumenter. De står igjen i listen.`,
          `Could not delete ${failed.length} of ${files.length} documents. They remain in the list.`,
          `Không xóa được ${failed.length} trong ${files.length} chứng từ. Các chứng từ này vẫn còn trong danh sách.`,
        ),
        "error",
      );
    } else {
      setToast(
        L(
          `Slettet ${files.length} dokumenter fra Dokumenter til behandling.`,
          `Deleted ${files.length} documents from Documents to process.`,
          `Đã xóa ${files.length} chứng từ khỏi Chứng từ chờ xử lý.`,
        ),
      );
    }
  };
  const inboxBulkBar = (files) => {
    if (!files.length) return null;
    const selected = files.filter((f) => inboxSelection[inboxKindOf(f)].has(f.id));
    const allSelected = selected.length === files.length;
    const mutateSelection = (fn) =>
      setInboxSelection((prev) => {
        const next = { sale: new Set(prev.sale), purchase: new Set(prev.purchase) };
        files.forEach((f) => fn(next[inboxKindOf(f)], f.id));
        return next;
      });
    return (
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2 py-3">
        <label className="flex cursor-pointer items-center gap-2 text-[13px] font-medium text-slate-600">
          <input
            type="checkbox"
            checked={allSelected}
            disabled={inboxBulkBusy}
            onChange={() =>
              mutateSelection((set, id) =>
                allSelected ? set.delete(id) : set.add(id),
              )
            }
            aria-label={L("Velg alle", "Select all", "Chọn tất cả")}
            className="size-4 rounded border-slate-300 accent-blue-600"
          />
          {L("Velg alle", "Select all", "Chọn tất cả")}
        </label>
        {selected.length > 0 && (
          <>
            <span className="text-[13px] text-slate-500">
              {selected.length} {L("valgt", "selected", "đã chọn")}
            </span>
            <button
              type="button"
              disabled={inboxBulkBusy}
              onClick={() =>
                setDialog({
                  type: "inbox-bulk-delete",
                  title: L("Slett valgte dokumenter", "Delete selected documents", "Xóa các chứng từ đã chọn"),
                  data: { files: selected },
                })
              }
              className={`inline-flex items-center gap-1.5 rounded-lg bg-rose-50 px-3 py-1.5 text-[13px] font-medium text-rose-600 transition hover:bg-rose-100 disabled:opacity-50 ${focusClass}`}
            >
              <Trash2 size={14} />
              {L("Slett valgte", "Delete selected", "Xóa đã chọn")} ({selected.length})
            </button>
            <button
              type="button"
              disabled={inboxBulkBusy}
              onClick={() => mutateSelection((set, id) => set.delete(id))}
              className={`rounded-lg px-2 py-1.5 text-[13px] font-medium text-slate-500 transition hover:bg-slate-100 disabled:opacity-50 ${focusClass}`}
            >
              {L("Nullstill", "Clear selection", "Bỏ chọn")}
            </button>
          </>
        )}
      </div>
    );
  };
  const fileRow = (file, inQueue = false) => (
    <div key={file.id} className="flex min-w-0 items-center gap-3 py-3">
      {inQueue && (
        <input
          type="checkbox"
          checked={inboxSelection[inboxKindOf(file)].has(file.id)}
          onChange={() => toggleInboxFile(file)}
          disabled={inboxBulkBusy}
          aria-label={`${L("Velg", "Select", "Chọn")} ${file.name}`}
          className="size-4 shrink-0 cursor-pointer rounded border-slate-300 accent-blue-600"
        />
      )}
      <FileText size={17} className="shrink-0 text-slate-400" />
      <div className="min-w-0 flex-1">
        <p
          className="truncate text-[14px] font-medium text-slate-700"
          title={file.name}
        >
          {file.name}
        </p>
        <p className="mt-1 text-[12px] text-slate-400">
          {file.size < 1024 * 1024
            ? `${Math.ceil(file.size / 1024)} KB`
            : `${(file.size / (1024 * 1024)).toFixed(1)} MB`}
        </p>
      </div>
      <div className="flex items-center gap-1.5">
        <button
          onClick={() =>
            inQueue
              ? (onStartInbox ? onStartInbox(file).then(draft=>createDocument(file.kind==="sale"?"invoice":"voucher",draft,[file])).catch(error=>setToast(error.message, "error")) : createDocument(file.kind==="sale"?"invoice":"voucher", undefined, [file]))
              : setPreviewFileId(file.id)
          }
          type="button"
          disabled={inQueue && inboxBulkBusy}
          className={`rounded-lg bg-blue-50 px-3 py-2 text-[13px] font-medium text-blue-600 hover:bg-blue-100 disabled:opacity-50 ${focusClass}`}
        >
          {inQueue ? t("Xử lý") : t("Xem")}
        </button>
        <button
          type="button"
          onClick={() => handleOpenExternalFile(file)}
          disabled={inQueue && inboxBulkBusy}
          title={t("Åpne i forhåndsvisning (macOS)")}
          className={`rounded-lg p-2 text-slate-400 hover:bg-slate-100 hover:text-slate-700 transition disabled:opacity-50 ${focusClass}`}
        >
          <ExternalLink size={15} />
        </button>
        <button
          type="button"
          disabled={inQueue && inboxBulkBusy}
          aria-label={t("Gỡ {0}", {
            0: file.name,
          })}
          onClick={() =>
            inQueue
              ? (onRemoveInbox ? onRemoveInbox(file).catch(error=>setToast(error.message, "error")) : setAttachmentQueue(files=>files.filter(item=>item.id!==file.id)))
              : setEditorFiles((files) =>
                  files.filter((item) => item.id !== file.id),
                )
          }
          className={`rounded-lg p-2 text-slate-400 hover:bg-rose-50 hover:text-rose-600 transition disabled:opacity-50 ${focusClass}`}
        >
          <X size={14} />
        </button>
      </div>
    </div>
  );
  const pendingList = (items) => (
    <div className="divide-y divide-slate-100">
      {items.map((action) => (
        <button
          key={action.id}
          onClick={() => openAction(action)}
          className={`group flex w-full min-w-0 items-center gap-3 px-5 py-4 text-left transition hover:bg-slate-50 sm:px-6 ${focusClass}`}
        >
          <span
            className={`flex size-9 shrink-0 items-center justify-center rounded-lg ${action.type === "payable" ? "bg-rose-50 text-rose-600" : "bg-blue-50 text-blue-600"}`}
          >
            <FileText size={17} />
          </span>
          <span className="min-w-0 flex-1">
            <span className="block truncate text-[15px] font-medium">
              {action.name}
            </span>
            <span className="mt-1 block truncate text-[13px] text-slate-400">
              {action.reference} {t("· Hạn")} {dateLabel(action.dueDate)}
            </span>
          </span>
          <span className="shrink-0 whitespace-nowrap text-[14px] font-medium tabular-nums">
            {money(action.amount, 2)}
          </span>
          <ChevronRight
            size={14}
            className="hidden shrink-0 text-slate-400 group-hover:text-blue-600 sm:block"
          />
        </button>
      ))}
    </div>
  );
  // FIX3-I: the name autofill also sees contacts added this session
  // (localContacts), not only the snapshot list — a contact created moments
  // ago is a real contact and must fill the snapshot the same way.
  const updateEditorField = (key, value) =>
    setEditor((previous) => ({
      ...previous,
      [key]: value,
      ...(key === "name" ? (()=>{const contact=[...(contactsData||[]),...(localContacts||[])].find(c=>c.name===value&&c.type==="Khách hàng");return contact ? {customerAddress:contact.address,customerPostalCode:contact.postalCode,customerCity:contact.city,customerOrgNumber:contact.orgNumber,customerEmail:contact.email} : {};})() : {}),
      ...(key === "date" &&
      !previous.dueDateManual &&
      /^\d{4}-\d{2}-\d{2}$/.test(value)
        ? { dueDate: addInvoiceDays(value) }
        : {}),
      ...(key === "dueDate" ? { dueDateManual: true } : {}),
    }));
  const editorField = (label, key, props = {}) => (
    <label className="flex min-w-0 flex-col justify-between text-[13px] font-medium text-slate-500">
      <span className="truncate whitespace-nowrap" title={t(label)}>
        {t(label)}
      </span>
      <WorkspaceInput
        {...props}
        language={selectedLanguage}
        aria-label={t(label)}
        value={editor[key] ?? ""}
        onInput={(event) => updateEditorField(key, event.currentTarget.value)}
        onChange={(event) => updateEditorField(key, event.currentTarget.value)}
        className={`${inputClass} mt-2 text-[14px]`}
      />
    </label>
  );
  // FIX3-I: a name matching a REAL contact (from the snapshot's contact
  // list, or one added this session) collapses the invoice snapshot block
  // into a read-only summary with a quick-edit pencil; an unmatched name
  // can be saved to the contact list on demand — never automatically.
  // Names merely derived from earlier transactions are not real contacts
  // and never match here.
  const findEditorContact = (type) => {
    const name = (editor.name || "").trim();
    if (!name) return null;
    return (
      [...(contactsData || []), ...(localContacts || [])].find(
        (c) => c && c.type === type && (c.name || "").trim() === name,
      ) ?? null
    );
  };
  const saveEditorContactToList = async (type, snapshot = {}) => {
    const payload = {
      name: (editor.name || "").trim(),
      type,
      orgNumber: snapshot.orgNumber || "",
      email: snapshot.email || "",
      phone: "",
      address: snapshot.address || "",
      postalCode: snapshot.postalCode || "",
      city: snapshot.city || "",
    };
    if (!payload.name) return;
    if (onSaveContact) {
      try {
        await onSaveContact(payload);
      } catch (error) {
        setToast(error.message, "error");
        return;
      }
    }
    setLocalContacts((items) => [...items, payload]);
    setToast(t("Đã thêm đối tượng mới."));
  };
  const openEditorContactEdit = (contact, type) =>
    setDialog({
      type: "contact",
      title: t(
        type === "Khách hàng" ? "Chỉnh sửa khách hàng" : "Chỉnh sửa nhà cung cấp",
      ),
      contactType: type,
      contact,
      isEdit: true,
      forEditor: true,
    });
  const renderDocumentEditor = () => (
    <>
      {pageHeading(
        editor.existing
          ? isInvoiceEditor
            ? t("Sửa hóa đơn nháp")
            : t("Sửa chứng từ nháp")
          : activeTitle,
        isInvoiceEditor
          ? t("Soạn hóa đơn, kiểm tra nội dung và lưu bản nháp.")
          : t("Thông tin hóa đơn, chi phí và thanh toán trong một màn hình."),
        <button
          onClick={goBack}
          className={`${secondaryButtonClass} ${focusClass}`}
        >
          <ArrowLeft size={14} />
          {t("Quay lại danh sách")}
        </button>,
      )}
      <form id="document-editor" onSubmit={event=>saveDocumentDraft(event)}>
        <div className={`grid min-w-0 items-start gap-6 ${widePdfPanel ? "xl:grid-cols-[minmax(0,5fr)_minmax(0,7fr)]" : "xl:grid-cols-[minmax(0,11fr)_minmax(0,10fr)]"}`}>
          <div className="min-w-0 space-y-6">
            <section className={`${cardClass} p-5 sm:p-6`}>
              <h2 className="mb-5 text-[16px] font-semibold text-slate-900">
                {t(
                  isInvoiceEditor
                    ? "Thông tin khách hàng"
                    : "Thông tin mua hàng",
                )}
              </h2>
              <div className="mb-4 flex flex-wrap items-end gap-3">
                <div className="min-w-0 flex-1">
                  {editorField(
                    isInvoiceEditor ? t("Khách hàng") : t("Nhà cung cấp"),
                    "name",
                    {
                      required: true,
                      maxLength: 160,
                      placeholder: t("Chọn hoặc nhập tên đối tượng"),
                      list: "editor-contacts",
                    },
                  )}
                  <datalist id="editor-contacts">
                    {contacts
                      .filter(
                        (contact) =>
                          contact.type ===
                          (isInvoiceEditor ? "Khách hàng" : "Nhà cung cấp"),
                      )
                      .map((contact) => (
                        <option key={contact.name} value={contact.name} />
                      ))}
                  </datalist>
                </div>
                <button
                  type="button"
                  onClick={() =>
                    setDialog({
                      type: "contact",
                      title: isInvoiceEditor
                        ? t("Thêm khách hàng")
                        : t("Thêm nhà cung cấp"),
                      contactType: isInvoiceEditor
                        ? "Khách hàng"
                        : "Nhà cung cấp",
                      forEditor: true,
                    })
                  }
                  className={`${secondaryButtonClass} ${focusClass}`}
                >
                  <Plus size={14} />
                  {t("Thêm mới")}
                </button>
                {(() => {
                  // FIX3-I: pencil quick-edit when the name matches a saved
                  // contact; on the purchase side, an on-demand "save to
                  // supplier list" button for a new name (the invoice side
                  // keeps its save button under the snapshot fields).
                  const contactType = isInvoiceEditor
                    ? "Khách hàng"
                    : "Nhà cung cấp";
                  const matched = findEditorContact(contactType);
                  if (matched) {
                    const editLabel = isInvoiceEditor
                      ? L("Rediger kunde", "Edit customer", "Sửa khách hàng")
                      : L("Rediger leverandør", "Edit supplier", "Sửa nhà cung cấp");
                    return (
                      <button
                        type="button"
                        onClick={() => openEditorContactEdit(matched, contactType)}
                        className={`${secondaryButtonClass} ${focusClass}`}
                        title={editLabel}
                        aria-label={editLabel}
                      >
                        <Pencil size={14} />
                      </button>
                    );
                  }
                  if (!isInvoiceEditor && (editor.name || "").trim()) {
                    return (
                      <button
                        type="button"
                        onClick={() => saveEditorContactToList("Nhà cung cấp")}
                        className={`${secondaryButtonClass} ${focusClass}`}
                      >
                        <UserPlus size={14} />
                        {L("Lagre i leverandørlisten", "Save to supplier list", "Lưu vào danh sách nhà cung cấp")}
                      </button>
                    );
                  }
                  return null;
                })()}
              </div>
              <div className="grid gap-4 sm:grid-cols-2">
                {editorField(t("Ngày hóa đơn"), "date", {
                  type: "date",
                  required: true,
                })}
                {editorField(t("Hạn thanh toán"), "dueDate", {
                  type: "date",
                  required: true,
                })}
                <div className="sm:col-span-2">
                  {editorField(
                    t(
                      isInvoiceEditor
                        ? "Tham chiếu khách hàng"
                        : "Số hóa đơn / tham chiếu",
                    ),
                    "reference",
                    {
                      placeholder: isInvoiceEditor
                        ? t("Ví dụ: Số đơn hàng của khách")
                        : t("Ví dụ: LEV-0842"),
                      maxLength: 80,
                    },
                  )}
                </div>
              </div>
              {isInvoiceEditor &&
                // FIX3-I: a matched customer collapses the five snapshot
                // fields into a read-only summary (the snapshot itself is
                // still stored on the invoice exactly as before — only the
                // display changes). A new customer keeps the full fields,
                // plus an explicit save-to-list button.
                (findEditorContact("Khách hàng") ? (
                  <div className="mt-4 rounded-xl border border-slate-200 bg-slate-50/60 px-4 py-3">
                    <p className="text-[13px] leading-6 text-slate-600">
                      {[
                        editor.customerAddress,
                        [editor.customerPostalCode, editor.customerCity]
                          .filter(Boolean)
                          .join(" "),
                        editor.customerOrgNumber
                          ? `Org.nr ${editor.customerOrgNumber}`
                          : "",
                        editor.customerEmail,
                      ]
                        .filter(Boolean)
                        .join(" · ") ||
                        L(
                          "Ingen detaljer registrert på kunden",
                          "No details registered for this customer",
                          "Chưa có thông tin chi tiết cho khách này",
                        )}
                    </p>
                    <p className="mt-0.5 text-[12px] text-slate-400">
                      {L(
                        "Hentes fra kundelisten — bruk blyantknappen ved navnet for å redigere",
                        "Taken from the customer list — use the pencil next to the name to edit",
                        "Lấy từ danh sách khách hàng — bấm nút bút chì cạnh tên để sửa",
                      )}
                    </p>
                  </div>
                ) : (
                  <div className="mt-4 grid gap-4 sm:grid-cols-2">
                    <div className="sm:col-span-2">
                      {editorField(t("Địa chỉ khách hàng"), "customerAddress", {
                        maxLength: 200,
                        placeholder: t("Địa chỉ khách hàng"),
                      })}
                    </div>
                    {editorField(t("Mã bưu điện"), "customerPostalCode", {maxLength:12})}
                    {editorField(t("Thành phố"), "customerCity", {maxLength:100})}
                    {editorField(
                      t("Số tổ chức khách hàng"),
                      "customerOrgNumber",
                      {
                        maxLength: 40,
                      },
                    )}
                    {editorField(t("Email khách hàng"), "customerEmail", {
                      type: "email",
                      maxLength: 160,
                    })}
                    {(editor.name || "").trim() && (
                      <div className="sm:col-span-2">
                        <button
                          type="button"
                          onClick={() =>
                            saveEditorContactToList("Khách hàng", {
                              address: editor.customerAddress,
                              postalCode: editor.customerPostalCode,
                              city: editor.customerCity,
                              orgNumber: editor.customerOrgNumber,
                              email: editor.customerEmail,
                            })
                          }
                          className={`${secondaryButtonClass} ${focusClass}`}
                        >
                          <UserPlus size={14} />
                          {L("Lagre i kundelisten", "Save to customer list", "Lưu vào danh sách khách hàng")}
                        </button>
                      </div>
                    )}
                  </div>
                ))}
              {duplicateDocument && (
                <p
                  role="alert"
                  className="mt-4 rounded-lg border border-amber-200 bg-amber-50 p-3 text-[14px] leading-6 text-amber-800"
                >
                  {t(
                    "Đã có hóa đơn cùng nhà cung cấp và số hóa đơn này. Kiểm tra lại trước khi lưu.",
                  )}
                </p>
              )}
            </section>
            {isInvoiceEditor ? (
              <section className={cardClass}>
                <div className="flex items-center justify-between gap-3 border-b border-slate-100 p-5 sm:px-6">
                  <div>
                    <h2 className="text-[16px] font-semibold text-slate-900">
                      {t("Dòng hàng hóa, dịch vụ")}
                    </h2>
                    <p className="mt-1.5 text-[13px] text-slate-400">
                      {t("Đơn giá chưa bao gồm MVA ·")} {currency}
                    </p>
                  </div>
                  <span className="rounded-md bg-slate-100 px-2 py-1 text-[12px] text-slate-500">
                    {invoiceLines.length}
                  </span>
                </div>
                <div className="divide-y divide-slate-100">
                  {invoiceLines.map((line, index) => (
                    <div key={line.id} className="space-y-4 p-5 sm:p-6">
                      <div>
                        <div className="flex items-center justify-between gap-2 mb-1.5">
                          <div className="flex items-center gap-2">
                            <span className="inline-flex items-center justify-center rounded-md bg-slate-100 px-2 py-0.5 text-[12px] font-semibold font-mono text-slate-700">
                              {String(index + 1).padStart(2, "0")}
                            </span>
                            <label htmlFor={`invoice-line-desc-${line.id}`} className="text-[13px] font-medium text-slate-700">
                              {t("Mô tả")}
                            </label>
                          </div>
                          <button
                            type="button"
                            aria-label={t("Xóa dòng {0}", {
                              0: index + 1,
                            })}
                            disabled={invoiceLines.length === 1}
                            onClick={() =>
                              setInvoiceLines((lines) =>
                                lines.filter((item) => item.id !== line.id),
                              )
                            }
                            className={`rounded-lg p-1.5 text-slate-400 hover:bg-rose-50 hover:text-rose-600 disabled:opacity-30 transition ${focusClass}`}
                          >
                            <Trash2 size={15} />
                          </button>
                        </div>
                        <input
                          id={`invoice-line-desc-${line.id}`}
                          aria-label={t("Mô tả dòng {0}", {
                            0: index + 1,
                          })}
                          required
                          maxLength={300}
                          value={line.description}
                          onChange={(event) =>
                            setInvoiceLines((lines) =>
                              lines.map((item) =>
                                item.id === line.id
                                  ? {
                                      ...item,
                                      description: event.target.value,
                                    }
                                  : item,
                              ),
                            )
                          }
                          placeholder={t("Hàng hóa hoặc dịch vụ")}
                          className={`${inputClass} w-full text-[14px]`}
                        />
                      </div>
                      <div className="grid grid-cols-2 items-end gap-2.5 sm:grid-cols-[minmax(62px,0.75fr)_minmax(108px,1.4fr)_minmax(70px,0.85fr)_minmax(96px,1.05fr)_auto]">
                        <label className="flex min-w-0 flex-col justify-between text-[13px] text-slate-500">
                          <span className="truncate whitespace-nowrap" title={t("Số lượng")}>
                            {t("Số lượng")}
                          </span>
                          <input
                            aria-label={t("Số lượng dòng {0}", {
                              0: index + 1,
                            })}
                            type="number"
                            required
                            min="0.01"
                            max="1000000"
                            step="0.01"
                            value={line.quantity}
                            onChange={(event) =>
                              setInvoiceLines((lines) =>
                                lines.map((item) =>
                                  item.id === line.id
                                    ? {
                                        ...item,
                                        quantity: event.target.value,
                                      }
                                    : item,
                                ),
                              )
                            }
                            className={`${inputClass} mt-1.5 text-[14px]`}
                          />
                        </label>
                        <label className="flex min-w-0 flex-col justify-between text-[13px] text-slate-500">
                          <span className="truncate whitespace-nowrap" title={t("Đơn giá (chưa MVA)")}>
                            {t("Đơn giá (chưa MVA)")}
                          </span>
                          <input
                            aria-label={t("Đơn giá dòng {0}", {
                              0: index + 1,
                            })}
                            type="number"
                            required
                            min="0"
                            max="999999999"
                            step="0.01"
                            value={line.unitPrice}
                            onChange={(event) =>
                              setInvoiceLines((lines) =>
                                lines.map((item) =>
                                  item.id === line.id
                                    ? {
                                        ...item,
                                        unitPrice: event.target.value,
                                      }
                                    : item,
                                ),
                              )
                            }
                            className={`${inputClass} mt-1.5 text-[14px]`}
                          />
                        </label>
                        <label className="flex min-w-0 flex-col justify-between text-[13px] text-slate-500">
                          <span className="truncate whitespace-nowrap" title={t("Giảm giá (%)")}>
                            {t("Giảm giá (%)")}
                          </span>
                          <input
                            aria-label={t("Giảm giá dòng {0}", { 0: index + 1 })}
                            type="number"
                            min="0"
                            max="100"
                            step="0.01"
                            value={line.discountPercent ?? "0"}
                            onChange={(event) => setInvoiceLines((lines) => lines.map((item) => item.id === line.id ? { ...item, discountPercent: event.target.value } : item))}
                            className={`${inputClass} mt-1.5 text-[14px]`}
                          />
                        </label>
                        <label className="flex min-w-0 flex-col justify-between text-[13px] text-slate-500">
                          <span className="truncate whitespace-nowrap" title={t("MVA")}>
                            {t("MVA")}
                          </span>
                          <select
                            aria-label={t("MVA dòng {0}", {
                              0: index + 1,
                            })}
                            disabled={!companyVATRegistered}
                            value={line.vatRate}
                            onChange={(event) =>
                              setInvoiceLines((lines) =>
                                lines.map((item) =>
                                  item.id === line.id
                                    ? {
                                        ...item,
                                        vatRate: Number(event.target.value),
                                      }
                                    : item,
                                ),
                              )
                            }
                            className={`${inputClass} mt-1.5 text-[14px]`}
                          >
                            {[25, 15, 12, 0].map((rate) => (
                              <option key={rate} value={rate}>
                                {rate ? `${rate} %` : t("Ingen MVA")}
                              </option>
                            ))}
                          </select>
                        </label>
                        <div className="col-span-2 flex min-w-[88px] flex-col justify-between text-right sm:col-span-1">
                          <p className="truncate whitespace-nowrap text-[13px] text-slate-400">
                            {t("Thành tiền")}
                          </p>
                          <p className="mt-1.5 flex h-[38px] items-center justify-end whitespace-nowrap text-[14px] font-medium tabular-nums text-slate-700">
                            {money(invoiceSummary.lines[index].netOre / 100, 2)}
                          </p>
                        </div>
                      </div>
                      <label className="block text-[13px] font-medium text-slate-700">
                        {t("Inntektskonto")}
                        <AccountSelect
                          language={selectedLanguage}
                          value={line.account}
                          onChange={(code) => {
                            const account = allAvailableAccounts.find(
                              (item) => item.code === code,
                            );
                            setInvoiceLines((lines) =>
                              lines.map((item) =>
                                item.id === line.id
                                  ? {
                                      ...item,
                                      account: code,
                                      vatRate: companyVATRegistered
                                        ? (account?.defaultVAT ?? 25)
                                        : 0,
                                    }
                                  : item,
                              ),
                            );
                          }}
                          accounts={chartOfAccounts && chartOfAccounts.length > 0 ? chartOfAccounts : allAvailableAccounts}
                          kind="income"
                          className="mt-1.5"
                          ariaLabel={t("Tài khoản doanh thu dòng {0}", {
                            0: index + 1,
                          })}
                        />
                      </label>
                    </div>
                  ))}
                </div>
                <div className="flex flex-wrap items-start justify-between gap-5 border-t border-slate-100 bg-slate-50/50 p-5 sm:p-6">
                  <button
                    type="button"
                    onClick={() => {
                      const account = accounts.find(
                        (item) => item.kind === "income",
                      );
                      setInvoiceLines((lines) => [
                        ...lines,
                        {
                          id: crypto.randomUUID(),
                          description: "",
                          quantity: "1",
                          unitPrice: "",
                          discountPercent: "0",
                          account: account?.code ?? "",
                          vatRate: companyVATRegistered
                            ? (account?.defaultVAT ?? 0)
                            : 0,
                        },
                      ]);
                    }}
                    className={`${secondaryButtonClass} ${focusClass}`}
                  >
                    <Plus size={14} />
                    {t("Thêm dòng")}
                  </button>
                  <dl className="ml-auto w-60 max-w-full space-y-3 text-[14px]">
                    <div className="flex justify-between gap-4 text-slate-500">
                      <dt>{t("Tiền chưa MVA")}</dt>
                      <dd className="tabular-nums">
                        {money(invoiceSummary.netOre / 100, 2)}
                      </dd>
                    </div>
                    <div className="flex justify-between gap-4 text-slate-500">
                      <dt>{t("MVA")}</dt>
                      <dd className="tabular-nums">
                        {money(invoiceSummary.vatOre / 100, 2)}
                      </dd>
                    </div>
                    <div className="flex justify-between gap-4 border-t border-slate-200 pt-3 font-semibold text-slate-900">
                      <dt>{t("Tổng thanh toán")}</dt>
                      <dd className="tabular-nums">
                        {money(invoiceSummary.grossOre / 100, 2)}
                      </dd>
                    </div>
                  </dl>
                </div>
              </section>
            ) : (
              <>
                {" "}
                <section className={`${cardClass} p-5 sm:p-6`}>
                  <div className="mb-5 flex items-center justify-between">
                    <h2 className="text-[16px] font-semibold text-slate-900">
                      {isInvoiceEditor ? t("Nội dung hóa đơn") : t("Chi phí")}
                    </h2>
                    <span className="rounded-md bg-slate-50 px-2 py-1 text-[12px] text-slate-500">
                      {currency}
                    </span>
                  </div>
                  {editorField(t("Nội dung"), "description", {
                    placeholder: t("Mô tả hàng hóa hoặc dịch vụ"),
                    maxLength: 300,
                  })}
                  <div className="mt-4 grid gap-4 sm:grid-cols-[minmax(0,1fr)_105px]">
                    <div className="min-w-0">
                      <label className="block text-[13px] font-medium text-slate-500 mb-2">
                        {isInvoiceEditor
                          ? t("Tài khoản doanh thu")
                          : t("Kostnadskonto")}
                      </label>
                      <AccountSelect
                        language={selectedLanguage}
                        kind={isInvoiceEditor ? "income" : "expense"}
                        accounts={chartOfAccounts && chartOfAccounts.length > 0 ? chartOfAccounts : allAvailableAccounts}
                        value={editor.account}
                        onChange={(code, account) => {
                          setEditor((previous) => ({
                            ...previous,
                            account: code,
                            vat: companyVATRegistered
                              ? (account?.defaultVAT ?? 0)
                              : 0,
                          }));
                        }}
                        placeholder={
                          isInvoiceEditor
                            ? t("Tài khoản doanh thu")
                            : t("Kostnadskonto")
                        }
                        ariaLabel={
                          isInvoiceEditor
                            ? t("Tài khoản doanh thu")
                            : t("Kostnadskonto")
                        }
                        onOpenGuide={() => navigate("account-guide")}
                      />
                    </div>
                    <label className="block text-[13px] font-medium text-slate-500">
                      {t("MVA")}
                      <select
                        aria-label={t("MVA")}
                        value={editor.vat}
                        disabled={!companyVATRegistered}
                        onChange={(event) =>
                          setEditor((previous) => ({
                            ...previous,
                            vat: Number(event.target.value),
                          }))
                        }
                        className={`${inputClass} mt-2 text-[14px]`}
                      >
                        {[25, 15, 12, 0].map((rate) => (
                          <option key={rate} value={rate}>
                            {rate ? `${rate} %` : t("Ingen MVA")}
                          </option>
                        ))}
                      </select>
                    </label>
                  </div>
                  <div className="mt-4 grid gap-4 sm:grid-cols-2">
                    {editorField(
                      t("Tổng tiền gồm MVA ({0})", {
                        0: currency,
                      }),
                      "amount",
                      {
                        type: "number",
                        min: "0.01",
                        step: "0.01",
                        inputMode: "decimal",
                        required: true,
                        placeholder: "0,00",
                      },
                    )}
                    <div className="rounded-lg bg-slate-50 px-4 py-3">
                      <p className="text-[12px] text-slate-400">
                        {t("Tiền chưa MVA")}
                      </p>
                      <p className="mt-1.5 text-[16px] font-medium tabular-nums text-slate-700">
                        {money(netAmount, 2)}
                      </p>
                    </div>
                  </div>
                  <div className="mt-5 flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 pt-4">
                    <span className="text-[14px] text-slate-400">
                      MVA: {money(Number(editor.amount || 0) - netAmount, 2)}
                    </span>
                    <span className="text-[16px] font-semibold tabular-nums text-slate-900">
                      {t("Tổng:")} {money(Number(editor.amount || 0), 2)}
                    </span>
                  </div>
                </section>
              </>
            )}
            {isInvoiceEditor && (
              <section className={`${cardClass} space-y-4 p-5 sm:p-6`}>
                <h2 className="text-[16px] font-semibold text-slate-900">
                  {t("Nội dung PDF")}
                </h2>
                <div className="grid gap-4 sm:grid-cols-2">
                  <label className="text-[13px] text-slate-500">
                    {t("Ngôn ngữ hóa đơn PDF")}
                    <select
                      aria-label={t("Ngôn ngữ hóa đơn PDF")}
                      value={pdfLanguage}
                      onChange={(event) => setPdfLanguage(event.target.value)}
                      className={`${inputClass} mt-2 text-[14px]`}
                    >
                      <option value="no">Norsk</option>
                      <option value="en">English</option>
                    </select>
                  </label>
                  <div className="rounded-lg bg-slate-50 px-4 py-3">
                    <p className="text-[12px] text-slate-400">
                      {t("Tài khoản nhận thanh toán")}
                    </p>
                    <p className="mt-2 text-[14px] text-slate-600">
                      {companyOverride?.bankAccount || companyDetails.bankAccount
                        ? formatBankAccountNumber(
                            companyOverride?.bankAccount || companyDetails.bankAccount,
                          )
                        : t("Chưa cấu hình")}
                    </p>
                  </div>
                </div>
                <div className="rounded-xl border border-slate-200 p-4">
                  <p className="text-[14px] font-medium text-slate-800">{t("QR thanh toán (tùy chọn)")}</p>
                  <p className="mt-1.5 text-[13px] leading-6 text-slate-500">{t("Thêm ảnh QR từ Vipps hoặc nhà cung cấp thanh toán. Kiểm tra đúng người nhận, số tiền và mã hóa đơn.")}</p>
                  <div className="mt-3 flex flex-wrap items-center gap-4">
                    {editor.paymentQRCode?.name && <img src={editor.paymentQRCode.url} alt={t("QR thanh toán")} className="size-28 rounded-lg border border-slate-100 bg-surface object-contain p-2" />}
                    <div className="min-w-0 flex-1">
                      {editor.paymentQRCode?.name && <p className="mb-3 break-words text-[13px] text-slate-600">{editor.paymentQRCode.name}</p>}
                      <label className={`${secondaryButtonClass} inline-flex cursor-pointer`}>
                        <UploadCloud size={14} />{t(editor.paymentQRCode?.name ? "Thay ảnh QR" : "Thêm ảnh QR")}
                        <input type="file" accept="image/png,image/jpeg" aria-label={t("Thêm ảnh QR")} className="sr-only" onChange={async event=>{
                          const file=event.target.files?.[0];event.target.value="";if(!file)return;
                          if(!['image/png','image/jpeg'].includes(file.type)||file.size>2*1024*1024){setToast("Ảnh QR phải là PNG hoặc JPEG, tối đa 2 MB.");return;}
                          const url=URL.createObjectURL(file);objectURLs.current.add(url);
                          const image=new Image();image.src=url;
                          try{await image.decode();if(image.naturalWidth>4096||image.naturalHeight>4096)throw new Error();setEditor(previous=>({...previous,paymentQRCode:{id:crypto.randomUUID(),name:file.name,size:file.size,type:file.type,file,url}}));}
                          catch{URL.revokeObjectURL(url);setToast("Không đọc được ảnh QR hoặc ảnh lớn hơn 4096 × 4096 pixel.");}
                        }} />
                      </label>
                      {editor.paymentQRCode?.name && <button type="button" onClick={()=>setEditor(previous=>({...previous,paymentQRCode:null}))} className="ml-3 text-[13px] text-rose-600 hover:underline">{t("Xóa QR")}</button>}
                    </div>
                  </div>
                  <p className="mt-3 text-[12px] leading-5 text-slate-400">{t("QR xuất hiện trong cả 3 mẫu PDF. Tải ảnh lên không tự đánh dấu hóa đơn đã thanh toán.")}</p>
                </div>
                {editorField(t("Ghi chú trên hóa đơn"), "note", {
                  maxLength: 2000,
                  placeholder: t(
                    "Thông tin bổ sung hoặc lời nhắn cho khách hàng",
                  ),
                })}
                <p className="text-[13px] leading-6 text-slate-400">
                  {t(
                    "PDF nháp có dấu UTKAST. Số hóa đơn chính thức được cấp khi phát hành.",
                  )}
                </p>
              </section>
            )}
            <section className={`${cardClass} p-5 sm:p-6`}>
              <h2 className="mb-4 text-[16px] font-semibold text-slate-900">
                {t("Thanh toán")}
              </h2>
              <label className="flex cursor-pointer items-center gap-2.5 text-[14px] text-slate-600">
                <input
                  type="checkbox"
                  checked={editor.paid}
                  onChange={(event) =>
                    setEditor((previous) => ({
                      ...previous,
                      paid: event.target.checked,
                    }))
                  }
                  className="size-4 rounded border-slate-300 accent-blue-600"
                />
                {isInvoiceEditor
                  ? t("Đã nhận thanh toán")
                  : t("Khoản mua này đã thanh toán")}
              </label>
              {editor.paid && (
                <div className="mt-5 grid gap-4 border-t border-slate-100 pt-5 sm:grid-cols-2">
                  {editorField(t("Ngày thanh toán"), "paymentDate", {
                    type: "date",
                    required: true,
                  })}
                  <label className="block text-[13px] font-medium text-slate-500">
                    {isInvoiceEditor
                      ? t("Nhận vào")
                      : t("Tài khoản thanh toán")}
                    <select
                      value={editor.paymentAccount}
                      onChange={(event) =>
                        setEditor((previous) => ({
                          ...previous,
                          paymentAccount: event.target.value,
                        }))
                      }
                      className={`${inputClass} mt-2 text-[14px]`}
                    >
                      {paymentAccounts.map(account=><option key={account.code} value={account.code}>{formatPaymentAccountOption(account, true)}</option>)}
                    </select>
                  </label>
                </div>
              )}
            </section>
          </div>
          <section
            className={`${cardClass} min-w-0 overflow-hidden xl:sticky xl:top-0`}
          >
            <div className="flex items-center gap-2.5 border-b border-slate-100 px-4 py-3.5">
              <Paperclip size={17} className="text-slate-400" />
              <h2 className="flex-1 text-[16px] font-semibold text-slate-900">
                {t("Chứng từ đính kèm")}
              </h2>
              <button
                type="button"
                onClick={() => setWidePdfPanel((w) => !w)}
                className="hidden xl:inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-slate-100 px-2.5 py-1 text-[12px] font-semibold text-slate-700 hover:text-slate-900 transition"
              >
                {widePdfPanel ? <Minimize2 size={12} /> : <Maximize2 size={12} />}
                <span>{widePdfPanel ? L("Standard bredde", "Standard width", "Độ rộng chuẩn") : L("Utvid PDF-bredde", "Widen PDF", "Mở rộng PDF")}</span>
              </button>
              <span className="rounded-md bg-slate-100 px-2 py-0.5 text-[12px] text-slate-500">
                {editorFiles.length}
              </span>
            </div>
            <div className="p-3.5">
              {uploadZone()}
              <div className="mt-2 divide-y divide-slate-100">
                {editorFiles.map((file) => fileRow(file))}
              </div>
              {!editorFiles.length && (
                <p className="pt-5 text-center text-[13px] leading-6 text-slate-400">
                  {t("Chọn tệp để đọc chứng từ ngay bên cạnh form.")}
                </p>
              )}
            </div>
            {previewFile && (
              <div className="border-t border-slate-100 bg-slate-50 p-1.5">
                <p
                  className="mb-1.5 truncate px-2 text-[12px] font-medium text-slate-500"
                  title={previewFile.name}
                >
                  {previewFile.name}
                </p>
                {previewFile.type === "application/pdf" ? (
                  <PDFPreview
                    url={previewFile.url}
                    title={previewFile.name}
                    language={selectedLanguage}
                    className="h-[740px] w-full"
                    onOpenExternal={() => handleOpenExternalFile(previewFile)}
                  />
                ) : (
                  <PreviewImage
                    src={previewFile.url}
                    name={previewFile.name}
                    rotation={previewRotationFor(previewFile)}
                    onRotate={() => rotatePreviewFile(previewFile)}
                    rotateLabel={L("Roter", "Rotate", "Xoay")}
                  />
                )}
              </div>
            )}
          </section>
        </div>
        <div className="sticky bottom-0 z-10 mt-6 flex flex-wrap items-center justify-between gap-3 rounded-xl border border-slate-200 bg-surface/95 px-5 py-4 backdrop-blur">
          <span className="text-[13px] text-slate-400">
            {t("Bản nháp · Chưa ghi sổ")}{onSaveEditorSession && autosaveStatus && <span className="ml-3 text-[12px] text-slate-400">{t(autosaveStatus==='saved'?'Đã lưu tạm trên Mac':autosaveStatus==='saving'?'Đang lưu tạm…':'Chưa lưu được')}</span>}
          </span>
          <div className="flex flex-wrap justify-end gap-2">
            <button
              type="button"
              onClick={goBack}
              className={`${secondaryButtonClass} ${focusClass}`}
            >
              {t("Hủy")}
            </button>
            <button
              type="submit"
              disabled={Boolean(duplicateDocument) || pdfBusy}
              className={`${primaryButtonClass} ${focusClass}`}
            >
              <Check size={14} />
              {t("Lưu bản nháp")}
            </button>
            {!isInvoiceEditor&&onPostPurchase&&<button type="button" onClick={event=>{if(event.currentTarget.form.reportValidity())saveDocumentDraft({preventDefault(){}},true)}} className={`${primaryButtonClass} ${focusClass}`}>{t("Ghi sổ mua hàng")}</button>}
            {isInvoiceEditor && (
              <>
                <button
                  type="button"
                  disabled={pdfBusy}
                  onClick={(event) =>
                    exportInvoicePDF("preview", event.currentTarget.form)
                  }
                  className={`${secondaryButtonClass} ${focusClass}`}
                >
                  <Eye size={14} />
                  {t("Xem trước PDF")}
                </button>
                <button
                  type="button"
                  disabled={pdfBusy}
                  onClick={(event) =>
                    exportInvoicePDF(
                      onIssueInvoice ? "issue" : "download",
                      event.currentTarget.form,
                    )
                  }
                  className={`${primaryButtonClass} ${focusClass}`}
                >
                  <Check size={14} />
                  {pdfBusy
                    ? t("Đang tạo PDF…")
                    : onIssueInvoice
                      ? t("Phát hành")
                      : t("Tải PDF nháp")}
                </button>
              </>
            )}
          </div>
        </div>
      </form>
    </>
  );
  const renderPurchaseSubNav = () => null;

  const renderPurchasesOverview = () => {
    const purchaseRecords = allTransactions.filter((item) => {
      if (item.type !== "expense") return false;
      if (item.status === "draft") {
        return Boolean(
          (item.partnerName && item.partnerName.trim()) ||
          (item.name && item.name.trim()) ||
          Number(item.amount) > 0 ||
          (item.reference && item.reference.trim()) ||
          (item.files && item.files.length)
        );
      }
      return item.source === "purchase";
    });
    const purchaseInboxQueue = (inboxFiles ?? attachmentQueue).filter(
      (file) => (file.kind ?? "purchase") === "purchase"
    );
    const pendingPayables = payables;
    const overduePayables = pendingPayables.filter((p) => p.urgent || (p.dueDate && p.dueDate <= dateAfter(0)));

    let filteredRecords = purchaseRecords.filter(matchesQuery);
    if (route === "purchase-open") {
      filteredRecords = filteredRecords.filter((item) => item.status === "pending" || pendingPayables.some((p) => p.id === item.id || p.id === item.journalID));
    } else if (route === "purchase-drafts") {
      filteredRecords = filteredRecords.filter((item) => item.status === "draft");
    } else if (statusFilter === "pending") {
      filteredRecords = filteredRecords.filter((item) => item.status === "pending");
    } else if (statusFilter === "draft") {
      filteredRecords = filteredRecords.filter((item) => item.status === "draft");
    } else if (statusFilter === "overdue") {
      filteredRecords = filteredRecords.filter((item) => item.status === "pending" && item.dueDate && item.dueDate <= dateAfter(0));
    } else if (statusFilter === "approved") {
      filteredRecords = filteredRecords.filter((item) => item.status === "approved");
    }

    const title = route === "purchase-open"
      ? t("Chưa thanh toán")
      : route === "purchase-drafts"
        ? t("Bản nháp mua hàng")
        : t("Tổng quan mua hàng");

    const subtitle = route === "purchase-open"
      ? t("Các khoản mua chưa thanh toán cần chi trả đúng hạn.")
      : route === "purchase-drafts"
        ? t("Các bản nháp mua hàng chưa ghi sổ.")
        : t("Nhận chứng từ, quản lý chi phí và theo dõi các khoản phải trả.");

    return (
      <>
        {pageHeading(
          title,
          subtitle,
          <div className="flex flex-wrap items-center gap-2">
            <button
              onClick={() => navigate("purchase-inbox")}
              className={`${secondaryButtonClass} ${focusClass}`}
            >
              <Inbox size={15} />
              {t("Chứng từ chờ xử lý")}
              {Boolean(counters["purchase-inbox"]) && (
                <span className="rounded-full bg-blue-100 px-1.5 py-0.5 text-[12px] font-bold text-blue-700">
                  {counters["purchase-inbox"]}
                </span>
              )}
            </button>
            <button
              onClick={() => createDocument("voucher")}
              className={`${primaryButtonClass} ${focusClass}`}
            >
              <Plus size={15} />
              {t("Mua hàng mới")}
            </button>
          </div>
        )}

        {purchaseInboxQueue.length > 0 && route === "purchases" && (
          <div className="mb-6 flex flex-wrap items-center justify-between gap-4 rounded-xl border border-blue-200 bg-blue-50/70 p-4 text-blue-900 shadow-sm">
            <div className="flex items-center gap-3">
              <span className="flex size-10 shrink-0 items-center justify-center rounded-lg bg-blue-600 text-white">
                <Inbox size={20} />
              </span>
              <div>
                <p className="text-[14px] font-semibold text-blue-950">
                  {t("Bạn có {0} chứng từ trong hộp thư chờ xử lý.", { 0: purchaseInboxQueue.length })}
                </p>
                <p className="mt-0.5 text-[13px] text-blue-700">
                  {t("Tải lên hóa đơn, biên lai để ghi sổ sau hoặc tạo mua hàng ngay lập tức.")}
                </p>
              </div>
            </div>
            <button
              onClick={() => navigate("purchase-inbox")}
              className="inline-flex items-center gap-1.5 rounded-lg bg-blue-600 px-3.5 py-2 text-[13px] font-medium text-white hover:bg-blue-700 transition shadow-sm"
            >
              {t("Xử lý ngay")}
              <ArrowRight size={14} />
            </button>
          </div>
        )}

        <div className="mb-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {smallMetric(
            selectedLanguage === "vi" ? "Chi phí thuần (Netto KQKD)" : "Driftskostnader (Netto ekskl. mva)",
            money(financialData.expenses),
            ShoppingCart,
            "blue"
          )}
          {smallMetric(
            selectedLanguage === "vi"
              ? `Tổng chứng từ mua (${purchaseRecords.filter((r) => r.status !== "draft" && r.status !== "reversed").length} bilag)`
              : `Bokførte kjøp inkl. mva (${purchaseRecords.filter((r) => r.status !== "draft" && r.status !== "reversed").length} bilag)`,
            money(
              purchaseRecords
                .filter((r) => r.status !== "draft" && r.status !== "reversed")
                .reduce((sum, r) => sum + Math.abs(Number(r.totalAmount ?? r.amount ?? 0)), 0)
            ),
            FileText,
            "slate"
          )}
          {smallMetric(
            t("Chưa thanh toán"),
            money(pendingPayables.reduce((total, item) => total + (item.amount || 0), 0)),
            Wallet,
            pendingPayables.length ? "amber" : "blue"
          )}
          {smallMetric(
            t("Đã quá hạn"),
            money(overduePayables.reduce((total, item) => total + (item.amount || 0), 0)),
            AlertCircle,
            overduePayables.length ? "rose" : "slate"
          )}
        </div>

        <section className={`${cardClass} overflow-hidden`}>
          <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-100 p-5 sm:p-6">
            <div>
              <h2 className="text-[16px] font-semibold text-slate-900">
                {title}
              </h2>
              <p className="mt-1.5 text-[13px] text-slate-400">
                {filteredRecords.length} {t("chứng từ ·")} {currentYear}
              </p>
            </div>
            <div className="w-full sm:w-auto">
              {searchField(t("Tìm theo tên nhà cung cấp, số hóa đơn..."))}
            </div>
          </div>

          {route === "purchases" && (
            <div className="border-b border-slate-100 px-5 py-3 sm:px-6">
              {filterTabs([
                ["all", t("Tất cả"), purchaseRecords.length],
                ["pending", t("Chưa thanh toán"), pendingPayables.length],
                ["overdue", t("Đã quá hạn"), overduePayables.length],
                ["approved", t("Đã thanh toán"), purchaseRecords.filter((r) => r.status === "approved").length],
                ["draft", t("Bản nháp"), purchaseRecords.filter((r) => r.status === "draft").length],
              ])}
            </div>
          )}

          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse text-[14px]">
              <thead>
                <tr className="border-b border-slate-200 bg-slate-50/75 text-[12px] font-medium text-slate-500 uppercase tracking-wider">
                  <th className="py-3.5 px-5 sm:px-6">{t("Ngày")}</th>
                  <th className="py-3.5 px-4">{t("Nhà cung cấp")}</th>
                  <th className="py-3.5 px-4">{t("Số HĐ / Tham chiếu")}</th>
                  <th className="py-3.5 px-4">{t("Hạn thanh toán")}</th>
                  <th className="py-3.5 px-4">{t("Trạng thái")}</th>
                  <th className="py-3.5 px-4 text-right">{t("Số tiền")}</th>
                  <th className="py-3.5 px-5 sm:px-6 text-right">{t("Thao tác")}</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {filteredRecords.map((item) => {
                  const isDraft = item.status === "draft";
                  const isReversed = item.status === "reversed";
                  const isUnpaid = !isDraft && !isReversed && (item.status === "pending" || pendingPayables.some((p) => p.id === item.id || p.id === item.journalID || p.id === item.purchaseID));
                  const isOverdue = isUnpaid && item.dueDate && item.dueDate <= dateAfter(0);
                  const statusStyle = isReversed
                    ? { label: "Đã hoàn tác", className: "bg-slate-100 text-slate-600 ring-slate-500/10" }
                    : isOverdue
                      ? { label: "Đã quá hạn", className: "bg-rose-50 text-rose-700 ring-rose-600/20" }
                      : isUnpaid
                        ? { label: "Chưa thanh toán", className: "bg-amber-50 text-amber-800 ring-amber-600/20" }
                        : isDraft
                          ? { label: "Bản nháp", className: "bg-slate-100 text-slate-600 ring-slate-500/10" }
                          : { label: "Đã thanh toán", className: "bg-emerald-50 text-emerald-700 ring-emerald-600/20" };

                  return (
                    <tr
                      key={item.id}
                      onClick={() => openTransaction(item)}
                      className="hover:bg-slate-50/70 transition-colors group cursor-pointer"
                    >
                      <td className="py-3.5 px-5 sm:px-6 whitespace-nowrap text-slate-600 tabular-nums">
                        {dateLabel(item.date)}
                      </td>
                      <td className="py-3.5 px-4 font-medium text-slate-900">
                        {item.partnerName || (item.name?.startsWith("Kjøp fra ") ? item.name.replace(/^Kjøp fra\s+/i, "") : item.name) || "–"}
                      </td>
                      <td className="py-3.5 px-4 text-slate-500">
                        {item.reference || item.invoiceNumber || "–"}
                      </td>
                      <td className="py-3.5 px-4 text-slate-500 tabular-nums">
                        {item.dueDate ? dateLabel(item.dueDate) : "–"}
                      </td>
                      <td className="py-3.5 px-4 whitespace-nowrap">
                        <span className={`inline-flex items-center rounded-md px-2 py-0.5 text-[12px] font-medium ring-1 ring-inset ${statusStyle.className}`}>
                          {t(statusStyle.label)}
                        </span>
                      </td>
                      <td className="py-3.5 px-4 text-right font-semibold text-slate-900 tabular-nums whitespace-nowrap">
                        {money(item.amount || item.totalAmount || 0)}
                      </td>
                      <td className="py-3.5 px-5 sm:px-6 text-right whitespace-nowrap">
                        <div className="flex items-center justify-end gap-1.5">
                          {isUnpaid && (
                            <button
                              onClick={(e) => { e.stopPropagation(); openPaymentModal(item); }}
                              className="inline-flex items-center gap-1 rounded-lg bg-blue-50 px-2.5 py-1.5 text-[12px] font-semibold text-blue-700 hover:bg-blue-100 transition"
                            >
                              <Wallet size={13} />
                              {t("Ghi nhận thanh toán")}
                            </button>
                          )}
                          {isDraft && (
                            <>
                              <button
                                onClick={(e) => { e.stopPropagation(); createDocument("voucher", item); }}
                                className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-surface px-2.5 py-1.5 text-[12px] font-medium text-slate-700 hover:bg-slate-50 transition"
                              >
                                <Pencil size={13} />
                                {t("Tiếp tục soạn")}
                              </button>
                              <button
                                onClick={(e) => { e.stopPropagation(); setDialog({ type: "delete-draft", data: item, title: t("Xóa bản nháp") }); }}
                                className="rounded-lg p-1.5 text-slate-400 hover:bg-rose-50 hover:text-rose-600 transition"
                                title={t("Xóa bản nháp")}
                              >
                                <Trash2 size={13} />
                              </button>
                            </>
                          )}
                          <button
                            onClick={(e) => { e.stopPropagation(); openTransaction(item); }}
                            className="rounded-lg p-1.5 text-slate-400 hover:bg-slate-100 hover:text-slate-700 transition"
                            title={t("Xem chi tiết")}
                          >
                            <Eye size={15} />
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>

          {!filteredRecords.length &&
            emptyState(
              query ? t("Không tìm thấy chứng từ") : t("Không có chứng từ nào phù hợp"),
              query ? t("Thử tên công ty, số hóa đơn hoặc từ khóa khác.") : t("Các chứng từ phù hợp sẽ xuất hiện tại đây."),
              Search
            )}
        </section>
      </>
    );
  };

  const renderPurchaseInbox = () => {
    const purchaseInboxQueue = (inboxFiles ?? attachmentQueue).filter(
      (file) => (file.kind ?? "purchase") === "purchase"
    );

    return (
      <>
        {pageHeading(
          t("Chứng từ chờ xử lý"),
          t("Tải lên hóa đơn, biên lai để ghi sổ sau hoặc tạo mua hàng ngay lập tức."),
          <button
            onClick={() => createDocument("voucher")}
            className={`${primaryButtonClass} ${focusClass}`}
          >
            <Plus size={15} />
            {t("Mua hàng mới")}
          </button>
        )}

        <section className={`${cardClass} mb-6 p-5 sm:p-6`}>
          <div className="mb-4">
            <h2 className="text-[16px] font-semibold text-slate-900">{t("Tải lên chứng từ mới")}</h2>
            <p className="mt-1 text-[13px] text-slate-400">{t("Kéo thả hoặc tải lên tệp PDF hoặc ảnh hóa đơn vào hộp thư để ghi sổ sau.")}</p>
          </div>
          {uploadZone(true)}
          {inboxBulkBar(purchaseInboxQueue)}
          <div className="divide-y divide-slate-100">
            {purchaseInboxQueue.map((file) => fileRow(file, true))}
          </div>

          {!purchaseInboxQueue.length && (
            <div className="mt-8 text-center py-10">
              <div className="mx-auto flex size-12 items-center justify-center rounded-full bg-slate-100 text-slate-400">
                <Inbox size={24} />
              </div>
              <p className="mt-3 text-[15px] font-medium text-slate-700">{t("Hộp chứng từ đang trống")}</p>
              <p className="mt-1 text-[13px] text-slate-400">{t("Kéo thả hoặc tải lên tệp PDF hoặc ảnh hóa đơn vào hộp thư để ghi sổ sau.")}</p>
            </div>
          )}
        </section>
      </>
    );
  };

  const renderSalesInbox = () => {
    const saleInboxQueue = (inboxFiles ?? attachmentQueue).filter(
      (file) => (file.kind ?? "sale") === "sale"
    );

    return (
      <>
        {renderSalesSubNav()}
        {pageHeading(
          t("Chứng từ chờ xử lý"),
          t("Hộp thư chứng từ bán hàng để ghi sổ sau hoặc tạo hóa đơn mới."),
          <button
            onClick={() => createDocument("invoice")}
            className={`${primaryButtonClass} ${focusClass}`}
          >
            <Plus size={15} />
            {t("Hóa đơn mới")}
          </button>
        )}

        <section className={`${cardClass} mb-6 p-5 sm:p-6`}>
          <div className="mb-4">
            <h2 className="text-[16px] font-semibold text-slate-900">{t("Tải lên chứng từ mới")}</h2>
            <p className="mt-1 text-[13px] text-slate-400">{t("Kéo thả hoặc tải lên tệp PDF hoặc ảnh hóa đơn vào hộp thư để ghi sổ sau.")}</p>
          </div>
          {uploadZone(true)}
          {inboxBulkBar(saleInboxQueue)}
          <div className="divide-y divide-slate-100">
            {saleInboxQueue.map((file) => fileRow(file, true))}
          </div>

          {!saleInboxQueue.length && (
            <div className="mt-8 text-center py-10">
              <div className="mx-auto flex size-12 items-center justify-center rounded-full bg-slate-100 text-slate-400">
                <Inbox size={24} />
              </div>
              <p className="mt-3 text-[15px] font-medium text-slate-700">{t("Hộp chứng từ đang trống")}</p>
              <p className="mt-1 text-[13px] text-slate-400">{t("Kéo thả hoặc tải lên tệp PDF hoặc ảnh hóa đơn vào hộp thư để ghi sổ sau.")}</p>
            </div>
          )}
        </section>
      </>
    );
  };

  const renderPurchaseEditor = () => {
    return (
      <>
        {renderPurchaseSubNav()}
        {pageHeading(
          editor.existing ? t("Sửa bản nháp mua hàng") : t("Mua hàng mới"),
          t("Ghi nhận hóa đơn mua, phiếu chi hoặc chi phí kinh doanh."),
          <button
            onClick={() => navigate("purchases")}
            className={`${secondaryButtonClass} ${focusClass}`}
          >
            <ArrowLeft size={14} />
            {t("Quay lại tổng quan")}
          </button>
        )}

        <form id="purchase-editor" onSubmit={(e) => saveDocumentDraft(e, false)}>
          <div className={`grid min-w-0 items-start gap-6 ${widePdfPanel ? "xl:grid-cols-[minmax(0,5fr)_minmax(0,7fr)]" : "xl:grid-cols-[minmax(0,11fr)_minmax(0,10fr)]"}`}>
            <div className="min-w-0 space-y-6">
              <section className={`${cardClass} p-5 sm:p-6`}>
                <h2 className="mb-4 text-[16px] font-semibold text-slate-900">
                  {t("Thông tin mua hàng")}
                </h2>
                <div className="mb-4 flex flex-wrap items-end gap-3">
                  <div className="min-w-0 flex-1">
                    {editorField(t("Nhà cung cấp"), "name", {
                      required: true,
                      maxLength: 160,
                      placeholder: t("Chọn hoặc nhập tên đối tượng"),
                      list: "purchase-suppliers-list",
                    })}
                    <datalist id="purchase-suppliers-list">
                      {contacts
                        .filter((contact) => contact.type === "Nhà cung cấp")
                        .map((contact) => (
                          <option key={contact.name} value={contact.name} />
                        ))}
                    </datalist>
                  </div>
                  <button
                    type="button"
                    onClick={() =>
                      setDialog({
                        type: "contact",
                        title: t("Thêm nhà cung cấp"),
                        contactType: "Nhà cung cấp",
                        forEditor: true,
                      })
                    }
                    className={`${secondaryButtonClass} ${focusClass}`}
                  >
                    <Plus size={14} />
                    {t("Thêm mới")}
                  </button>
                  {(() => {
                    // FIX3-I (Kjøp side): same quick-edit / save-to-list
                    // affordances as the invoice editor's name row.
                    const matched = findEditorContact("Nhà cung cấp");
                    if (matched) {
                      const editLabel = L("Rediger leverandør", "Edit supplier", "Sửa nhà cung cấp");
                      return (
                        <button
                          type="button"
                          onClick={() => openEditorContactEdit(matched, "Nhà cung cấp")}
                          className={`${secondaryButtonClass} ${focusClass}`}
                          title={editLabel}
                          aria-label={editLabel}
                        >
                          <Pencil size={14} />
                        </button>
                      );
                    }
                    if ((editor.name || "").trim()) {
                      return (
                        <button
                          type="button"
                          onClick={() => saveEditorContactToList("Nhà cung cấp")}
                          className={`${secondaryButtonClass} ${focusClass}`}
                        >
                          <UserPlus size={14} />
                          {L("Lagre i leverandørlisten", "Save to supplier list", "Lưu vào danh sách nhà cung cấp")}
                        </button>
                      );
                    }
                    return null;
                  })()}
                </div>
                <div className="grid gap-4 sm:grid-cols-2">
                  {editorField(t("Ngày hóa đơn"), "date", {
                    type: "date",
                    required: true,
                  })}
                  {editorField(t("Hạn thanh toán"), "dueDate", {
                    type: "date",
                    required: true,
                  })}
                  {editorField(t("Số HĐ của NCC"), "reference", {
                    placeholder: t("Ví dụ: LEV-0842"),
                    maxLength: 80,
                  })}
                  {editorField(t("KID-nummer"), "kidNumber", {
                    placeholder: t("KID-nummer"),
                    maxLength: 80,
                  })}
                </div>
              </section>

              <section className={`${cardClass} p-5 sm:p-6`}>
                <div className="mb-4 flex flex-wrap items-center justify-between gap-3 border-b border-slate-100 pb-3">
                  <div>
                    <h2 className="text-[16px] font-semibold text-slate-900">{t("Chi tiết dòng chi phí")}</h2>
                    <p className="mt-0.5 text-[13px] text-slate-400">
                      {purchaseGrossMode ? t("Đơn giá đã gồm MVA") : t("Đơn giá chưa MVA")} · {currency}
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={() => setPurchaseGrossMode(!purchaseGrossMode)}
                    className="rounded-lg border border-slate-200 bg-surface px-3 py-1.5 text-[12px] font-medium text-slate-700 hover:bg-slate-50 transition"
                  >
                    {purchaseGrossMode ? t("Chuyển sang chưa MVA") : t("Chuyển sang gồm MVA")}
                  </button>
                </div>

                <div className="space-y-4">
                  {purchaseLines.map((line, index) => (
                    <div key={line.id} className="rounded-xl border border-slate-100 bg-slate-50/50 p-4 space-y-3">
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-[12px] font-semibold text-slate-500">
                          {t("Dòng {0}", { 0: index + 1 })}
                        </span>
                        <button
                          type="button"
                          disabled={purchaseLines.length === 1}
                          onClick={() =>
                            setPurchaseLines((lines) => lines.filter((l) => l.id !== line.id))
                          }
                          className="rounded-lg p-1.5 text-slate-400 hover:bg-rose-50 hover:text-rose-600 disabled:opacity-30 transition"
                          title={t("Xóa dòng")}
                        >
                          <Trash2 size={14} />
                        </button>
                      </div>
                      <div>
                        <label className="block text-[13px] font-medium text-slate-600">
                          {t("Mô tả chi phí")}
                          <input
                            required
                            maxLength={300}
                            value={line.description}
                            onChange={(e) =>
                              setPurchaseLines((lines) =>
                                lines.map((l) => (l.id === line.id ? { ...l, description: e.target.value } : l))
                              )
                            }
                            placeholder={t("Mô tả hàng hóa hoặc dịch vụ")}
                            className={`${inputClass} mt-1 text-[14px]`}
                          />
                        </label>
                      </div>
                      <div className="grid items-end gap-3 sm:grid-cols-[minmax(0,1fr)_115px_150px]">
                        <label className="flex min-w-0 flex-col justify-between text-[13px] font-medium text-slate-700">
                          <span className="truncate whitespace-nowrap" title={t("Kostnadskonto")}>
                            {t("Kostnadskonto")}
                          </span>
                          <AccountSelect
                            language={selectedLanguage}
                            value={line.account}
                            onChange={(code) => {
                              const acc = allAvailableAccounts.find((a) => a.code === code);
                              setPurchaseLines((lines) =>
                                lines.map((l) =>
                                  l.id === line.id
                                    ? {
                                        ...l,
                                        account: code,
                                        vatRate: companyVATRegistered ? (acc?.defaultVAT ?? 25) : 0,
                                      }
                                    : l
                                )
                              );
                            }}
                            accounts={chartOfAccounts && chartOfAccounts.length > 0 ? chartOfAccounts : allAvailableAccounts}
                            kind="expense"
                            className="mt-1"
                            ariaLabel={t("Tài khoản chi phí")}
                          />
                        </label>
                        <label className="flex min-w-0 flex-col justify-between text-[13px] font-medium text-slate-600">
                          <span className="truncate whitespace-nowrap" title={t("MVA")}>
                            {t("MVA")}
                          </span>
                          <select
                            disabled={!companyVATRegistered}
                            value={line.vatRate}
                            onChange={(e) =>
                              setPurchaseLines((lines) =>
                                lines.map((l) =>
                                  l.id === line.id ? { ...l, vatRate: Number(e.target.value) } : l
                                )
                              )
                            }
                            className={`${inputClass} mt-1 text-[14px]`}
                          >
                            {[25, 15, 12, 0].map((rate) => (
                              <option key={rate} value={rate}>
                                {rate ? `${rate} %` : t("Ingen MVA")}
                              </option>
                            ))}
                          </select>
                        </label>
                        <label className="flex min-w-0 flex-col justify-between text-[13px] font-medium text-slate-600">
                          <span
                            className="truncate whitespace-nowrap"
                            title={purchaseGrossMode ? t("Tổng tiền gồm MVA") : t("Tiền chưa MVA")}
                          >
                            {purchaseGrossMode ? t("Tổng tiền gồm MVA") : t("Tiền chưa MVA")}
                          </span>
                          <input
                            type="number"
                            step="0.01"
                            min="0.01"
                            required
                            value={line.amount}
                            onChange={(e) =>
                              setPurchaseLines((lines) =>
                                lines.map((l) => (l.id === line.id ? { ...l, amount: e.target.value } : l))
                              )
                            }
                            placeholder="0,00"
                            className={`${inputClass} mt-1 text-[14px] font-semibold tabular-nums`}
                          />
                        </label>
                      </div>
                    </div>
                  ))}
                </div>

                <div className="mt-4 flex flex-wrap items-center justify-between gap-4 border-t border-slate-100 pt-4">
                  <button
                    type="button"
                    onClick={() => {
                      const defaultAcc = accounts.find((a) => a.kind === "expense");
                      setPurchaseLines((lines) => [
                        ...lines,
                        {
                          id: crypto.randomUUID(),
                          description: "",
                          account: defaultAcc?.code || "4000",
                          vatRate: companyVATRegistered ? (defaultAcc?.defaultVAT ?? 25) : 0,
                          amount: "",
                        },
                      ]);
                    }}
                    className={`${secondaryButtonClass} ${focusClass}`}
                  >
                    <Plus size={14} />
                    {t("Thêm dòng chi phí")}
                  </button>
                  <dl className="ml-auto w-64 max-w-full space-y-2 text-[14px]">
                    <div className="flex justify-between gap-4 text-slate-500">
                      <dt>{t("Tiền chưa MVA")}</dt>
                      <dd className="tabular-nums font-medium">{money(purchaseSummary.totalNetOre / 100, 2)}</dd>
                    </div>
                    <div className="flex justify-between gap-4 text-slate-500">
                      <dt>{t("Thuế MVA")}</dt>
                      <dd className="tabular-nums font-medium">{money(purchaseSummary.totalVatOre / 100, 2)}</dd>
                    </div>
                    <div className="flex justify-between gap-4 border-t border-slate-200 pt-2 font-semibold text-slate-900">
                      <dt>{t("Tổng cộng thanh toán")}</dt>
                      <dd className="tabular-nums text-[16px] text-blue-600">
                        {money(purchaseSummary.totalGrossOre / 100, 2)}
                      </dd>
                    </div>
                  </dl>
                </div>
              </section>

              <section className={`${cardClass} p-5 sm:p-6`}>
                <h2 className="mb-4 text-[16px] font-semibold text-slate-900">
                  {t("Thanh toán")}
                </h2>
                <div className="space-y-4">
                  <label className="flex items-center gap-3 cursor-pointer select-none">
                    <input
                      type="checkbox"
                      checked={Boolean(editor.paid)}
                      onChange={(e) => {
                        const checked = e.target.checked;
                        setEditor((prev) => ({
                          ...prev,
                          paid: checked,
                          paymentDate: checked ? (prev.paymentDate || dateAfter(0)) : prev.paymentDate,
                          paymentAccount: checked ? (prev.paymentAccount || "1920") : prev.paymentAccount,
                        }));
                      }}
                      className="h-4 w-4 rounded border-slate-300 text-blue-600 focus:ring-blue-500"
                    />
                    <div>
                      <span className="text-[14px] font-semibold text-slate-900">
                        {t("Kjøpet er betalt")}
                      </span>
                      <p className="text-[12px] text-slate-400">
                        {t("Kryss av dersom kjøpet allerede er betalt fra bankkonto, kort eller kontant.")}
                      </p>
                    </div>
                  </label>

                  {editor.paid && (
                    <div className="grid gap-4 border-t border-slate-100 pt-4 sm:grid-cols-2">
                      {editorField(t("Ngày thanh toán"), "paymentDate", {
                        type: "date",
                        required: true,
                      })}
                      <label className="block text-[13px] font-medium text-slate-500">
                        {t("Tài khoản thanh toán")}
                        <select
                          value={editor.paymentAccount || "1920"}
                          onChange={(event) =>
                            setEditor((previous) => ({
                              ...previous,
                              paymentAccount: event.target.value,
                            }))
                          }
                          className={`${inputClass} mt-2 text-[14px]`}
                        >
                          {paymentAccounts.map((account) => (
                            <option key={account.code} value={account.code}>
                              {formatPaymentAccountOption(account, true)}
                            </option>
                          ))}
                        </select>
                      </label>
                    </div>
                  )}
                </div>
              </section>
            </div>

            {/* Right Column: Bilag / Chứng từ đính kèm */}
            <section className={`${cardClass} min-w-0 overflow-hidden xl:sticky xl:top-4`}>
              <div className="flex items-center gap-2.5 border-b border-slate-100 px-4 py-3.5">
                <Paperclip size={17} className="text-slate-400" />
                <h2 className="flex-1 text-[16px] font-semibold text-slate-900">
                  {t("Chứng từ đính kèm (Bilag)")}
                </h2>
                <button
                  type="button"
                  onClick={() => setWidePdfPanel((w) => !w)}
                  className="hidden xl:inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-slate-100 px-2.5 py-1 text-[12px] font-semibold text-slate-700 hover:text-slate-900 transition"
                >
                  {widePdfPanel ? <Minimize2 size={12} /> : <Maximize2 size={12} />}
                  <span>{widePdfPanel ? L("Standard bredde", "Standard width", "Độ rộng chuẩn") : L("Utvid PDF-bredde", "Widen PDF", "Mở rộng PDF")}</span>
                </button>
                <span className="rounded-md bg-slate-100 px-2 py-0.5 text-[12px] font-medium text-slate-600">
                  {editorFiles.length}
                </span>
              </div>
              <div className="p-3.5">
                {uploadZone(false)}
                <div className="mt-2 divide-y divide-slate-100">
                  {editorFiles.map((file) => fileRow(file))}
                </div>
                {!editorFiles.length && (
                  <p className="pt-4 text-center text-[13px] text-slate-400">
                    {t("Chọn hoặc tải lên chứng từ để xem nội dung ngay cạnh form nhập liệu.")}
                  </p>
                )}
              </div>
              {previewFile && (
                <div className="border-t border-slate-100 bg-slate-50 p-1.5">
                  <p className="mb-1.5 truncate px-2 text-[12px] text-slate-500 font-medium" title={previewFile.name}>
                    {previewFile.name}
                  </p>
                  {previewFile.type === "application/pdf" ? (
                    <PDFPreview
                      url={previewFile.url}
                      title={previewFile.name}
                      language={selectedLanguage}
                      className="h-[740px] w-full"
                      onOpenExternal={() => handleOpenExternalFile(previewFile)}
                    />
                  ) : (
                    <PreviewImage
                      src={previewFile.url}
                      name={previewFile.name}
                      rotation={previewRotationFor(previewFile)}
                      onRotate={() => rotatePreviewFile(previewFile)}
                      rotateLabel={L("Roter", "Rotate", "Xoay")}
                    />
                  )}
                </div>
              )}
            </section>
          </div>

          {/* Sticky Bottom Bar */}
          <div className="sticky bottom-0 z-10 mt-6 flex flex-wrap items-center justify-between gap-3 rounded-xl border border-slate-200 bg-surface/95 px-5 py-4 backdrop-blur shadow-sm">
            <span className="text-[13px] text-slate-400">
              {t("Bản nháp · Chưa ghi sổ")}
              {onSaveEditorSession && autosaveStatus && (
                <span className="ml-3 text-[12px] text-slate-400">
                  {t(autosaveStatus === "saved" ? "Đã lưu tạm trên Mac" : autosaveStatus === "saving" ? "Đang lưu tạm…" : "Chưa lưu được")}
                </span>
              )}
            </span>
            <div className="flex flex-wrap items-center justify-end gap-2">
              <button
                type="button"
                onClick={() => navigate("purchases")}
                className={`${secondaryButtonClass} ${focusClass}`}
              >
                {t("Hủy")}
              </button>
              <button
                type="button"
                disabled={purchasePostingBusy}
                onClick={(e) => saveDocumentDraft(e, false)}
                className={`${secondaryButtonClass} ${focusClass}`}
              >
                <Check size={14} />
                {t("Lưu bản nháp")}
              </button>
              <button
                type="button"
                disabled={purchasePostingBusy}
                onClick={(e) => {
                  if (e.currentTarget.closest("form")?.reportValidity()) {
                    saveDocumentDraft(e, true);
                  }
                }}
                className={`${primaryButtonClass} ${focusClass}`}
              >
                <CheckCircle2 size={15} />
                {purchasePostingBusy ? t("Đang ghi sổ…") : t("Bokfør kjøp")}
              </button>
            </div>
          </div>
        </form>
      </>
    );
  };


  const renderSalesSubNav = () => null;

  const renderSalesOverview = () => {
    const saleRecords = allTransactions.filter((item) => {
      if (item.type !== "income") return false;
      if (item.status === "draft") {
        return Boolean(
          (item.partnerName && item.partnerName.trim()) ||
          (item.name && item.name.trim()) ||
          Number(item.amount) > 0 ||
          (item.reference && item.reference.trim()) ||
          (item.files && item.files.length)
        );
      }
      return ["invoice", "creditNote", "externalSale"].includes(item.source) || !item.source;
    });
    const saleInboxQueue = (inboxFiles ?? attachmentQueue).filter(
      (file) => (file.kind ?? "sale") === "sale"
    );
    const pendingReceivables = receivables;
    const overdueReceivables = pendingReceivables.filter((p) => p.urgent || (p.dueDate && p.dueDate <= dateAfter(0)));

    let filteredRecords = saleRecords.filter(matchesQuery);
    if (route === "sales-open") {
      filteredRecords = filteredRecords.filter((item) => item.status === "pending" || pendingReceivables.some((p) => p.id === item.id || p.id === item.journalID));
    } else if (route === "sales-drafts") {
      filteredRecords = filteredRecords.filter((item) => item.status === "draft");
    } else if (statusFilter === "pending") {
      filteredRecords = filteredRecords.filter((item) => item.status === "pending");
    } else if (statusFilter === "draft") {
      filteredRecords = filteredRecords.filter((item) => item.status === "draft");
    } else if (statusFilter === "overdue") {
      filteredRecords = filteredRecords.filter((item) => item.status === "pending" && item.dueDate && item.dueDate <= dateAfter(0));
    } else if (statusFilter === "approved") {
      filteredRecords = filteredRecords.filter((item) => item.status === "approved");
    }

    const title = route === "sales-open"
      ? t("Chưa thu tiền")
      : route === "sales-drafts"
        ? t("Hóa đơn nháp")
        : t("Tổng quan bán hàng");

    const subtitle = route === "sales-open"
      ? t("Các hóa đơn khách hàng chưa thanh toán cần theo dõi thu hồi.")
      : route === "sales-drafts"
        ? t("Các bản nháp hóa đơn chưa gửi hoặc chưa phát hành.")
        : t("Hóa đơn, bản nháp và các khoản khách hàng cần thanh toán.");

    return (
      <>
        {renderSalesSubNav()}
        {pageHeading(
          title,
          subtitle,
          <div className="flex flex-wrap items-center gap-2">
            <button
              onClick={() => navigate("sales-inbox")}
              className={`${secondaryButtonClass} ${focusClass}`}
            >
              <Inbox size={15} />
              {t("Chứng từ chờ xử lý")}
              {Boolean(counters["sales-inbox"]) && (
                <span className="rounded-full bg-blue-100 px-1.5 py-0.5 text-[12px] font-bold text-blue-700">
                  {counters["sales-inbox"]}
                </span>
              )}
            </button>
            <button
              onClick={() => createDocument("invoice")}
              className={`${primaryButtonClass} ${focusClass}`}
            >
              <Plus size={15} />
              {t("Hóa đơn mới")}
            </button>
          </div>
        )}

        {saleInboxQueue.length > 0 && route === "sales" && (
          <div className="mb-6 flex flex-wrap items-center justify-between gap-4 rounded-xl border border-blue-200 bg-blue-50/70 p-4 text-blue-900 shadow-sm">
            <div className="flex items-center gap-3">
              <span className="flex size-10 shrink-0 items-center justify-center rounded-lg bg-blue-600 text-white">
                <Inbox size={20} />
              </span>
              <div>
                <p className="text-[14px] font-semibold text-blue-950">
                  {t("Bạn có {0} chứng từ bán hàng chờ xử lý.", { 0: saleInboxQueue.length })}
                </p>
                <p className="mt-0.5 text-[13px] text-blue-700">
                  {t("Tải lên hóa đơn hoặc chứng từ để ghi nhận doanh thu.")}
                </p>
              </div>
            </div>
            <button
              onClick={() => navigate("sales-inbox")}
              className="inline-flex items-center gap-1.5 rounded-lg bg-blue-600 px-3.5 py-2 text-[13px] font-medium text-white hover:bg-blue-700 transition shadow-sm"
            >
              {t("Xử lý ngay")}
              <ArrowRight size={14} />
            </button>
          </div>
        )}

        <div className="mb-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {smallMetric(
            selectedLanguage === "vi" ? "Doanh thu thuần (Netto KQKD)" : "Samlet salg (Netto ekskl. mva)",
            money(financialData.income ?? financialData.revenue ?? 0),
            TrendingUp,
            "blue"
          )}
          {smallMetric(
            selectedLanguage === "vi"
              ? `Tổng hóa đơn phát hành (${saleRecords.filter((r) => r.status !== "draft" && r.status !== "reversed").length} bilag)`
              : `Fakturert inkl. mva (${saleRecords.filter((r) => r.status !== "draft" && r.status !== "reversed").length} bilag)`,
            money(
              saleRecords
                .filter((r) => r.status !== "draft" && r.status !== "reversed")
                .reduce(
                  (sum, r) =>
                    sum +
                    (r.source === "creditNote" ? -1 : 1) *
                      Math.abs(Number(r.totalAmount ?? r.amount ?? 0)),
                  0
                )
            ),
            FileText,
            "slate"
          )}
          {smallMetric(
            t("Utestående fordringer"),
            money(pendingReceivables.reduce((total, item) => total + (item.amount || 0), 0)),
            Wallet,
            pendingReceivables.length ? "amber" : "blue"
          )}
          {smallMetric(
            t("Đã quá hạn"),
            money(overdueReceivables.reduce((total, item) => total + (item.amount || 0), 0)),
            AlertCircle,
            overdueReceivables.length ? "rose" : "slate"
          )}
        </div>

        <section className={`${cardClass} overflow-hidden`}>
          <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-100 p-5 sm:p-6">
            <div>
              <h2 className="text-[16px] font-semibold text-slate-900">
                {title}
              </h2>
              <p className="mt-1.5 text-[13px] text-slate-400">
                {filteredRecords.length} {t("chứng từ ·")} {currentYear}
              </p>
            </div>
            <div className="w-full sm:w-auto">
              {searchField(t("Tìm theo tên khách hàng, số hóa đơn..."))}
            </div>
          </div>

          {route === "sales" && (
            <div className="border-b border-slate-100 px-5 py-3 sm:px-6">
              {filterTabs([
                ["all", t("Tất cả"), saleRecords.length],
                ["pending", t("Chưa thu tiền"), pendingReceivables.length],
                ["overdue", t("Đã quá hạn"), overdueReceivables.length],
                ["approved", t("Đã thanh toán"), saleRecords.filter((r) => r.status === "approved").length],
                ["draft", t("Bản nháp"), saleRecords.filter((r) => r.status === "draft").length],
              ])}
            </div>
          )}

          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse text-[14px]">
              <thead>
                <tr className="border-b border-slate-200 bg-slate-50/75 text-[12px] font-medium text-slate-500 uppercase tracking-wider">
                  <th className="py-3.5 px-5 sm:px-6">{t("Ngày")}</th>
                  <th className="py-3.5 px-4">{t("Khách hàng")}</th>
                  <th className="py-3.5 px-4">{t("Số HĐ / Tham chiếu")}</th>
                  <th className="py-3.5 px-4">{t("Hạn thanh toán")}</th>
                  <th className="py-3.5 px-4">{t("Trạng thái")}</th>
                  <th className="py-3.5 px-4 text-right">{t("Số tiền")}</th>
                  <th className="py-3.5 px-5 sm:px-6 text-right">{t("Thao tác")}</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {filteredRecords.map((item) => {
                  const isDraft = item.status === "draft";
                  const isUnpaid = !isDraft && (item.status === "pending" || pendingReceivables.some((p) => p.id === item.id || p.id === item.journalID));
                  const isOverdue = isUnpaid && item.dueDate && item.dueDate <= dateAfter(0);
                  const statusStyle = isOverdue
                    ? { label: "Đã quá hạn", className: "bg-rose-50 text-rose-700 ring-rose-600/20" }
                    : isUnpaid
                      ? { label: "Chưa thanh toán", className: "bg-amber-50 text-amber-800 ring-amber-600/20" }
                      : isDraft
                        ? { label: "Bản nháp", className: "bg-slate-100 text-slate-600 ring-slate-500/10" }
                        : { label: "Đã thanh toán", className: "bg-emerald-50 text-emerald-700 ring-emerald-600/20" };

                  return (
                    <tr
                      key={item.id}
                      onClick={() => openTransaction(item)}
                      className="hover:bg-slate-50/70 transition-colors group cursor-pointer"
                    >
                      <td className="py-3.5 px-5 sm:px-6 whitespace-nowrap text-slate-600 tabular-nums">
                        {dateLabel(item.date)}
                      </td>
                      <td className="py-3.5 px-4 font-medium text-slate-900">
                        {item.partnerName || item.name || "–"}
                      </td>
                      <td className="py-3.5 px-4 text-slate-500">
                        {item.invoiceNumber || item.reference || (item.number ? `#${item.number}` : "–")}
                      </td>
                      <td className="py-3.5 px-4 text-slate-500 tabular-nums">
                        {item.dueDate ? dateLabel(item.dueDate) : "–"}
                      </td>
                      <td className="py-3.5 px-4 whitespace-nowrap">
                        <span className={`inline-flex items-center rounded-md px-2 py-0.5 text-[12px] font-medium ring-1 ring-inset ${statusStyle.className}`}>
                          {t(statusStyle.label)}
                        </span>
                      </td>
                      <td className="py-3.5 px-4 text-right font-semibold text-slate-900 tabular-nums whitespace-nowrap">
                        {money(item.amount || item.totalAmount || 0)}
                      </td>
                      <td className="py-3.5 px-5 sm:px-6 text-right whitespace-nowrap">
                        <div className="flex items-center justify-end gap-1.5">
                          {isUnpaid && (
                            <button
                              onClick={(e) => { e.stopPropagation(); openPaymentModal(item); }}
                              className="inline-flex items-center gap-1 rounded-lg bg-blue-50 px-2.5 py-1.5 text-[12px] font-semibold text-blue-700 hover:bg-blue-100 transition"
                            >
                              <Wallet size={13} />
                              {t("Registrer innbetaling")}
                            </button>
                          )}
                          {isDraft && (
                            <>
                              <button
                                onClick={(e) => { e.stopPropagation(); createDocument('invoice',item); }}
                                className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-surface px-2.5 py-1.5 text-[12px] font-medium text-slate-700 hover:bg-slate-50 transition"
                              >
                                <Pencil size={13} />
                                {t("Tiếp tục soạn")}
                              </button>
                              <button
                                onClick={(e) => { e.stopPropagation(); setDialog({ type: "delete-draft", data: item, title: t("Xóa bản nháp") }); }}
                                className="rounded-lg p-1.5 text-slate-400 hover:bg-rose-50 hover:text-rose-600 transition"
                                title={t("Xóa bản nháp")}
                              >
                                <Trash2 size={13} />
                              </button>
                            </>
                          )}
                          <button
                            onClick={(e) => { e.stopPropagation(); openTransaction(item); }}
                            className="rounded-lg p-1.5 text-slate-400 hover:bg-slate-100 hover:text-slate-700 transition"
                            title={t("Xem chi tiết")}
                          >
                            <Eye size={15} />
                          </button>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>

          {!filteredRecords.length &&
            emptyState(
              query ? t("Không tìm thấy chứng từ") : t("Không có chứng từ nào phù hợp"),
              query ? t("Thử tên khách hàng, số hóa đơn hoặc từ khóa khác.") : t("Các chứng từ phù hợp sẽ xuất hiện tại đây."),
              Search
            )}
        </section>
      </>
    );
  };

  const renderWorkspace = () => {
    if (selectedBookkeeping) {
      const currentBookkeeping = allTransactions.find(tx => tx.id === selectedBookkeeping.id) || selectedBookkeeping;
      return (
        <TransactionDetailView
          transaction={currentBookkeeping}
          allTransactions={allTransactions}
          bankAccounts={bankAccounts}
          suppliers={contacts.filter((c) => c.type === "Nhà cung cấp" || c.type === "supplier")}
          customers={contacts.filter((c) => c.type === "Khách hàng" || c.type === "customer")}
          accounts={allAvailableAccounts}
          language={selectedLanguage}
          t={t}
          dateLabel={dateLabel}
          money={money}
          cardClass={cardClass}
          secondaryButtonClass={secondaryButtonClass}
          primaryButtonClass={primaryButtonClass}
          focusClass={focusClass}
          onBack={() => setSelectedBookkeeping(null)}
          onOpenPurchase={(p) => {
            setSelectedBookkeeping(null);
            setSelectedPurchase(p);
          }}
          onOpenSupplier={(s) => {
            setSelectedBookkeeping(null);
            setSelectedSupplier(s);
          }}
          onOpenExternal={handleOpenExternalFile}
          onRecordPayment={(tx) => openPaymentModal(tx)}
          onSupplementaryClaim={onIssueSupplementaryClaim ? tx => openSupplementaryClaim(tx, tx.purchaseID ? "purchase" : "sale") : null}
          onNonCash={onCreateNonCashSettlement ? tx => openNonCash(tx, tx.purchaseID ? "purchase" : "sale") : null}
          onLinkExisting={onAllocateExistingPosting ? tx => openLinkExisting(tx, tx.purchaseID ? "purchase" : "sale") : null}
          onUnlinkAllocation={onUnlinkAllocation ? alloc => openUnlinkAllocation(alloc) : null}
          onRecordCollectionEvent={onRecordCollectionEvent}
          onRecordSecurityEvent={onRecordSecurityEvent}
          onVerifyLegacyVATOrigin={onVerifyLegacyVATOrigin}
        />
      );
    }

    if (selectedPurchase) {
      const currentPurchase = allTransactions.find(tx => tx.id === selectedPurchase.id) || selectedPurchase;
      const pSupplier = contacts.find((c) => c.name.toLowerCase() === (currentPurchase.partnerName || currentPurchase.name || "").toLowerCase()) || { name: currentPurchase.partnerName || currentPurchase.name };
      return (
        <PurchaseDetailView
          purchase={currentPurchase}
          supplier={pSupplier}
          supplierBalance={null}
          language={selectedLanguage}
          t={t}
          dateLabel={dateLabel}
          money={money}
          cardClass={cardClass}
          primaryButtonClass={primaryButtonClass}
          secondaryButtonClass={secondaryButtonClass}
          focusClass={focusClass}
          onBack={() => setSelectedPurchase(null)}
          onOpenSupplier={(s) => {
            setSelectedPurchase(null);
            setSelectedSupplier(s);
          }}
          onOpenBookkeeping={(tx) => {
            setSelectedPurchase(null);
            setSelectedBookkeeping(tx || selectedPurchase);
          }}
          onRecordPayment={(p) => {
            openPaymentModal(p);
          }}
          onSupplementaryClaim={onIssueSupplementaryClaim ? p => openSupplementaryClaim(p, "purchase") : null}
          onNonCash={onCreateNonCashSettlement ? p => openNonCash(p, "purchase") : null}
          onLinkExisting={onAllocateExistingPosting ? p => openLinkExisting(p, "purchase") : null}
          onUnlinkAllocation={onUnlinkAllocation ? alloc => openUnlinkAllocation(alloc) : null}
          onEditPurchase={(p) => {
            setSelectedPurchase(null);
            onOpenTransaction?.(p);
          }}
          onReversePurchase={async (purchase,reason) => {
            if(!onCancelPurchase)throw new Error(t('Chức năng này chỉ có trong ứng dụng Mac.'));
            await onCancelPurchase({purchaseID:purchase.purchaseID||purchase.sourceID,reason});
            setSelectedPurchase(null);
            setToast(t('Đã hoàn tác khoản mua.'));
          }}
          onOpenExternal={handleOpenExternalFile}
        />
      );
    }

    if (selectedSupplier) {
      return (
        <SupplierDetailView
          supplier={selectedSupplier}
          allTransactions={allTransactions}
          currency={currency}
          currentYear={currentYear}
          t={t}
          dateLabel={dateLabel}
          money={money}
          cardClass={cardClass}
          primaryButtonClass={primaryButtonClass}
          secondaryButtonClass={secondaryButtonClass}
          focusClass={focusClass}
          onBack={() => setSelectedSupplier(null)}
          onOpenPurchase={(p) => openTransaction(p)}
          onEditSupplier={(s) =>
            setDialog({
              type: "contact",
              title: t("Chỉnh sửa nhà cung cấp"),
              contact: s,
              isEdit: true,
            })
          }
          onNewPurchase={(s) => {
            setEditor((prev) => ({
              ...prev,
              name: s.name,
            }));
            setSelectedSupplier(null);
            navigate("purchase-new");
          }}
        />
      );
    }

    if (["sales", "sales-open", "sales-drafts"].includes(route)) {
      return renderSalesOverview();
    }

    if (route === "invoice-templates")
      return (
        <InvoiceTemplates
          uiLanguage={selectedLanguage}
          documentLanguage={pdfLanguage}
          selectedTemplate={invoiceTemplate}
          onSelectTemplate={setInvoiceTemplate}
          onPrint={onOpenNative ? ()=>openNativeSafely("print") : undefined}
        />
      );

    if (route === "purchase-new") return renderPurchaseEditor();
    if (["purchases", "purchase-open", "purchase-drafts"].includes(route)) return renderPurchasesOverview();
    if (route === "purchase-inbox") return renderPurchaseInbox();
    if (route === "sales-inbox") return renderSalesInbox();
    if (route === "external-sales")
      return (
        <ExternalSalesView
          {...props}
          onPostExternalSale={onPostExternalSale}
        />
      );
    if (isInvoiceEditor) return renderDocumentEditor();
    const purchasePage = false;
    const salesPage = ["sales", "sales-open", "sales-drafts", "sales-inbox"].includes(route);
    if (
      purchasePage ||
      salesPage ||
      route === "actions"
    ) {
      const type = purchasePage ? "expense" : salesPage ? "income" : null;
      const records = allTransactions.filter(
        (item) => !type || (item.type === type && (!item.source || (purchasePage ? ["purchase"] : ["invoice","creditNote","externalSale"]).includes(item.source))),
      );
      const pending = purchasePage
        ? payables
        : salesPage
          ? receivables
          : pendingActions;
      const pendingOnly = ["purchase-open", "sales-open", "actions"].includes(
        route,
      );
      const draftOnly = route === "sales-drafts";
      const filtered = records
        .filter(matchesQuery)
        .filter((item) =>
          draftOnly || statusFilter === "draft"
            ? item.status === "draft"
            : statusFilter === "pending"
              ? item.status === "pending"
              : true,
        );
      const visiblePending = pending.filter(matchesQuery);
      const onlyInbox = ["purchase-inbox","sales-inbox"].includes(route);
      const queue=(inboxFiles ?? attachmentQueue).filter(file=>(file.kind??"purchase")===(salesPage?"sale":"purchase"));
      return (
        <>
          {pageHeading(
            activeTitle,
            purchasePage
              ? t(
                  "Nhận chứng từ, quản lý chi phí và theo dõi các khoản phải trả.",
                )
              : salesPage
                ? t("Hóa đơn, bản nháp và các khoản khách hàng cần thanh toán.")
                : t("Tìm và mở chứng từ để xem thông tin chi tiết."),
            (purchasePage || salesPage) && (
              <button
                onClick={() =>
                  createDocument(salesPage ? "invoice" : "voucher")
                }
                className={`${primaryButtonClass} ${focusClass}`}
              >
                <Plus size={15} />
                {salesPage ? t("Hóa đơn mới") : t("Mua hàng mới")}
              </button>
            ),
          )}
          {(purchasePage || salesPage) && !pendingOnly && (
            <section className={`${cardClass} mb-6 p-5 sm:p-6`}>
              <div className="mb-5 flex items-start justify-between gap-3">
                <div>
                  <h2 className="text-[16px] font-semibold text-slate-900">
                    {t("Chứng từ chờ xử lý")}
                  </h2>
                  <p className="mt-1.5 text-[13px] text-slate-400">
                    {t("Thêm tệp trước, xử lý từng hóa đơn khi sẵn sàng.")}
                  </p>
                </div>
                <span className="rounded-md bg-blue-50 px-2 py-1 text-[12px] font-medium text-blue-600">
                  {queue.length} {t("chờ")}
                </span>
              </div>
              {uploadZone(true)}
              {inboxBulkBar(queue)}
              <div className="divide-y divide-slate-100">
                {queue.map((file) => fileRow(file, true))}
              </div>
              {onlyInbox &&
                !queue.length &&
                emptyState(
                  t("Hộp chứng từ đang trống"),
                  t(
                    "Thêm PDF hoặc ảnh. Tên tệp gốc sẽ hiển thị trong danh sách này.",
                  ),
                )}
            </section>
          )}
          {!onlyInbox && (
            <>
              {(purchasePage || salesPage) && (
                <div className="mb-6 grid gap-4 sm:grid-cols-3">
                  {smallMetric(
                    salesPage ? t("Thu nhập") : t("Chi phí"),
                    money(
                      salesPage ? financialData.income : financialData.expenses,
                    ),
                    salesPage ? TrendingUp : ShoppingCart,
                    salesPage ? "emerald" : "blue",
                  )}
                  {smallMetric(
                    salesPage ? t("Chưa thu tiền") : t("Chưa thanh toán"),
                    money(
                      pending.reduce((total, item) => total + item.amount, 0),
                    ),
                    Wallet,
                    salesPage ? "blue" : "rose",
                  )}
                  {smallMetric(
                    t("Bản nháp"),
                    String(
                      records.filter((item) => item.status === "draft").length,
                    ),
                    FileText,
                  )}
                </div>
              )}
              <section className={`${cardClass} overflow-hidden`}>
                <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-100 p-5 sm:p-6">
                  <div>
                    <h2 className="text-[16px] font-semibold text-slate-900">
                      {pendingOnly
                        ? t("Hóa đơn cần thanh toán")
                        : draftOnly
                          ? t("Hóa đơn nháp")
                          : t("Danh sách giao dịch")}
                    </h2>
                    <p className="mt-1.5 text-[13px] text-slate-400">
                      {pendingOnly ? visiblePending.length : filtered.length}{" "}
                      {t("chứng từ ·")} {currentYear}
                    </p>
                  </div>
                  {searchField()}
                </div>
                {!pendingOnly && !draftOnly && (
                  <div className="border-b border-slate-100 px-5 py-3 sm:px-6">
                    {filterTabs([
                      ["all", t("Tất cả"), records.length],
                      [
                        "pending",
                        t("Chờ thanh toán"),
                        pending.length,
                      ],
                      [
                        "draft",
                        t("Bản nháp"),
                        records.filter((item) => item.status === "draft")
                          .length,
                      ],
                    ])}
                  </div>
                )}
                {pendingOnly || statusFilter === "pending" ? (
                  pendingList(visiblePending)
                ) : (
                  <div className="divide-y divide-slate-100">
                    {filtered.map(transactionRow)}
                  </div>
                )}
                {!((pendingOnly || statusFilter === "pending") ? visiblePending.length : filtered.length) &&
                  emptyState(
                    query
                      ? t("Không tìm thấy chứng từ")
                      : t("Chưa có chứng từ ở mục này"),
                    query
                      ? t("Thử tên công ty, số hóa đơn hoặc từ khóa khác.")
                      : t("Các chứng từ phù hợp sẽ xuất hiện tại đây."),
                    Search,
                  )}
              </section>
            </>
          )}
        </>
      );
    }
    if (["contacts", "customers", "suppliers", "purchase-suppliers"].includes(route)) {
      const visibleContacts = contacts
        .filter((contact) =>
          contact.name.toLowerCase().includes(query.toLowerCase()),
        )
        .filter((contact) =>
          route === "customers"
            ? contact.type === "Khách hàng"
            : route === "suppliers" || route === "purchase-suppliers"
              ? contact.type === "Nhà cung cấp"
              : statusFilter === "customer"
                ? contact.type === "Khách hàng"
                : statusFilter === "supplier"
                  ? contact.type === "Nhà cung cấp"
                  : true,
        );
      return (
        <>
          {route === "purchase-suppliers" && renderPurchaseSubNav()}
          {pageHeading(
            route === "purchase-suppliers" ? t("Nhà cung cấp") : activeTitle,
            t("Quản lý khách hàng và nhà cung cấp ở cùng một nơi."),
            <button
              onClick={() =>
                setDialog({
                  type: "contact",
                  title: "Thêm đối tượng",
                  contactType:
                    route === "suppliers" ? "Nhà cung cấp" : "Khách hàng",
                })
              }
              className={`${primaryButtonClass} ${focusClass}`}
            >
              <Plus size={15} />
              {t("Thêm đối tượng")}
            </button>,
          )}
          <div className="mb-6 grid gap-4 sm:grid-cols-3">
            {smallMetric(t("Tất cả đối tượng"), String(contacts.length), Users)}
            {smallMetric(
              t("Khách hàng"),
              String(
                contacts.filter((item) => item.type === "Khách hàng").length,
              ),
              Building2,
              "emerald",
            )}
            {smallMetric(
              t("Nhà cung cấp"),
              String(
                contacts.filter((item) => item.type === "Nhà cung cấp").length,
              ),
              ShoppingCart,
            )}
          </div>
          <section className={`${cardClass} overflow-hidden`}>
            <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-100 p-5 sm:p-6">
              {route === "contacts" ? (
                filterTabs([
                  ["all", t("Tất cả")],
                  ["customer", t("Khách hàng")],
                  ["supplier", t("Nhà cung cấp")],
                ])
              ) : (
                <h2 className="text-[16px] font-semibold text-slate-900">
                  {t(activeTitle)}
                </h2>
              )}
              {searchField(t("Tìm khách hàng hoặc nhà cung cấp…"))}
            </div>
            <div className="divide-y divide-slate-100">
              {visibleContacts.map((contact) => {
                const isSupplier = contact.type === "Nhà cung cấp";
                return (
                  <div
                    key={`${contact.type}-${contact.name}`}
                    className="flex w-full items-center justify-between gap-3 px-5 py-4 transition hover:bg-slate-50 sm:px-6"
                  >
                    <button
                      type="button"
                      onClick={() =>
                        setDialog({
                          type: "contact-detail",
                          title: t("Thông tin đối tượng"),
                          data: contact,
                        })
                      }
                      className={`flex min-w-0 flex-1 items-center gap-3 text-left ${focusClass}`}
                    >
                      <span className="flex size-10 shrink-0 items-center justify-center rounded-xl bg-slate-100 text-[14px] font-medium text-slate-600">
                        {contact.name
                          .split(/\s+/)
                          .slice(0, 2)
                          .map((word) => word[0])
                          .join("")}
                      </span>
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-[15px] font-semibold text-slate-900">
                          {contact.name}
                        </span>
                        <span className="mt-1 flex flex-wrap items-center gap-2 text-[13px] text-slate-500">
                          {contact.orgNumber && (
                            <span>{t("Mã số DN")}: {contact.orgNumber}</span>
                          )}
                          {contact.orgNumber && contact.email && <span>·</span>}
                          {contact.email && <span>{contact.email}</span>}
                          {!contact.orgNumber && !contact.email && <span>{t(contact.type)}</span>}
                        </span>
                      </span>
                    </button>

                    <div className="flex items-center gap-2 shrink-0">
                      <span
                        className={`hidden rounded-md px-2 py-0.5 text-[12px] font-medium sm:inline-block ${
                          isSupplier
                            ? "bg-slate-100 text-slate-600 ring-1 ring-inset ring-slate-500/10"
                            : "bg-emerald-50 text-emerald-700 ring-1 ring-inset ring-emerald-600/10"
                        }`}
                      >
                        {t(contact.type)}
                      </span>

                      {/* Gán vào luồng Kjøp / Salg */}
                      {isSupplier ? (
                        <button
                          type="button"
                          onClick={() => {
                            setEditor((prev) => ({
                              ...prev,
                              name: contact.name,
                            }));
                            navigate("purchase-new");
                          }}
                          className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-surface px-2.5 py-1.5 text-[12px] font-medium text-slate-700 hover:bg-slate-50 transition"
                          title={t("Mua hàng mới từ đối tượng này")}
                        >
                          <Plus size={13} />
                          <span>{t("Mua hàng")}</span>
                        </button>
                      ) : (
                        <button
                          type="button"
                          onClick={() => {
                            createDocument("invoice", { name: contact.name });
                          }}
                          className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-surface px-2.5 py-1.5 text-[12px] font-medium text-slate-700 hover:bg-slate-50 transition"
                          title={t("Tạo hóa đơn cho đối tượng này")}
                        >
                          <Plus size={13} />
                          <span>{t("Hóa đơn")}</span>
                        </button>
                      )}

                      {/* Chỉnh sửa thông tin khách hàng/nhà cung cấp */}
                      <button
                        type="button"
                        onClick={() =>
                          setDialog({
                            type: "contact",
                            title: isSupplier ? t("Chỉnh sửa nhà cung cấp") : t("Chỉnh sửa khách hàng"),
                            contact,
                            isEdit: true,
                          })
                        }
                        className="rounded-lg p-2 text-slate-400 hover:bg-slate-100 hover:text-slate-700 transition"
                        title={t("Chỉnh sửa đối tượng")}
                      >
                        <Pencil size={14} />
                      </button>

                      <button
                        type="button"
                        onClick={() =>
                          setDialog({
                            type: "contact-detail",
                            title: t("Thông tin đối tượng"),
                            data: contact,
                          })
                        }
                        className="rounded-lg p-1.5 text-slate-400 hover:bg-slate-100 hover:text-blue-600 transition"
                      >
                        <ChevronRight size={15} />
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
            {!visibleContacts.length &&
              emptyState(
                t("Không tìm thấy đối tượng"),
                t("Đổi từ khóa hoặc thêm một đối tượng mới."),
                Users,
              )}
          </section>
        </>
      );
    }
    if (route === "free-posting") return (
      <Phase1Workspace
        language={selectedLanguage}
        initialTab="posting"
        accounts={chartOfAccounts && chartOfAccounts.length > 0 ? chartOfAccounts : accounts}
        chartOfAccounts={chartOfAccounts}
        accountBalances={accountBalances}
        companyProfile={{
          companyType: companyDetails?.companyType || (companyDetails?.businessForm === "as" ? "AS" : "ENK") || (String(companyName).trim().toUpperCase().endsWith(" AS") ? "AS" : "ENK"),
          businessForm: companyDetails?.businessForm || (String(companyName).trim().toUpperCase().endsWith(" AS") ? "as" : "enk"),
          name: companyName,
          orgNumber,
          bankAccounts: companyDetails?.bankAccounts || bankAccounts || [],
          defaultBankAccount: companyDetails?.bankAccounts?.find(b => b.isDefault)?.accountCode || null,
        }}
        currentYear={currentYear}
        onPostFreeEntry={onPostFreeEntry}
        onNavigatePurchases={() => navigate("purchases")}
        onNavigateReports={() => navigate("reports")}
      />
    );
    if (route === "account-guide") return (
      <AccountGuideView
        language={selectedLanguage}
        t={t}
        isPickerModal={false}
        companyAccounts={chartOfAccounts && chartOfAccounts.length > 0 ? chartOfAccounts : accounts || []}
        onActionAccount={(account, actionType) => {
          const vatMatch = String(account.mva || "").match(/(\d+)/);
          const defaultVat = companyVATRegistered && vatMatch ? Number(vatMatch[1]) : 0;
          if (actionType === "purchase") {
            createDocument("voucher", {
              account: account.code,
              vat: defaultVat,
              lines: [
                {
                  id: crypto.randomUUID(),
                  description: account.name || "",
                  amount: "",
                  account: account.code,
                  vatRate: defaultVat,
                },
              ],
            });
            setToast(`Nytt kjøp med konto ${account.code} – ${account.name}`);
          } else if (actionType === "invoice") {
            createDocument("invoice", {
              account: account.code,
              vat: defaultVat,
              lines: [
                {
                  id: crypto.randomUUID(),
                  description: account.name || "",
                  quantity: "1",
                  unitPrice: "",
                  discountPercent: "0",
                  account: account.code,
                  vatRate: defaultVat,
                },
              ],
            });
            setToast(`Ny faktura med konto ${account.code} – ${account.name}`);
          } else {
            setReportTargetAccount(account.code);
            navigate("ledger-report");
          }
        }}
        onSelectAccount={(account) => {
          setReportTargetAccount(account.code);
          navigate("ledger-report");
        }}
      />
    );
    if (route === "migration") return (
      <Phase1Workspace
        language={selectedLanguage}
        initialTab="migration"
        accounts={accounts}
        currentYear={currentYear}
        exportYears={exportYears}
        onPreviewSAFT={onPreviewSAFT}
        onCommitSAFT={onCommitSAFT}
        onExportSAFT={onExportSAFT}
        onExportArchive={onExportArchive}
        onExportReportCSV={onExportReportCSV}
        onPostFreeEntry={onPostFreeEntry}
        onGetReports={onGetReports}
        onNavigateReports={() => navigate("reports")}
      />
    );
    if (route === "bank") return <BankWorkspace language={selectedLanguage} initialAccount={selectedBankAccount} initialBankID={selectedBankID} banks={bankAccounts} accounts={paymentAccounts} statements={bankStatements} onPreview={onPreviewBankStatement} onImport={onImportBankStatement} onMatch={onMatchBankLine} onUnmatch={onUnmatchBankLine} onAssign={onAssignBankStatement} onManual={onOpenNative?()=>openNativeSafely("manual"):undefined}/>;
    if (route === "mva") return <>
      {pageHeading(t("Quyết toán MVA"),t("Theo dõi kỳ MVA và kiểm tra chứng từ trước khi lập báo cáo."))}
      <VATWorkspace language={selectedLanguage} registered={companyVATRegistered} periods={vatPeriods} paymentAccounts={paymentAccounts} onPrepare={period=>onOpenNative?.("vat",period)} onRecord={onRecordVATMovement} onComplete={onCompleteVAT}/>
    </>;
    if (route === "export") return (
      <ExportWorkspace
          embedded
          language={selectedLanguage}
          currentYear={currentYear}
          companyName={displayCompany}
          orgNumber={displayOrgNumber}
          exportYears={exportYears}
          sourceArchives={sourceArchives}
          onImportSourceArchive={onImportSourceArchive}
          onSourceArchiveEntries={onSourceArchiveEntries}
          onOpenSourceArchiveFile={onOpenSourceArchiveFile}
          onExportArchive={onExportArchive}
          onShowToast={setToast}
        />
    );
    if (["reports", "transactions", "profit-report", "balance-report", "ledger-report"].includes(route))
      return (
        <ReportsWorkspace
          companyName={displayCompany}
          orgNumber={displayOrgNumber}
          currentYear={currentYear}
          language={selectedLanguage}
          t={t}
          initialTab={
            route === "profit-report"
              ? "resultat"
              : route === "balance-report"
              ? "balanse"
              : route === "ledger-report"
              ? reportTargetAccount
                ? "hovedbok"
                : "saldobalanse"
              : route === "transactions"
              ? "bilagsjournal"
              : "hub"
          }
          initialAccountCode={reportTargetAccount}
          financialData={financialData}
          allTransactions={allTransactions}
          pendingActions={pendingActions}
          migratedOpenItems={migratedOpenItems}
          vatPeriods={vatPeriods}
          exportYears={exportYears}
          accounts={accounts}
          onGetReports={onGetReports}
          onExportReportCSV={onExportReportCSV}
          onExportSAFT={onExportSAFT}
          onNavigate={navigate}
          onViewChange={({ tab, year }) => setReportView((view) => view.tab === tab && view.year === year ? view : { tab, year })}
          onOpenTransaction={(tx) => openTransaction(tx)}
        />
      );
    if (route === "settings")
      return (
        <>
          {pageHeading(
            t("Cài đặt"),
            t("Hồ sơ doanh nghiệp và thông tin không gian làm việc."),
          )}
          <div className="grid items-start gap-6 xl:grid-cols-[minmax(0,7fr)_minmax(0,3fr)]">
            <div className="space-y-6">
              <section className={`${cardClass} p-5 sm:p-6`}>
                <h2 className="text-[16px] font-semibold text-slate-900">{L('Faktura og betalingsoppfølging','Invoices and payment follow-up','Hóa đơn và theo dõi thanh toán')}</h2>
                <label className="mt-4 block text-[13px] font-medium text-slate-500">{L('Standardmetode for forsinkelsesrente','Default late interest method','Phương pháp tính lãi mặc định')}
                  <select className={`${inputClass} mt-2`} value={interestSettings.method || 'automatic'} onChange={async e => { try { await onSaveInterestSettings?.(e.target.value); } catch (error) { setToast(error.message, "error"); } }}>
                    <option value="automatic">{L('Automatisk – offentlig forsinkelsesrente','Automatic – statutory rate','Tự động – lãi theo luật')}</option>
                    <option value="manual">{L('Manuelt rentebeløp','Manual amount','Nhập thủ công')}</option>
                    <option value="agreed">{L('Avtalt rentesats','Agreed rate','Lãi suất thỏa thuận')}</option>
                  </select>
                </label>
                <div className="mt-4 text-[12px] text-slate-500"><p className="font-semibold">{L('Offisielle satser (kan ikke endres)','Official rates (read-only)','Lãi suất chính thức (chỉ xem)')}</p>{(interestSettings.rates || []).filter(rate => String(rate.from || '').slice(0, 4) <= String(currentYear) && String(rate.through || '').slice(0, 4) >= String(currentYear)).map(rate => <p key={rate.from}>{rate.from} – {rate.through}: {rate.percent} %</p>)}<a className="text-blue-600 underline" href="https://www.finanstilsynet.no/analyser-og-statistikk/forsinkelsesrente-og-standardkompensasjon/forsinkelsesrente/" target="_blank" rel="noreferrer">Finanstilsynet</a></div>
              </section>
              <section className={`${cardClass} overflow-hidden`}>
                <div className="border-b border-slate-100 p-5 sm:p-6">
                  <h2 className="text-[16px] font-semibold text-slate-900">
                    {t("Hồ sơ doanh nghiệp")}
                  </h2>
                  <p className="mt-1.5 text-[13px] text-slate-400">
                    {t("Thông tin xuất hiện ở sidebar và các báo cáo.")}
                  </p>
                </div>
              <form
                className="space-y-5 p-5 sm:p-6"
                onSubmit={async (event) => {
                  event.preventDefault();
                  const values = new FormData(event.currentTarget);
                  const name = String(values.get("name")).trim();
                  if (!name) return;
                  const industry = String(values.get("industry") ?? currentIndustry).trim();
                  const savedCompany = {
                    ...companyDetails,
                    ...companyOverride,
                    name,
                    industry,
                    orgNumber: String(values.get("orgNumber")).trim(),
                    address: String(values.get("address") ?? "").trim(),
                    email: String(values.get("email") ?? "").trim(),
                    bankAccount: String(values.get("bankAccount") ?? "").trim(),
                  };
                  if(onSaveCompany){try{await onSaveCompany(savedCompany);}catch(error){setToast(error.message, "error");return;}}
                  setCompanyOverride(savedCompany);
                  setLocalIndustry(industry);
                  setToast(demo ? "Đã cập nhật hồ sơ trong phiên xem thử." : "Đã lưu hồ sơ công ty.");
                }}
              >
                {onOpenNative&&<div className="flex flex-wrap gap-2">{[["settings","Cài đặt kế toán và đồng bộ"],["profiles","Chọn công ty"]].map(([id,label])=><button key={id} type="button" onClick={()=>id==='profiles'?setDialog({type:'profiles',title:'Chọn công ty'}):openNativeSafely(id)} className={secondaryButtonClass}>{t(label)}</button>)}</div>}
                {companyProfile(true)}
                <div className="grid gap-5 sm:grid-cols-3">
                  <label className="block text-[13px] font-medium text-slate-500">
                    {t("Tên doanh nghiệp")}
                    <input
                      name="name"
                      required
                      maxLength={160}
                      defaultValue={displayCompany}
                      className={`${inputClass} mt-2 text-[14px]`}
                    />
                  </label>
                  <label className="block text-[13px] font-medium text-slate-500">
                    {t("Số tổ chức")}
                    <input
                      name="orgNumber"
                      maxLength={40}
                      defaultValue={displayOrgNumber}
                      className={`${inputClass} mt-2 text-[14px]`}
                    />
                  </label>
                  <label className="block text-[13px] font-medium text-slate-500">
                    {t("Bransje")}
                    <select
                      name="industry"
                      value={currentIndustry}
                      onChange={(e) => {
                        const val = e.target.value;
                        setLocalIndustry(val);
                        setCompanyOverride((prev) => ({ ...(prev || companyDetails), industry: val }));
                      }}
                      className={`${inputClass} mt-2 text-[14px]`}
                    >
                      {industryOptions.map((opt) => (
                        <option key={opt.id} value={opt.id}>
                          {t(opt.labelKey)}
                        </option>
                      ))}
                    </select>
                  </label>
                </div>
                <div className="grid gap-5 sm:grid-cols-2">
                  {[
                    ["address", "Địa chỉ", 200],
                    ["email", "Email", 160],
                    ["bankAccount", "Tài khoản ngân hàng", 40],
                  ].map(([key, label, max]) => (
                    <label
                      key={key}
                      className="block text-[13px] font-medium text-slate-500"
                    >
                      {t(label)}
                      <input
                        name={key}
                        type={key === "email" ? "email" : "text"}
                        maxLength={max}
                        defaultValue={
                          companyOverride?.[key] ?? companyDetails[key] ?? ""
                        }
                        className={`${inputClass} mt-2 text-[14px]`}
                      />
                    </label>
                  ))}
                  <label className="block text-[13px] font-medium text-slate-500">
                    {t("Ngôn ngữ:")}
                    <div className="mt-2">{languageSelect()}</div>
                  </label>
                </div>
                <div className="flex justify-end border-t border-slate-100 pt-5">
                  <button
                    type="submit"
                    className={`${primaryButtonClass} ${focusClass}`}
                  >
                    <Check size={14} />
                    {t("Lưu thay đổi")}
                  </button>
                </div>
              </form>
            </section>

            {/* Business Bank Accounts Card */}
            <section className={`${cardClass} overflow-hidden`}>
              <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-100 p-5 sm:p-6">
                <div>
                  <h2 className="text-[16px] font-semibold text-slate-900">
                    {t("Tài khoản ngân hàng & phương thức thanh toán")}
                  </h2>
                  <p className="mt-1 text-[13px] text-slate-400">
                    {t("Quản lý tài khoản ngân hàng, Vipps, PayPal và thẻ thanh toán của doanh nghiệp.")}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => setDialog({ type: "bank-account", title: t("Thêm tài khoản / phương thức") })}
                  className={`${primaryButtonClass} ${focusClass}`}
                >
                  <Plus size={14} />
                  {t("Thêm tài khoản / phương thức")}
                </button>
              </div>
              <div className="divide-y divide-slate-100 p-2 sm:p-4">
                {configuredBankAccounts.length === 0 ? (
                  <div className="p-6 text-center text-sm text-slate-400">
                    {t("Chưa có tài khoản ngân hàng nào. Bấm 'Thêm tài khoản ngân hàng' để bắt đầu.")}
                  </div>
                ) : (
                  configuredBankAccounts.map((account) => {
                    const MethodIcon = account.type === "vipps" ? Smartphone : account.type === "paypal" ? Wallet : account.type === "card" ? CreditCard : Landmark;
                    const code = account.accountCode || (account.type === "vipps" ? "1925" : account.type === "paypal" ? "1980" : account.type === "card" ? "1926" : "1920");
                    return (
                      <div key={account.id || account.accountNumber} className="flex flex-wrap items-center justify-between gap-4 p-3 sm:p-4 rounded-xl hover:bg-slate-50 transition">
                        <div className="flex items-center gap-3.5">
                          <div className="flex size-10 items-center justify-center rounded-xl bg-blue-50 text-blue-600">
                            <MethodIcon size={20} />
                          </div>
                          <div>
                            <div className="flex items-center gap-2">
                              <span className="text-[15px] font-semibold text-slate-900">{account.name || t("Tài khoản ngân hàng")}</span>
                              {account.isDefault && (
                                <span className="inline-flex items-center gap-1 rounded-full bg-emerald-50 px-2.5 py-0.5 text-[12px] font-semibold text-emerald-700 ring-1 ring-inset ring-emerald-600/20">
                                  <Check size={11} /> {t("Mặc định")}
                                </span>
                              )}
                              <span className="rounded bg-slate-100 px-2 py-0.5 font-mono text-[12px] font-medium text-slate-600">
                                {code}
                              </span>
                            </div>
                            <p className="mt-0.5 font-mono text-[13px] text-slate-500">
                              {account.provider ? `${account.provider} · ` : ""}{displayAccountIdentifier(account)}
                              {account.iban && <span className="ml-2 text-slate-400">IBAN: {account.iban}</span>}
                            </p>
                          </div>
                        </div>
                        <div className="flex items-center gap-2">
                          <button
                            type="button"
                            onClick={() => setDialog({ type: "bank-account", title: t("Chỉnh sửa phương thức thanh toán"), account })}
                            className="rounded-lg p-2 text-slate-400 hover:bg-slate-100 hover:text-slate-700 transition"
                            title={t("Chỉnh sửa phương thức thanh toán")}
                          >
                            <Pencil size={15} />
                          </button>
                          {!account.isDefault && (
                            <button
                              type="button"
                              onClick={() => handleSetDefaultBankAccount(account.id)}
                              className="rounded-lg border border-slate-200 bg-surface px-3 py-1.5 text-[12px] font-medium text-slate-700 hover:bg-slate-50 transition"
                            >
                              {t("Đặt làm mặc định")}
                            </button>
                          )}
                          <button
                            type="button"
                            disabled={configuredBankAccounts.length <= 1}
                            onClick={() => handleDeleteBankAccount(account.id)}
                            className="rounded-lg p-2 text-slate-400 hover:bg-rose-50 hover:text-rose-600 disabled:opacity-30 transition"
                            title={t("Xóa tài khoản")}
                          >
                            <Trash2 size={16} />
                          </button>
                        </div>
                      </div>
                    );
                  })
                )}
              </div>
            </section>
          </div>
            <section className={`${cardClass} p-5 sm:p-6`}>
              <h2 className="mb-5 text-[16px] font-semibold text-slate-900">
                {t("Không gian làm việc")}
              </h2>
              <dl className="space-y-5">
                {[
                  [t("Năm tài chính"), currentYear],
                  [t("Đơn vị tiền tệ"), currency],
                  [
                    t("Trạng thái MVA"),
                    companyVATRegistered ? t("Đã đăng ký") : t("Chưa đăng ký"),
                  ],
                  [t("Chế độ"), t(demo ? "Xem thử giao diện" : "Sổ kế toán trên máy")],
                ].map(([label, value]) => (
                  <div
                    key={t(label)}
                    className="flex flex-wrap justify-between gap-2 text-[14px]"
                  >
                    <dt className="text-slate-400">{t(label)}</dt>
                    <dd className="font-medium text-slate-600">{t(value)}</dd>
                  </div>
                ))}
              </dl>
              <p className="mt-6 border-t border-slate-100 pt-4 text-[13px] leading-6 text-slate-400">
                {t(
                  "Thay đổi được giữ trong phiên này. Dữ liệu kế toán trên máy không bị thay đổi.",
                )}
              </p>
            </section>
          </div>
        </>
      );
    return null;
  };
  return (
    <div
      lang={selectedLanguage === "no" ? "nb" : selectedLanguage}
      className={`dashboard-root flex h-screen h-dvh overflow-hidden bg-slate-50 font-sans text-slate-800 ${sidebar.resizing ? "sidebar-resizing" : ""}`}
    >
      {mobileNavOpen && (
        <button
          aria-label={t("Đóng điều hướng")}
          onClick={() => setMobileNavOpen(false)}
          className="fixed inset-0 z-40 bg-slate-900/30 backdrop-blur-[2px] lg:hidden"
        />
      )}

      <aside
        id="dashboard-navigation"
        aria-label={t("Điều hướng chính")}
        style={{"--sidebar-width": `${sidebar.width}px`}}
        className={`dashboard-sidebar ${sidebarCollapsed ? "sidebar-rail" : ""} ${mobileNavOpen ? "flex" : "hidden"} fixed inset-y-0 left-0 z-50 shrink-0 flex-col border-r border-slate-200 bg-surface lg:relative lg:z-auto lg:flex`}
      >
        <div className="rail-head flex h-24 shrink-0 items-center border-b border-slate-100 px-4">
          <button
            onClick={() => {
              setMobileNavOpen(false);
              if(onSwitchProfile){setDialog({type:'profiles',title:'Chọn công ty'});return;}
              setDialog({
                type: "company",
                title: "Hồ sơ công ty",
              });
            }}
            className={`rail-head-btn flex w-full min-w-0 items-center justify-between gap-1 rounded-lg py-1 ${focusClass}`}
            aria-label={t("Hồ sơ {0}", {
              0: displayCompany,
            })}
          >
            {companyProfile()}
            <ChevronDown size={14} className="rail-hide shrink-0 text-slate-400" />
          </button>
        </div>

        <nav className="rail-nav min-h-0 flex-1 space-y-8 overflow-y-auto px-4 py-7">
          {navigationGroups.map((group) => (
            <div key={t(group.label)}>
              <p className="rail-hide mb-3 px-3 text-[12px] font-semibold uppercase tracking-[0.12em] text-slate-400">
                {t(group.label)}
              </p>
              <div className="space-y-1">
                {group.items.map(({ id, label, icon: Icon, children }) => (
                  <div key={id}>
                    <div
                      className={`flex items-center rounded-lg transition-colors ${activeSection === id ? "bg-blue-50 text-blue-700" : "text-slate-600 hover:bg-slate-50 hover:text-slate-900"}`}
                    >
                      <button
                        aria-current={route === id ? "page" : undefined}
                        onClick={() => navigate(id)}
                        title={t(label)}
                        className={`rail-item-btn flex min-w-0 flex-1 items-center gap-3 rounded-lg px-3 py-2.5 text-[15px] font-medium ${focusClass}`}
                      >
                        <Icon
                          size={18}
                          strokeWidth={1.8}
                          className={`shrink-0 ${
                            activeSection === id
                              ? "text-blue-600"
                              : "text-slate-400"
                          }`}
                        />
                        <span title={t(label)} className="rail-hide min-w-0 flex-1 truncate text-left">{t(label)}</span>
                        {counters[id] > 0 && (
                          <span title={t("{0} tệp chờ xử lý · {1} nháp riêng · {2} chưa thanh toán",{0:actionCounts[id].inbox,1:actionCounts[id].independentDrafts,2:actionCounts[id].unpaid})} className="rail-hide flex min-w-5 shrink-0 items-center justify-center rounded-md bg-slate-100 px-1.5 py-0.5 text-[12px] font-semibold tabular-nums text-slate-500">
                            {counters[id]}
                          </span>
                        )}
                      </button>
                      {children ? (
                        <div className="rail-hide flex h-7 w-7 shrink-0 items-center justify-center mr-1">
                          <button
                            aria-label={`${expandedGroups[id] ? t("Thu gọn") : t("Mở submenu")}: ${t(label)}`}
                            aria-expanded={Boolean(expandedGroups[id])}
                            aria-controls={`submenu-${id}`}
                            onClick={() =>
                              setExpandedGroups((groups) => ({
                                ...groups,
                                [id]: !groups[id],
                              }))
                            }
                            className={`rounded-md p-1 text-slate-400 hover:bg-slate-100 ${focusClass}`}
                          >
                            <ChevronDown
                              size={13}
                              className={`transition-transform ${expandedGroups[id] ? "rotate-180" : ""}`}
                            />
                          </button>
                        </div>
                      ) : (
                        <div className="rail-hide h-7 w-7 shrink-0 mr-1" />
                      )}
                    </div>
                    {children && expandedGroups[id] && (
                      <div
                        id={`submenu-${id}`}
                        className="rail-hide my-1.5 space-y-0.5"
                      >
                        {children.map((child) => (
                          <div
                            key={child.id}
                            className={`flex items-center rounded-lg transition-colors ${activeSidebarRoute === child.id ? "bg-blue-50 text-blue-700" : "text-slate-500 hover:bg-slate-50 hover:text-slate-800"}`}
                          >
                            <button
                              aria-current={
                                activeSidebarRoute === child.id ? "page" : undefined
                              }
                              onClick={() =>
                                child.id === "purchase-new"
                                  ? createDocument("voucher")
                                  : child.id === "invoice-new"
                                    ? createDocument("invoice")
                                    : navigate(child.id)
                              }
                              title={t(child.label)}
                              className={`flex min-w-0 flex-1 items-center gap-2 rounded-lg pl-9 pr-3 py-2 text-left text-[13px] leading-5 font-medium ${focusClass}`}
                            >
                              <span className="min-w-0 flex-1 truncate">{t(child.label)}</span>
                              {child.id !== id && counters[child.id] > 0 && (
                                <span className="flex min-w-5 shrink-0 items-center justify-center rounded bg-slate-100 px-1.5 py-0.5 text-[12px] font-semibold tabular-nums text-slate-500">
                                  {counters[child.id]}
                                </span>
                              )}
                            </button>
                            <div className="h-7 w-7 shrink-0 mr-1" />
                          </div>
                        ))}
                      </div>
                    )}
                  </div>
                ))}
              </div>
            </div>
          ))}
        </nav>

        <div className="rail-foot shrink-0 border-t border-slate-100 p-4">
          <button
            onClick={() => {
              setMobileNavOpen(false);
              navigate("settings");
            }}
            title={t("Cài đặt")}
            className={`rail-item-btn mb-5 flex w-full items-center gap-3 rounded-lg px-3 py-2.5 text-[15px] font-medium text-slate-600 transition-colors hover:bg-slate-50 ${focusClass}`}
          >
            <Settings size={18} strokeWidth={1.8} className="shrink-0 text-slate-400" />
            <span className="rail-hide">{t("Cài đặt")}</span>
          </button>
          <div className="rail-hide space-y-2 px-3 pb-1 text-[13px] text-slate-400">
            <p>
              {t("Ngôn ngữ:")} {languageSelect(true)}
            </p>
            <label className="block">
              {t("Chủ đề:")}{" "}
              <select
                aria-label={t("Chủ đề:")}
                value={currentTheme}
                onChange={(event) => {
                  setLocalTheme(event.target.value);
                  onThemeChange?.(event.target.value);
                }}
                className="select-compact min-w-0 rounded-md bg-transparent py-1 text-[13px] text-slate-500 outline-none focus:ring-2 focus:ring-blue-200"
              >
                <option value="standard">{t("Standard")}</option>
                <option value="papir">{t("Papir")}</option>
              </select>
            </label>
          </div>
        </div>
        <div {...sidebar.separatorProps} aria-label={t("Điều chỉnh chiều rộng sidebar")} title={t("Kéo để đổi chiều rộng. Nhấp đúp để đặt lại.")} aria-controls="dashboard-navigation" className="sidebar-resize-handle rail-hide hidden lg:block" />
      </aside>

      <div className="flex min-w-0 flex-1 flex-col">
        <header className="relative z-30 flex h-16 shrink-0 items-center justify-between gap-3 border-b border-slate-200 bg-surface px-4 sm:px-6">
          <div className="flex min-w-0 items-center gap-3">
            <button
              aria-label={t("Bật tắt sidebar")}
              aria-expanded={window.innerWidth >= 1024 ? !sidebarCollapsed : mobileNavOpen}
              aria-controls="dashboard-navigation"
              onClick={() => window.matchMedia("(min-width: 1024px)").matches ? setSidebarCollapsed(value=>!value) : setMobileNavOpen(value=>!value)}
              className={`-ml-1 rounded-lg p-2 text-slate-500 hover:bg-slate-100 ${focusClass}`}
            >
              <PanelLeft size={19} strokeWidth={1.7} />
            </button>
            <button
              aria-label={t("Quay lại")}
              disabled={!onBack && !routeHistory.length}
              onClick={goBack}
              className={`-ml-1 rounded-lg p-2 text-slate-500 transition-colors hover:bg-slate-100 hover:text-slate-900 disabled:opacity-30 disabled:cursor-default ${focusClass}`}
            >
              <ArrowLeft size={18} strokeWidth={1.8} />
            </button>
            <button aria-label={t("Tiến")} disabled={!forwardHistory.length} onClick={goForward} className={`rounded-lg p-2 text-slate-500 hover:bg-slate-100 disabled:cursor-default disabled:opacity-30 ${focusClass}`}><ArrowRight size={18} strokeWidth={1.7} /></button>
            <div className="hidden h-5 w-px bg-slate-200 sm:block" />
            <nav
              aria-label={t("Breadcrumb")}
              className="hidden items-center gap-2.5 whitespace-nowrap text-[14px] sm:flex sm:text-[15px]"
            >
              <span className="max-w-[130px] truncate text-slate-500 sm:max-w-[200px]">
                {t(activeTitle)}
              </span>
              <span className="hidden text-slate-300 md:inline">/</span>
              <span className="hidden font-medium text-slate-900 md:inline">
                {t("Năm")} {isReportRoute ? reportView.year : currentYear}
              </span>
            </nav>
          </div>
          <div className="flex shrink-0 items-center gap-2 sm:gap-3">
            <label className="relative hidden xl:block">
              <span className="sr-only">
                {t("Tìm chứng từ hoặc khách hàng")}
              </span>
              <Search
                size={15}
                className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400"
              />
              <input
                type="search"
                value={query}
                onChange={(event) => setQuery(event.target.value)}
                placeholder={t("Tìm kiếm chứng từ…")}
                className="h-9 w-48 rounded-lg border border-slate-200/70 bg-slate-50 pl-9 pr-3 text-[14px] outline-none transition focus:border-blue-400 focus:bg-surface focus:ring-2 focus:ring-blue-100 2xl:w-56"
              />
            </label>
            <button
              data-search-toggle
              aria-label={t("Tìm kiếm")}
              aria-expanded={mobileSearchOpen}
              onClick={() => setMobileSearchOpen((open) => !open)}
              className={`rounded-lg p-2.5 text-slate-500 hover:bg-slate-100 xl:hidden ${focusClass}`}
            >
              <Search size={17} />
            </button>
            <button
              aria-label={currentMode === "dark" ? t("Lys") : t("Tối")}
              title={currentMode === "dark" ? t("Lys") : t("Tối")}
              onClick={toggleAppearance}
              className={`rounded-lg p-2.5 text-slate-500 hover:bg-slate-100 ${focusClass}`}
            >
              {currentMode === "dark" ? <Sun size={17} /> : <Moon size={17} />}
            </button>
            <button
              onClick={() => createDocument("voucher")}
              className={`flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-surface px-2.5 text-[14px] font-medium text-slate-700 shadow-xs transition hover:border-slate-300 hover:bg-slate-50 sm:px-3 ${focusClass}`}
            >
              <FileText size={15} strokeWidth={1.8} />
              <span className="hidden sm:inline">{t("Chứng từ mới")}</span>
              <span className="sr-only sm:hidden">{t("Chứng từ mới")}</span>
            </button>
            <button
              onClick={() => createDocument("invoice")}
              className={`flex h-9 items-center justify-center gap-1.5 rounded-lg border border-blue-600 bg-blue-600 px-2.5 text-[14px] font-medium text-white shadow-xs transition hover:border-blue-700 hover:bg-blue-700 sm:px-3 ${focusClass}`}
            >
              <Plus size={16} />
              <span className="hidden sm:inline">{t("Hóa đơn mới")}</span>
              <span className="sr-only sm:hidden">{t("Hóa đơn mới")}</span>
            </button>
          </div>
          {mobileSearchOpen && (
            <div
              ref={searchRef}
              className="absolute left-4 right-4 top-[calc(100%+8px)] flex items-center gap-3 rounded-xl border border-slate-200 bg-surface p-3 shadow-lg xl:hidden"
            >
              <Search size={18} className="shrink-0 text-slate-400" />
              <input
                autoFocus
                aria-label={t("Tìm chứng từ hoặc khách hàng")}
                type="search"
                placeholder={t("Tìm chứng từ, khách hàng…")}
                value={query}
                onChange={(event) => setQuery(event.target.value)}
                className="min-w-0 flex-1 text-[16px] outline-none"
              />
              <button
                aria-label={t("Đóng tìm kiếm")}
                onClick={() => setMobileSearchOpen(false)}
                className={`rounded-md p-1 text-slate-500 ${focusClass}`}
              >
                <X size={16} />
              </button>
            </div>
          )}
        </header>

        <main
          ref={bodyRef}
          className="min-h-0 flex-1 overflow-y-auto overscroll-contain"
        >
          <div className={`mx-auto w-full p-4 sm:p-6 2xl:p-8 ${route === "account-guide" ? "max-w-none" : "max-w-[1680px]"}`}>
            {route === "overview" ? (
              <>
                <div className="mb-6 flex items-start justify-between gap-4">
                  <div>
                    <div className="mb-2 flex flex-wrap items-center gap-2.5">
                      <h1 className="text-[25px] font-semibold tracking-[-0.035em] text-slate-900 sm:text-[28px]">
                        {t("Tổng quan")}
                      </h1>
                      {demo && (
                        <span className="rounded-md border border-slate-200 bg-surface px-2 py-0.5 text-[12px] font-medium text-slate-500">
                          {t("Dữ liệu mẫu")}
                        </span>
                      )}
                    </div>
                    <p className="text-[14px] leading-relaxed text-slate-500 sm:text-[15px]">
                      {t(
                        "Tình hình kinh doanh của bạn, gọn trong một góc nhìn.",
                      )}
                    </p>
                  </div>
                  <span className="mt-1 flex shrink-0 items-center gap-2 rounded-lg border border-slate-200 bg-surface px-3 py-2 text-[14px] font-medium tabular-nums text-slate-600">
                    <CalendarDays size={14} className="text-slate-400" />
                    {currentYear}
                  </span>
                </div>

                <div className="grid min-w-0 grid-cols-1 items-start gap-6 xl:grid-cols-[minmax(0,7fr)_minmax(0,3fr)]">
                  <div className="min-w-0 space-y-6">
                    <section
                      aria-label={t("Chỉ số tài chính")}
                      className="grid grid-cols-1 gap-4 min-[600px]:grid-cols-3"
                    >
                      {[
                        {
                          label: t("Thu nhập"),
                          amount: financialData.income,
                          change: financialData.incomeChange,
                          icon: ArrowDownLeft,
                          trend: TrendingUp,
                          color: "emerald",
                        },
                        {
                          label: t("Chi phí"),
                          amount: financialData.expenses,
                          change: financialData.expenseChange,
                          icon: ArrowUpRight,
                          trend: TrendingDown,
                          color: "rose",
                        },
                        {
                          label: t("Kết quả"),
                          amount: financialData.result,
                          icon: Wallet,
                          color: "blue",
                        },
                      ].map(
                        ({
                          label,
                          amount,
                          change,
                          icon: Icon,
                          trend: Trend,
                          color,
                        }) => (
                          <div
                            key={t(label)}
                            className={`${cardClass} min-w-0 p-5`}
                          >
                            <div className="mb-4 flex items-center justify-between gap-2">
                              <span className="text-[14px] font-medium text-slate-500">
                                {t(label)}
                              </span>
                              <Icon
                                size={16}
                                strokeWidth={1.7}
                                className="shrink-0 text-slate-400"
                              />
                            </div>
                            <p className="whitespace-nowrap text-[26px] font-semibold leading-none tracking-[-0.035em] tabular-nums text-slate-900 min-[600px]:text-[clamp(1.125rem,1.65vw,1.75rem)]">
                              {money(amount)}
                            </p>
                            <div className="mt-4 flex flex-wrap items-center gap-1.5 text-[12px] leading-5">
                              {Trend && Number.isFinite(change) ? (
                                <>
                                  <span
                                    className={`inline-flex items-center gap-1 rounded-md px-1.5 py-0.5 font-medium ${color === "emerald" ? "bg-emerald-50 text-emerald-700" : "bg-rose-50 text-rose-600"}`}
                                  >
                                    <Trend size={11} strokeWidth={2} />
                                    {percent(change)}
                                  </span>
                                  <span className="text-slate-400">
                                    {t("so với cùng kỳ")}
                                  </span>
                                </>
                              ) : (
                                <>
                                  <span className="size-1.5 rounded-full bg-blue-500" />
                                  <span className="text-slate-400">
                                    {t(Trend ? "Chưa có số so sánh" : "Lợi nhuận trước thuế")}
                                  </span>
                                </>
                              )}
                            </div>
                          </div>
                        ),
                      )}
                    </section>

                    <section
                      aria-labelledby="profit-chart-title"
                      className={`${cardClass} overflow-hidden p-5 sm:p-6`}
                    >
                      <div className="flex flex-wrap items-start justify-between gap-3">
                        <div>
                          <h2
                            id="profit-chart-title"
                            className="text-[16px] font-semibold tracking-[-0.015em] text-slate-900"
                          >
                            {t("Lợi nhuận theo tháng")}
                          </h2>
                          <p className="mt-1.5 text-[13px] text-slate-400">
                            {t("Hiệu quả kinh doanh trong năm")} {currentYear}
                          </p>
                        </div>
                        <span className="flex items-center gap-1.5 pt-0.5 text-[12px] text-slate-500">
                          <span className="size-1.5 rounded-full bg-blue-500" />
                          {t("Lợi nhuận")}
                        </span>
                      </div>
                      <div className="mt-6 flex flex-wrap items-baseline gap-3">
                        <span className="text-2xl font-semibold tracking-[-0.035em] tabular-nums text-slate-900">
                          {money(financialData.result)}
                        </span>
                        <span className={`${Number.isFinite(financialData.resultChange) ? "flex" : "hidden"} items-center gap-1 text-[12px] font-medium text-emerald-600`}>
                          <TrendingUp size={12} />
                          {percent(financialData.resultChange ?? 0)}
                          <span className="ml-1 font-normal text-slate-400">
                            {t("cùng kỳ")}
                          </span>
                        </span>
                      </div>
                      {chartPoints.length ? (
                        <>
                          <div
                            className="relative mt-4 h-48 sm:h-52 2xl:h-60"
                            onPointerMove={(event) => {
                              const bounds =
                                event.currentTarget.getBoundingClientRect();
                              setHoveredMonth(
                                Math.round(
                                  Math.max(
                                    0,
                                    Math.min(
                                      1,
                                      (event.clientX - bounds.left) /
                                        bounds.width,
                                    ),
                                  ) *
                                    (chartPoints.length - 1),
                                ),
                              );
                            }}
                            onPointerLeave={() => setHoveredMonth(null)}
                          >
                            {activeMonth && (
                              <div
                                aria-live="polite"
                                className="pointer-events-none absolute top-0 z-10 -translate-x-1/2 rounded-lg bg-slate-900 px-3 py-2 text-[12px] text-white shadow-lg"
                                style={{
                                  left: `${Math.max(13, Math.min(87, activeMonth.x / 10))}%`,
                                }}
                              >
                                <span className="mr-2 text-slate-300">
                                  {activeMonth.label}
                                </span>
                                <span className="font-medium tabular-nums">
                                  {money(activeMonth.value)}
                                </span>
                              </div>
                            )}
                            <svg
                              role="img"
                              aria-label={t(
                                "Biểu đồ lợi nhuận theo tháng, năm {0}",
                                {
                                  0: currentYear,
                                },
                              )}
                              className="h-full w-full overflow-visible"
                              viewBox="0 0 1000 240"
                              preserveAspectRatio="none"
                            >
                              <defs>
                                <linearGradient
                                  id={gradientId}
                                  x1="0"
                                  y1="0"
                                  x2="0"
                                  y2="1"
                                >
                                  <stop
                                    offset="0%"
                                    stopColor="#3b82f6"
                                    stopOpacity="0.19"
                                  />
                                  <stop
                                    offset="90%"
                                    stopColor="#3b82f6"
                                    stopOpacity="0.015"
                                  />
                                </linearGradient>
                              </defs>
                              <path
                                d={chartArea}
                                fill={`url(#${gradientId})`}
                              />
                              <path
                                d={chartLine}
                                fill="none"
                                stroke="#3b82f6"
                                strokeWidth="2.5"
                                vectorEffect="non-scaling-stroke"
                                strokeLinecap="round"
                              />
                              {activeMonth && (
                                <>
                                  <line
                                    x1={activeMonth.x}
                                    x2={activeMonth.x}
                                    y1={activeMonth.y}
                                    y2="225"
                                    stroke="#93c5fd"
                                    strokeDasharray="4 5"
                                    vectorEffect="non-scaling-stroke"
                                  />
                                  <circle
                                    cx={activeMonth.x}
                                    cy={activeMonth.y}
                                    r="5"
                                    fill="#fff"
                                    stroke="#3b82f6"
                                    strokeWidth="2.5"
                                    vectorEffect="non-scaling-stroke"
                                  />
                                </>
                              )}
                            </svg>
                          </div>
                          <div className="mt-1 flex justify-between gap-1">
                            {monthlyData.map((month, index) => (
                              <button
                                key={`${
                                  monthlyData === mockMonthlyData
                                    ? new Intl.DateTimeFormat(numberLocale, {
                                        month: "short",
                                      }).format(new Date(currentYear, index, 1))
                                    : month.label
                                }-${index}`}
                                onFocus={() => setHoveredMonth(index)}
                                onBlur={() => setHoveredMonth(null)}
                                onClick={() => setHoveredMonth(index)}
                                aria-label={`${
                                  monthlyData === mockMonthlyData
                                    ? new Intl.DateTimeFormat(numberLocale, {
                                        month: "short",
                                      }).format(new Date(currentYear, index, 1))
                                    : month.label
                                }: ${money(month.value)}`}
                                className={`rounded px-0.5 py-1 text-[12px] text-slate-400 transition-colors hover:text-blue-600 sm:text-[12px] ${focusClass} ${index % 2 ? "hidden min-[450px]:block" : ""}`}
                              >
                                {monthlyData === mockMonthlyData
                                  ? new Intl.DateTimeFormat(numberLocale, {
                                      month: "short",
                                    }).format(new Date(currentYear, index, 1))
                                  : month.label}
                              </button>
                            ))}
                          </div>
                        </>
                      ) : (
                        <div className="flex h-64 items-center justify-center text-[16px] text-slate-400">
                          {t("Chưa có dữ liệu lợi nhuận.")}
                        </div>
                      )}
                    </section>

                    <section
                      aria-labelledby="transactions-title"
                      className={`${cardClass} overflow-hidden`}
                    >
                      <div className="flex items-center justify-between gap-3 px-5 pb-3 pt-5 sm:px-6 sm:pt-6">
                        <div>
                          <h2
                            id="transactions-title"
                            className="text-[16px] font-semibold tracking-[-0.015em] text-slate-900"
                          >
                            {L("Siste kjøp og salg", "Recent purchases and sales", "Mua và bán gần đây")}
                          </h2>
                          <p className="mt-1.5 text-[13px] text-slate-400">
                            {L("Nylig registrerte fakturaer og kjøp", "Recently recorded invoices and purchases", "Hóa đơn và giao dịch mua được ghi gần đây")}
                          </p>
                        </div>
                        <span className="flex shrink-0 flex-wrap justify-end gap-3 text-[13px] font-medium text-blue-600"><button onClick={() => navigate('purchases')} className={focusClass}>{L('Se alle kjøp','All purchases','Tất cả mua')}</button><button onClick={() => navigate('sales')} className={focusClass}>{L('Se alle salg','All sales','Tất cả bán')}</button></span>
                      </div>
                      {query && (
                        <div className="mx-5 mb-2 flex items-center justify-between rounded-lg bg-slate-50 px-3 py-2 text-[14px] text-slate-500 sm:mx-6">
                          <span>
                            {recentDocuments.length} {t("kết quả cho “")}{" "}
                            {query}”
                          </span>
                          <button
                            aria-label={t("Xóa tìm kiếm")}
                            onClick={() => setQuery("")}
                            className={`rounded p-1 ${focusClass}`}
                          >
                            <X size={13} />
                          </button>
                        </div>
                      )}
                      <div className="divide-y divide-slate-100">
                        {recentDocuments.map(item => {
                          const sale = item.source === 'invoice' || (item.status === 'draft' && item.type === 'income');
                          const total = Math.abs(Number(item.totalAmount ?? item.amount ?? 0));
                          const remaining = Number(item.remainingAmount ?? total);
                          const stateLabel = item.status === 'draft' ? L('Utkast','Draft','Bản nháp') : item.status === 'credited' ? L('Kreditert','Credited','Đã ghi có') : item.isSettled ? L('Betalt','Paid','Đã thanh toán') : item.isOverdue ? L('Forfalt','Overdue','Quá hạn') : remaining < total ? L('Delvis betalt','Partially paid','Đã trả một phần') : L('Utestående','Outstanding','Chưa thanh toán');
                          return <button key={item.id} type="button" onClick={() => openTransaction(item)} className={`group flex w-full items-center gap-3 px-5 py-4 text-left hover:bg-slate-50 sm:px-6 ${focusClass}`}>
                            <span className={`flex size-9 shrink-0 items-center justify-center rounded-lg ${sale ? 'bg-emerald-50 text-emerald-600' : 'bg-slate-100 text-slate-500'}`}>{sale ? <ArrowDownLeft size={17}/> : <ArrowUpRight size={17}/>}</span>
                            <span className="min-w-0 flex-1"><span className="block truncate text-[15px] font-semibold text-slate-900">{item.partnerName || item.name || '—'}</span><span className="mt-1 block truncate text-[13px] text-slate-500">{sale ? L('Salg','Sale','Bán') : L('Kjøp','Purchase','Mua')} · {item.invoiceNumber || item.reference || (item.number ? `#${item.number}` : L('Utkast','Draft','Bản nháp'))} · {item.date ? dateLabel(item.date) : '—'}</span></span>
                            <span className="text-right"><span className="block whitespace-nowrap text-[14px] font-medium tabular-nums text-slate-800">{money(total,2)}</span><span className="mt-1 block text-[12px] text-slate-500">{stateLabel}</span></span>
                          </button>;
                        })}
                      </div>
                      {recentDocuments.some(item => !Number.isFinite(Date.parse(item.createdAt || ''))) && (
                        <p className="px-5 pb-4 pt-2 text-[12px] text-slate-400 sm:px-6">{L('Eldre dokumenter mangler opprettelsestid og vises etter bilagsnummer; utkast uten nummer etter en stabil ID.', 'Older documents have no creation time and use voucher number order; unnumbered drafts use a stable ID.', 'Chứng từ cũ thiếu thời điểm tạo được xếp theo số chứng từ; bản nháp chưa có số dùng mã ổn định.')}</p>
                      )}
                      {!recentDocuments.length && (
                        <div className="px-6 py-12 text-center">
                          <Search
                            size={22}
                            className="mx-auto mb-3 text-slate-300"
                          />
                          <p className="text-[16px] text-slate-500">
                            {query
                              ? t("Không tìm thấy giao dịch phù hợp.")
                              : t("Chưa có giao dịch nào.")}
                          </p>
                        </div>
                      )}
                    </section>
                  </div>

                  <aside
                    aria-label={t("Trung tâm xử lý")}
                    className="grid min-w-0 gap-6 md:grid-cols-2 xl:grid-cols-1"
                  >
                    <section className={`${cardClass} min-w-0 overflow-hidden`} aria-label={t("Đối chiếu ngân hàng")}>
                      <div className="flex items-center justify-between gap-3 px-5 pt-5 pb-3"><h2 className="text-[16px] font-semibold text-slate-900">{t("Đối chiếu ngân hàng")}</h2><button onClick={()=>navigate("bank")} aria-label={t("Mở đối chiếu ngân hàng")} className="rounded-md p-1 text-slate-400 hover:bg-slate-50 hover:text-blue-600"><ArrowUpRight size={17}/></button></div>
                      <div className="divide-y divide-slate-100">{dashboardBankAccounts.map(account=><button key={account.key} onClick={()=>{setSelectedBankAccount(account.code);setSelectedBankID(account.id);navigate("bank")}} className="flex w-full items-center gap-3 px-5 py-4 text-left hover:bg-slate-50"><span className={`flex size-9 shrink-0 items-center justify-center rounded-lg ${account.status==='reconciled'?'bg-emerald-50 text-emerald-600':'bg-slate-100 text-slate-400'}`}>{account.status==='reconciled'?<Check size={17}/>:<Building2 size={17}/>}</span><span className="min-w-0 flex-1"><span className="block truncate text-[14px] font-medium text-slate-800">{account.identity || account.name}</span><span className="mt-1 block text-[12px] text-slate-400">{account.status==='reconciled'?t("Đã đối chiếu đến {0}",{0:dateLabel(account.reconciledOn,{day:'2-digit',month:'2-digit',year:'numeric'})}):account.status==='shared'?t("Dùng chung tài khoản sổ cái với ngân hàng khác — không thể đối chiếu độc lập"):account.status==='pending'&&account.lastReconciledThrough?t("Đã đối chiếu đến {0} · Có sao kê mới chờ đối chiếu",{0:dateLabel(account.lastReconciledThrough,{day:'2-digit',month:'2-digit',year:'numeric'})}):account.status==='pending'?t("Chưa đối chiếu"):t("Chưa có đối chiếu nào")}</span></span><span className="shrink-0 whitespace-nowrap text-[14px] font-medium tabular-nums text-slate-700">{account.balance==null?'—':money(account.balance,2)}</span></button>)}</div>
                      {displayedBankAccounts.length===0&&<button onClick={()=>navigate("settings")} className="block w-full px-5 py-4 text-left text-[14px] text-slate-500 hover:bg-slate-50">{t("Chưa cấu hình tài khoản ngân hàng")}</button>}
                      {displayedBankAccounts.length>dashboardBankAccounts.length&&<button onClick={()=>navigate("bank")} className="w-full border-t border-slate-100 px-5 py-3 text-left text-[14px] font-medium text-blue-600 hover:bg-slate-50">{t("Xem tất cả")} ({displayedBankAccounts.length})</button>}
                    </section>
                    {companyVATRegistered&&currentVATPeriod&&<button onClick={()=>navigate("mva")} className={`${cardClass} min-w-0 p-5 text-left transition hover:border-blue-300`}>
                      <span className="flex items-center justify-between gap-3"><span className="text-[14px] font-medium text-slate-700">{t(currentVATPeriod.completedOn?"MVA đã quyết toán":currentVATPeriod.payable===0?"MVA trong kỳ":currentVATPeriod.payable<0?"MVA được hoàn":"MVA phải thanh toán")}</span><ArrowUpRight size={16} className="shrink-0 text-slate-400"/></span>
                      <span className="mt-3 block text-[21px] font-semibold tabular-nums text-slate-900">{money(currentVATPeriod.completedOn?0:currentVATPeriod.remaining,2)}</span>
                      <span className="mt-2 block text-[12px] leading-5 text-slate-400">{dateLabel(currentVATPeriod.startDate,{day:'numeric',month:'short'})} – {dateLabel(currentVATPeriod.endDate,{day:'numeric',month:'short',year:'numeric'})}{!currentVATPeriod.completedOn&&currentVATPeriod.status!=="submittedExternal"?' · '+t("Tạm tính"):''}</span>
                    </button>}
                    <section
                      aria-labelledby="actions-title"
                      className={`${cardClass} min-w-0 overflow-hidden`}
                    >
                      <div className="flex items-center gap-2.5 px-5 pb-5 pt-5">
                        <span className="flex size-7 items-center justify-center rounded-lg bg-amber-50 text-amber-600">
                          <AlertCircle size={16} strokeWidth={1.8} />
                        </span>
                        <h2
                          id="actions-title"
                          className="flex-1 text-[16px] font-semibold tracking-[-0.015em] text-slate-900"
                        >
                          {t("Cần xử lý")}
                        </h2>
                        <span className="flex size-5 items-center justify-center rounded-md bg-slate-100 text-[12px] font-semibold tabular-nums text-slate-500">
                          {pendingActions.length}
                        </span>
                      </div>
                      <div className="mx-5 border-t border-slate-100 pb-4 pt-4">
                        <div className="mb-3 flex items-center justify-between gap-2">
                          <h3 className="text-[13px] font-medium text-slate-500">
                            {t("Khách phải trả")}
                          </h3>
                          <span className="rounded bg-slate-100 px-1.5 py-0.5 text-[12px] font-medium text-slate-500">
                            {receivables.length} {t("hóa đơn")}
                          </span>
                        </div>
                        <p className="mb-3 whitespace-nowrap text-[22px] font-semibold leading-none tracking-[-0.03em] tabular-nums text-slate-900">
                          {money(
                            receivables.reduce(
                              (sum, action) => sum + action.amount,
                              0,
                            ),
                          )}
                        </p>
                        <div className="space-y-0.5">
                          {receivables.filter(matchesQuery).map(actionRow)}
                        </div>
                        {!receivables.filter(matchesQuery).length && (
                          <p className="py-2 text-[14px] text-slate-400">
                            {t("Không có hóa đơn cần xử lý.")}
                          </p>
                        )}
                      </div>
                      <div className="m-3 mt-0 rounded-lg border border-rose-100/70 bg-rose-50/60 px-3.5 pb-2 pt-4">
                        <div className="mb-3 flex items-center justify-between gap-2">
                          <h3 className="text-[13px] font-medium text-rose-700">
                            {t("Phải trả NCC")}
                          </h3>
                          {payables.some((action) => action.urgent) && (
                            <span className="rounded bg-rose-100 px-1.5 py-0.5 text-[12px] font-medium text-rose-700">
                              {t("Đến hạn")}
                            </span>
                          )}
                        </div>
                        <p className="mb-3 whitespace-nowrap text-[22px] font-semibold leading-none tracking-[-0.03em] tabular-nums text-rose-700">
                          {money(
                            payables.reduce(
                              (sum, action) => sum + action.amount,
                              0,
                            ),
                          )}
                        </p>
                        <div>
                          {payables.filter(matchesQuery).map(actionRow)}
                        </div>
                        {!payables.filter(matchesQuery).length && (
                          <p className="pb-3 text-[14px] text-slate-500">
                            {t("Không có hóa đơn cần xử lý.")}
                          </p>
                        )}
                      </div>
                      <button
                        onClick={() => navigate("actions")}
                        className={`flex w-full items-center justify-center gap-1.5 border-t border-slate-100 py-3.5 text-[13px] font-medium text-slate-500 transition-colors hover:bg-slate-50 hover:text-blue-600 ${focusClass}`}
                      >
                        {t("Xem tất cả hóa đơn")}
                        <ArrowRight size={13} />
                      </button>
                    </section>

                    <section
                      aria-labelledby="events-title"
                      className={`${cardClass} min-w-0 p-5`}
                    >
                      <div className="mb-6 flex items-center justify-between gap-2">
                        <h2
                          id="events-title"
                          className="text-[16px] font-semibold tracking-[-0.015em] text-slate-900"
                        >
                          {t("Sự kiện sắp tới")}
                        </h2>
                        <button aria-label={t(eventsCollapsed?"Mở sự kiện":"Thu gọn sự kiện")} aria-expanded={!eventsCollapsed} onClick={()=>setEventsCollapsed(!eventsCollapsed)} className={`rounded-md p-1.5 text-slate-500 hover:bg-slate-100 ${focusClass}`}><ChevronDown size={18} className={eventsCollapsed?"":"rotate-180"}/></button>
                      </div>
                      {!eventsCollapsed&&<><ol className="ml-2 border-l border-slate-200">
                        {(showAllEvents?events:events.slice(0,3)).map((event, index) => (
                          <li
                            key={event.id}
                            className={`relative pl-5 ${index < (showAllEvents?events.length:Math.min(events.length,3)) - 1 ? "pb-7" : "pb-1"}`}
                          >
                            <button
                              onClick={() => toggleEvent(event)}
                              aria-label={`${isCompleted(event) ? t("Bỏ hoàn thành") : t("Hoàn thành")}: ${t(event.title)}`}
                              role="checkbox"
                              aria-checked={isCompleted(event)}
                              className={`absolute -left-[11px] top-0 flex size-[21px] items-center justify-center rounded-full ring-4 ring-white transition-colors ${focusClass} ${isCompleted(event) ? "bg-blue-600 text-white" : index === 0 ? "border-2 border-blue-500 bg-surface" : "border-2 border-slate-300 bg-surface hover:border-blue-500"}`}
                            >
                              {isCompleted(event) && (
                                <Check size={9} strokeWidth={3} />
                              )}
                            </button>
                            <p className="mb-1.5 text-[12px] font-medium tabular-nums text-slate-400">
                              {dateLabel(event.date, {
                                day: "numeric",
                                month: "long",
                                year: "numeric",
                              })}
                            </p>
                            <h3
                              className={`text-[14px] font-medium leading-5 ${isCompleted(event) ? "text-slate-400 line-through" : "text-slate-700"}`}
                            >
                              {t(event.title)}
                            </h3>
                            <p className="mt-1 text-[12px] leading-relaxed text-slate-400">
                              {t(event.description)}
                            </p>
                            {event.category==="bank"&&<button onClick={()=>navigate("bank")} className="mt-2 text-sm font-medium text-blue-600 hover:underline">{t("Mở đối chiếu ngân hàng")}</button>}
                            {(event.kind==="vat" || event.kind==="vatPayment")&&<button onClick={()=>navigate("mva")} className="mt-2 text-sm font-medium text-blue-600 hover:underline">{t(event.kind==="vatPayment"?"Đăng ký thanh toán MVA":"Mở kỳ MVA")}</button>}
                            {isCompleted(event) && (
                              <span className="mt-2 inline-block rounded bg-blue-50 px-1.5 py-0.5 text-[12px] font-medium text-blue-600">
                                {t("Hoàn thành")}
                              </span>
                            )}
                          </li>
                        ))}
                      </ol>
                      {events.length>3&&<button onClick={()=>setShowAllEvents(!showAllEvents)} className={`mt-5 flex w-full items-center justify-center gap-2 border-t border-slate-100 pt-4 text-[14px] font-medium text-blue-600 ${focusClass}`}>{t(showAllEvents?"Hiện ít hơn":"Xem tất cả")} {!showAllEvents&&`(${events.length})`}</button>}
                      {!events.length && (
                        <p className="py-6 text-center text-[14px] text-slate-400">
                          {t("Bạn đã xử lý hết sự kiện sắp tới.")}
                        </p>
                      )}</>}
                    </section>
                  </aside>
                </div>
              </>
            ) : (
              renderWorkspace()
            )}
            {lastDelivery&&route==="sales"&&<button onClick={()=>setDialog({type:"invoice-delivery",title:"Gửi hóa đơn",delivery:lastDelivery})} className="mt-5 flex w-full items-center justify-between gap-3 rounded-xl border border-blue-100 bg-blue-50 p-4 text-left text-sm text-blue-700"><span>{t('Hóa đơn {0} đã phát hành',{0:lastDelivery.invoice.number})}</span><span className="flex items-center gap-2">{t('Mở lựa chọn gửi')}<ArrowRight size={16}/></span></button>}
            <footer className="flex flex-wrap items-center justify-between gap-2 pb-1 pt-6 text-[12px] text-slate-400">
              <span>
                {displayCompany}{" "}
                <span className="px-1.5 text-slate-300">/</span>{" "}
                {t("Năm tài chính")} {currentYear}
              </span>
              <span>
                {demo
                  ? t("Bản xem thử · Dữ liệu mẫu")
                  : t("{0} · Năm {1}", {
                      0: currency,
                      1: currentYear,
                    })}
              </span>
            </footer>
          </div>
        </main>
      </div>

      {dialog && [dialog.parentDialog, dialog].filter(Boolean).map((layer) => {
        const active = layer === dialog;
        const dialogForLayer = layer;
        return ((dialog) => (
        <div
          key={`${dialog.type}:${dialog.data?.id || dialog.data?.purchaseID || dialog.data?.documentID || ''}`}
          hidden={!active}
          aria-hidden={!active || undefined}
          style={active ? undefined : { display: 'none' }}
          className="fixed inset-0 z-[80] flex items-center justify-center bg-slate-950/60 p-4 backdrop-blur-[4px]"
          onMouseDown={(event) => {
            if (event.target === event.currentTarget) {
              if (active) closeTopDialog();
            }
          }}
        >
          <section
            ref={active ? dialogRef : undefined}
            onChangeCapture={() => { if (active && dialog.parentDialog) setDialogDirty(true); }}
            role="dialog"
            aria-modal="true"
            aria-labelledby="dashboard-dialog-title"
            onClick={(event) => event.stopPropagation()}
            style={{
              minWidth: dialog.type === "record-payment" || (dialog.type === "delete-draft" || dialog.type === "inbox-bulk-delete") ? "340px" : "420px",
              minHeight: dialog.type === "record-payment" || (dialog.type === "delete-draft" || dialog.type === "inbox-bulk-delete") ? "auto" : "300px",
              maxHeight: "95dvh",
              maxWidth:
                dialog.type === "record-payment" || (dialog.type === "delete-draft" || dialog.type === "inbox-bulk-delete")
                  ? "440px"
                  : dialogSize === "full"
                  ? "96vw"
                  : dialogSize === "wide" ||
                    dialog.type === "pdf" ||
                    dialog.type === "account-guide-modal" ||
                    ((dialog.type === "transaction" || dialog.type === "action" || dialog.type === "invoice-detail") && showDocPreview)
                  ? "1140px"
                  : "860px",
              transform: `translate(${dialogOffset.x}px, ${dialogOffset.y}px)`,
              ...(dialogCustomSize.width ? { width: `${dialogCustomSize.width}px`, maxWidth: "96vw" } : {}),
              ...(dialogCustomSize.height ? { height: `${dialogCustomSize.height}px` } : {}),
            }}
            className={`relative flex w-full ${
              dialog.type === "record-payment" || (dialog.type === "delete-draft" || dialog.type === "inbox-bulk-delete")
                ? "max-h-[90dvh] max-w-[520px]"
                : dialogSize === "full"
                ? "h-[94dvh] max-h-[94dvh] max-w-[96vw]"
                : dialogSize === "wide" ||
                  dialog.type === "pdf" ||
                  dialog.type === "account-guide-modal" ||
                  ((dialog.type === "transaction" || dialog.type === "action" || dialog.type === "invoice-detail") && showDocPreview)
                ? "max-h-[92dvh] max-w-[1140px]"
                : "max-h-[92dvh] max-w-[820px]"
            } flex-col overflow-hidden rounded-2xl border border-slate-700/70 bg-surface shadow-2xl shadow-black/40 transition-[max-width] duration-150`}
          >
            <div
              onMouseDown={startDialogDrag}
              title={L("Hold og dra for å flytte vinduet", "Hold and drag to move the window", "Giữ chuột để kéo di chuyển cửa sổ")}
              className="flex shrink-0 cursor-move select-none items-center justify-between gap-4 border-b border-slate-200/20 px-6 py-4"
            >
              <div className="flex flex-wrap items-center gap-3">
                <h2
                  id="dashboard-dialog-title"
                  className="text-base font-bold tracking-tight text-slate-900"
                >
                  {t(dialog.title)}
                </h2>
                {dialog.type !== "record-payment" && dialog.type !== "delete-draft" && (
                  <div className="flex items-center rounded-lg border border-slate-200 bg-slate-100 p-0.5 text-[12px]">
                    {[
                      ["normal", L("Standard", "Standard", "Chuẩn")],
                      ["wide", L("Bred", "Wide", "Rộng")],
                      ["full", L("Fullskjerm", "Fullscreen", "Toàn màn hình")],
                    ].map(([sz, lbl]) => {
                      const effectiveSize =
                        dialogSize === "normal" &&
                        (dialog.type === "pdf" ||
                          dialog.type === "account-guide-modal" ||
                          ((dialog.type === "transaction" || dialog.type === "action" || dialog.type === "invoice-detail") && showDocPreview))
                          ? "wide"
                          : dialogSize;
                      return (
                        <button
                          key={sz}
                          type="button"
                          onClick={() => {
                            setDialogCustomSize({ width: null, height: null });
                            if (sz === "normal" && showDocPreview) {
                              setShowDocPreview(false);
                            }
                            setDialogSize(sz);
                            rememberDialogSize(dialog.type, sz);
                          }}
                          className={`rounded-md px-2.5 py-1 font-medium transition-colors ${
                            effectiveSize === sz && !dialogCustomSize.height
                              ? "bg-blue-600 text-white shadow-sm"
                              : "text-slate-600 hover:text-slate-900"
                          }`}
                        >
                          {lbl}
                        </button>
                      );
                    })}
                  </div>
                )}
              </div>
              <div className="flex items-center gap-1.5">
                {(dialog.type === "transaction" || dialog.type === "action" || dialog.type === "invoice-detail") &&
                  ((Array.isArray(dialog.data?.files) && dialog.data.files.length > 0) ||
                    dialog.data?.attachmentURL ||
                    dialog.data?.fileURL ||
                    dialog.data?.pdfURL ||
                    dialog.data?.documentURL) && (
                    <button
                      type="button"
                      onClick={() => setShowDocPreview((p) => !p)}
                      className={`inline-flex items-center gap-1.5 rounded-lg border px-2.5 py-1.5 text-[12px] font-medium transition-colors ${
                        showDocPreview
                          ? "border-blue-600 bg-blue-600 text-white shadow-sm"
                          : "border-slate-200 bg-slate-100 text-slate-700 hover:bg-slate-200"
                      }`}
                    >
                      <Eye size={14} />
                      <span>
                        {showDocPreview
                          ? selectedLanguage === "vi"
                            ? "Ẩn chứng từ"
                            : selectedLanguage === "en"
                            ? "Hide voucher"
                            : "Skjul bilag"
                          : selectedLanguage === "vi"
                          ? "Xem chứng từ"
                          : selectedLanguage === "en"
                          ? "View voucher"
                          : "Vis bilag"}
                      </span>
                    </button>
                  )}
                {dialog.type !== "record-payment" && dialog.type !== "delete-draft" && (
                  <button
                    type="button"
                    title={dialogSize === "full" ? L("Normal størrelse", "Normal size", "Kích thước thường") : L("Maksimer vindu", "Maximize window", "Phóng to cửa sổ")}
                    onClick={() => {
                      setDialogCustomSize({ width: null, height: null });
                      const nextSize = dialogSize === "full" ? "normal" : "full";
                      setDialogSize(nextSize);
                      rememberDialogSize(dialog.type, nextSize);
                    }}
                    className={`rounded-lg p-2 text-slate-400 hover:bg-slate-100 hover:text-slate-700 ${focusClass}`}
                  >
                    {dialogSize === "full" ? <Minimize2 size={16} /> : <Maximize2 size={16} />}
                  </button>
                )}
                <button
                  aria-label={t("Đóng cửa sổ")}
                  onClick={() => closeTopDialog()}
                  className={`-mr-1 rounded-lg p-2 text-slate-400 hover:bg-slate-100 hover:text-slate-700 ${focusClass}`}
                >
                  <X size={18} />
                </button>
              </div>
            </div>
            <div className="flex-1 min-h-0 overflow-y-auto p-6">
              {dialog.type === "account-guide-modal" && (
                <AccountGuideView
                  language={selectedLanguage}
                  t={t}
                  isPickerModal={true}
                  companyAccounts={chartOfAccounts && chartOfAccounts.length > 0 ? chartOfAccounts : accounts || []}
                  initialTab={dialog.kind === "purchase" ? "kjop" : dialog.kind === "sale" ? "salg" : "all"}
                  onBack={() => setDialog(null)}
                  onSelectAccount={(acc) => {
                    setToast(`Valgt konto: ${acc.code} · ${acc.name_no || acc.name}`);
                    setDialog(null);
                  }}
                />
              )}
              {dialog.type==="invoice-delivery"&&<InvoiceDelivery delivery={dialog.delivery} t={t} clients={emailClients} onCompose={onComposeInvoiceEmail} onDownload={async pdf=>{if(onExportPDF)return onExportPDF(pdf);const a=document.createElement('a');a.href=`data:application/pdf;base64,${pdf.data}`;a.download=pdf.filename;a.click();}}/>}
              {dialog.type==='profiles'&&<CompanySwitcher profiles={companyProfiles} archived={archivedCompanyProfiles} activeID={profileID} preview={saftPreview} onSwitch={onSwitchProfile} onCreate={onCreateProfile} onArchive={onArchiveProfile} onRestore={onRestoreProfile} onPreviewTransfer={onPreviewTransfer} onImportTransfer={onImportTransfer} onConnectSync={onConnectSync} onClose={()=>setDialog(null)} t={t}/>}
              {dialog.type === "pdf" && (
                <div>
                  {templateSelector()}
                  <PDFPreview
                    url={dialog.url}
                    title={dialog.filename || dialog.title || "Faktura.pdf"}
                    language={selectedLanguage}
                    className="h-[65dvh] w-full"
                    onOpenExternal={() => handleOpenExternalFile({ url: dialog.url, name: dialog.filename || "Faktura.pdf" })}
                  />
                  <div className="mt-4 flex flex-wrap items-center justify-between gap-3">
                    <p className="text-[13px] text-slate-400">
                      {t("Bản nháp · Chưa phát hành")}
                    </p>
                    <a
                      href={dialog.url}
                      download={dialog.filename}
                      className={`${primaryButtonClass} ${focusClass}`}
                    >
                      <Download size={14} />
                      {t("Tải PDF nháp")}
                    </a>
                  </div>
                </div>
              )}
              {(dialog.type === "add-bank-account" || dialog.type === "bank-account") && (() => {
                const account = dialog.account;
                return (
                  <BankAccountDialogForm
                    account={account}
                    onSave={handleSaveBankAccount}
                    onCancel={() => setDialog(null)}
                    t={t}
                    language={selectedLanguage}
                    isOnlyAccount={configuredBankAccounts.length === 0}
                    chartOfAccounts={chartOfAccounts}
                  />
                );
              })()}
              {dialog.type === "contact" && (() => {
                const isEdit = Boolean(dialog.isEdit);
                const c = dialog.contact || {};
                return (
                  <form
                    className="space-y-4"
                    onSubmit={async (event) => {
                      event.preventDefault();
                      const values = new FormData(event.currentTarget);
                      const name = String(values.get("name")).trim();
                      if (!name) return;

                      // Duplicate check
                      const isDup = contacts.some((item) => {
                        if (isEdit && (item.id === c.id || item.name.toLowerCase() === (c.name || "").toLowerCase())) {
                          return false; // Skip self
                        }
                        return item.name.toLowerCase() === name.toLowerCase();
                      });
                      if (isDup) {
                        setToast(t("Đối tượng này đã có trong danh sách."));
                        return;
                      }

                      const payload = {
                        id: c.id,
                        originalName: c.name,
                        name,
                        type: String(values.get("type")),
                        orgNumber: String(values.get("orgNumber") || "").trim(),
                        email: String(values.get("email") || "").trim(),
                        phone: String(values.get("phone") || "").trim(),
                        address: String(values.get("address") || "").trim(),
                        postalCode: String(values.get("postalCode") || "").trim(),
                        city: String(values.get("city") || "").trim(),
                      };

                      if (onSaveContact) {
                        try {
                          await onSaveContact(payload);
                        } catch (error) {
                          setToast(error.message, "error");
                          return;
                        }
                      }

                      setLocalContacts((items) => {
                        if (isEdit) {
                          const idx = items.findIndex((i) => (c.id && i.id === c.id) || i.name.toLowerCase() === (c.name || "").toLowerCase());
                          if (idx >= 0) {
                            const updated = [...items];
                            updated[idx] = { ...updated[idx], ...payload };
                            return updated;
                          }
                        }
                        return [...items, payload];
                      });

                      if (dialog.forEditor) {
                        // FIX3-I: an edit launched from the document editor
                        // also refreshes the draft's customer snapshot from
                        // the edited contact (the draft is unissued, so
                        // syncing is correct) and returns to the editor —
                        // it must not detour into the contact-detail dialog.
                        // A create from the editor only fills the name,
                        // exactly as before.
                        setEditor((previous) => ({
                          ...previous,
                          name,
                          ...(isEdit && payload.type === "Khách hàng"
                            ? {
                                customerAddress: payload.address,
                                customerPostalCode: payload.postalCode,
                                customerCity: payload.city,
                                customerOrgNumber: payload.orgNumber,
                                customerEmail: payload.email,
                              }
                            : {}),
                        }));
                      }

                      if (dialog.forEditor) {
                        setDialog(null);
                        setToast(
                          t(
                            isEdit
                              ? "Đã cập nhật thông tin đối tượng."
                              : "Đã thêm đối tượng mới.",
                          ),
                        );
                      } else if (isEdit) {
                        setDialog({
                          type: "contact-detail",
                          title: t("Thông tin đối tượng"),
                          data: { ...c, ...payload },
                        });
                        setToast(t("Đã cập nhật thông tin đối tượng."));
                      } else {
                        setDialog(null);
                        setToast(t("Đã thêm đối tượng mới."));
                      }
                    }}
                  >
                    <div className="grid gap-4 sm:grid-cols-2">
                      <div className="sm:col-span-2">
                        <label className="block text-[13px] font-medium text-slate-700">
                          {t("Tên đối tượng")} *
                          <input
                            name="name"
                            required
                            defaultValue={c.name || ""}
                            maxLength={160}
                            placeholder={t("Ví dụ: AS Norsk Mat hoặc Ola Nordmann")}
                            className={`${inputClass} mt-1.5`}
                          />
                        </label>
                      </div>

                      <div>
                        <label className="block text-[13px] font-medium text-slate-700">
                          {t("Loại đối tượng")}
                          <select
                            name="type"
                            defaultValue={c.type || dialog.contactType || "Khách hàng"}
                            className={`${inputClass} mt-1.5`}
                          >
                            <option value="Khách hàng">{t("Khách hàng")}</option>
                            <option value="Nhà cung cấp">{t("Nhà cung cấp")}</option>
                          </select>
                        </label>
                      </div>

                      <div>
                        <label className="block text-[13px] font-medium text-slate-700">
                          {t("Mã số DN (Org.nr)")}
                          <input
                            name="orgNumber"
                            defaultValue={c.orgNumber || ""}
                            maxLength={18}
                            placeholder="9 sifre (f.eks. 123 456 789)"
                            className={`${inputClass} mt-1.5 font-mono`}
                          />
                        </label>
                      </div>

                      <div>
                        <label className="block text-[13px] font-medium text-slate-700">
                          {t("Email")}
                          <input
                            type="email"
                            name="email"
                            defaultValue={c.email || ""}
                            placeholder="faktura@bedrift.example"
                            className={`${inputClass} mt-1.5`}
                          />
                        </label>
                      </div>

                      <div>
                        <label className="block text-[13px] font-medium text-slate-700">
                          {t("Điện thoại")}
                          <input
                            type="tel"
                            name="phone"
                            defaultValue={c.phone || ""}
                            placeholder="+47 ..."
                            className={`${inputClass} mt-1.5`}
                          />
                        </label>
                      </div>

                      <div className="sm:col-span-2">
                        <label className="block text-[13px] font-medium text-slate-700">
                          {t("Địa chỉ")}
                          <input
                            name="address"
                            defaultValue={c.address || ""}
                            placeholder={t("Gateadresse / Postboks")}
                            className={`${inputClass} mt-1.5`}
                          />
                        </label>
                      </div>

                      <div>
                        <label className="block text-[13px] font-medium text-slate-700">
                          {t("Mã bưu điện")}
                          <input
                            name="postalCode"
                            defaultValue={c.postalCode || ""}
                            maxLength={10}
                            placeholder="0150"
                            className={`${inputClass} mt-1.5`}
                          />
                        </label>
                      </div>

                      <div>
                        <label className="block text-[13px] font-medium text-slate-700">
                          {t("Thành phố / Tỉnh")}
                          <input
                            name="city"
                            defaultValue={c.city || ""}
                            placeholder="Oslo"
                            className={`${inputClass} mt-1.5`}
                          />
                        </label>
                      </div>
                    </div>

                    <div className="flex justify-end gap-2 border-t border-slate-100 pt-4">
                      <button
                        type="button"
                        onClick={() => {
                          if (isEdit) {
                            setDialog({
                              type: "contact-detail",
                              title: t("Thông tin đối tượng"),
                              data: c,
                            });
                          } else {
                            setDialog(null);
                          }
                        }}
                        className={`${secondaryButtonClass} ${focusClass}`}
                      >
                        {t("Hủy")}
                      </button>
                      <button
                        type="submit"
                        className={`${primaryButtonClass} ${focusClass}`}
                      >
                        <Check size={14} />
                        {isEdit ? t("Lưu thay đổi") : t("Thêm đối tượng")}
                      </button>
                    </div>
                  </form>
                );
              })()}
              {dialog.type === "contact-detail" && (() => {
                const contact = dialog.data || {};
                const isSupplier = contact.type === "Nhà cung cấp";
                const relTransactions = allTransactions.filter((item) => {
                  const cname = (contact.name || "").toLowerCase();
                  if (!cname) return false;
                  const pName = (item.partnerName || "").toLowerCase();
                  const iName = (item.name || "").replace(/^Kjøp fra\s+/i, "").toLowerCase();
                  return pName === cname || iName === cname || (item.name || "").toLowerCase() === cname;
                });

                const balance = relTransactions.reduce((acc, tx) => {
                  if (tx.status === "pending" && tx.status !== "reversed" && tx.status !== "credited") {
                    const rem = tx.remainingAmount != null ? Number(tx.remainingAmount) : Number(tx.amount || 0);
                    return acc + rem;
                  }
                  return acc;
                }, 0);

                return (
                  <div className="flex h-full min-h-0 flex-col gap-5">
                    {/* Header with Title and Actions */}
                    <div className="flex flex-wrap items-start justify-between gap-4 border-b border-slate-100 pb-5">
                      <div className="flex items-center gap-3 min-w-0">
                        <span className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-blue-50 text-blue-600">
                          <Building2 size={24} />
                        </span>
                        <div className="min-w-0">
                          <h3 className="truncate text-lg font-bold text-slate-900">
                            {contact.name}
                          </h3>
                          <div className="mt-1 flex flex-wrap items-center gap-2">
                            <span
                              className={`rounded-md px-2 py-0.5 text-[12px] font-medium ${
                                isSupplier
                                  ? "bg-slate-100 text-slate-600"
                                  : "bg-emerald-50 text-emerald-700"
                              }`}
                            >
                              {t(contact.type)}
                            </span>
                            {contact.orgNumber && (
                              <span className="text-[13px] font-mono text-slate-500">
                                Org.nr. {contact.orgNumber}
                              </span>
                            )}
                          </div>
                        </div>
                      </div>

                      {/* Header Actions: Edit & Link to Kjøp/Salg */}
                      <div className="flex flex-wrap items-center gap-2">
                        <button
                          type="button"
                          onClick={() =>
                            setDialog({
                              type: "contact",
                              title: isSupplier ? t("Chỉnh sửa nhà cung cấp") : t("Chỉnh sửa khách hàng"),
                              contact,
                              isEdit: true,
                            })
                          }
                          className={`${secondaryButtonClass} ${focusClass}`}
                        >
                          <Pencil size={14} />
                          <span>{t("Chỉnh sửa")}</span>
                        </button>

                        {isSupplier ? (
                          <button
                            type="button"
                            onClick={() => {
                              setEditor((prev) => ({
                                ...prev,
                                name: contact.name,
                              }));
                              setDialog(null);
                              navigate("purchase-new");
                            }}
                            className={`${primaryButtonClass} ${focusClass}`}
                          >
                            <Plus size={14} />
                            <span>{t("Mua hàng mới")}</span>
                          </button>
                        ) : (
                          <button
                            type="button"
                            onClick={() => {
                              setDialog(null);
                              createDocument("invoice", { name: contact.name });
                            }}
                            className={`${primaryButtonClass} ${focusClass}`}
                          >
                            <Plus size={14} />
                            <span>{t("Tạo hóa đơn")}</span>
                          </button>
                        )}
                      </div>
                    </div>

                    {/* Contact Information Summary */}
                    <div className="grid gap-3 sm:grid-cols-2 rounded-xl border border-slate-200 bg-slate-50/70 p-4 text-[13px]">
                      <div className="space-y-1">
                        <span className="text-slate-500">{t("Email")}</span>
                        {contact.email ? (
                          <p className="font-medium text-slate-900 truncate">
                            <a href={`mailto:${contact.email}`} className="text-blue-600 hover:underline">
                              {contact.email}
                            </a>
                          </p>
                        ) : (
                          <p className="text-slate-400">—</p>
                        )}
                      </div>

                      <div className="space-y-1">
                        <span className="text-slate-500">{t("Điện thoại")}</span>
                        <p className="font-medium text-slate-900">
                          {contact.phone || "—"}
                        </p>
                      </div>

                      <div className="sm:col-span-2 space-y-1">
                        <span className="text-slate-500">{t("Địa chỉ")}</span>
                        <p className="font-medium text-slate-900">
                          {[contact.address, contact.postalCode, contact.city].filter(Boolean).join(", ") || "—"}
                        </p>
                      </div>
                    </div>

                    {/* Balance Banner (Số dư nợ) */}
                    <div>
                      {isSupplier ? (
                        balance > 0 ? (
                          <div className="rounded-xl border border-amber-200 bg-amber-50/80 p-3.5 flex items-center justify-between gap-4">
                            <div>
                              <p className="text-[12px] font-semibold uppercase tracking-wider text-amber-800">
                                {t("Leverandør-saldo")}
                              </p>
                              <p className="mt-0.5 text-[13px] text-amber-700">
                                {t("Bạn đang còn nợ nhà cung cấp này.")}
                              </p>
                            </div>
                            <span className="text-lg font-bold text-amber-800 tabular-nums whitespace-nowrap">
                              {money(balance)}
                            </span>
                          </div>
                        ) : (
                          <div className="rounded-xl border border-emerald-200 bg-emerald-50/60 p-3 flex items-center gap-2 text-[13px] text-emerald-700">
                            <CheckCircle2 size={16} />
                            <span>{t("Không có số dư nợ đối với nhà cung cấp này.")}</span>
                          </div>
                        )
                      ) : (
                        balance > 0 ? (
                          <div className="rounded-xl border border-blue-200 bg-blue-50/80 p-3.5 flex items-center justify-between gap-4">
                            <div>
                              <p className="text-[12px] font-semibold uppercase tracking-wider text-blue-800">
                                {t("Kundesaldo")}
                              </p>
                              <p className="mt-0.5 text-[13px] text-blue-700">
                                {t("Khách hàng đang nợ chưa thanh toán.")}
                              </p>
                            </div>
                            <span className="text-lg font-bold text-blue-800 tabular-nums whitespace-nowrap">
                              {money(balance)}
                            </span>
                          </div>
                        ) : (
                          <div className="rounded-xl border border-emerald-200 bg-emerald-50/60 p-3 flex items-center gap-2 text-[13px] text-emerald-700">
                            <CheckCircle2 size={16} />
                            <span>{t("Khách hàng không có nợ tồn đọng.")}</span>
                          </div>
                        )
                      )}
                    </div>

                    {/* Tilknyttede bilag */}
                    <div className="flex min-h-0 flex-1 flex-col">
                      <h4 className="mb-3 shrink-0 text-[14px] font-semibold text-slate-900">
                        {t("Tilknyttede bilag")} ({relTransactions.length})
                      </h4>

                      <div className="-mx-6 max-h-[380px] flex-1 divide-y divide-slate-100 overflow-y-auto">
                        {relTransactions.map((tx) => (
                          <div key={tx.id || tx.journalID}>
                            {transactionRow(tx)}
                          </div>
                        ))}
                      </div>

                      {!relTransactions.length &&
                        emptyState(
                          t("Chưa có giao dịch"),
                          t("Các hóa đơn của đối tượng sẽ xuất hiện ở đây."),
                          FileText,
                        )}
                    </div>
                  </div>
                );
              })()}
              {dialog.type === "delete-draft" && (
                <div>
                  <p className="text-[16px] leading-7 text-slate-500">
                    {t("Xóa bản nháp")}{" "}
                    <span className="font-medium text-slate-800">
                      {dialog.data.name}
                    </span>{" "}
                    {t("khỏi phiên xem thử?")}
                  </p>
                  <div className="mt-6 flex justify-end gap-2">
                    <button
                      onClick={() =>
                        setDialog({
                          type: "transaction",
                          data: dialog.data,
                          title: "Chi tiết giao dịch",
                        })
                      }
                      className={`${secondaryButtonClass} ${focusClass}`}
                    >
                      {t("Hủy")}
                    </button>
                    <button
                      onClick={async () => {
                        if(onDeleteDraft){try{await onDeleteDraft(dialog.data);}catch(error){setToast(error.message, "error");return;}}
                        const deletedKey=String(dialog.data.id).toLowerCase();editorBuffers.current.delete(deletedKey);pausedEditors.current.add(deletedKey);for(const kind of ['sale','purchase'])if(activeEditors.current[kind]===deletedKey)delete activeEditors.current[kind];
                        setDrafts((items) =>
                          items.filter((item) => item.id !== dialog.data.id),
                        );
                        setDialog(null);
                        setToast("Đã xóa bản nháp khỏi phiên xem thử.");
                      }}
                      className={`inline-flex items-center gap-2 rounded-lg bg-rose-600 px-4 py-2.5 text-[14px] font-medium text-white hover:bg-rose-700 ${focusClass}`}
                    >
                      <Trash2 size={14} />
                      {t("Xóa bản nháp")}
                    </button>
                  </div>
                </div>
              )}
              {dialog.type === "inbox-bulk-delete" && (
                <div>
                  <p className="text-[16px] leading-7 text-slate-500">
                    {L("Er du sikker på at du vil slette", "Are you sure you want to delete", "Bạn có chắc muốn xóa")}{" "}
                    <span className="font-medium text-slate-800">
                      {dialog.data.files.length}{" "}
                      {L("dokumenter", "documents", "chứng từ")}
                    </span>{" "}
                    {L(
                      "fra Dokumenter til behandling? Filene fjernes fra køen, og dette kan ikke angres.",
                      "from Documents to process? The files are removed from the queue, and this cannot be undone.",
                      "khỏi Chứng từ chờ xử lý? Tệp sẽ bị gỡ khỏi hàng chờ và không hoàn tác được.",
                    )}
                  </p>
                  <ul className="mt-3 max-h-40 space-y-1 overflow-y-auto rounded-xl bg-slate-50 px-3.5 py-2.5 text-[13px] text-slate-500">
                    {dialog.data.files.map((f) => (
                      <li key={f.id} className="truncate" title={f.name}>
                        {f.name}
                      </li>
                    ))}
                  </ul>
                  <div className="mt-6 flex justify-end gap-2">
                    <button
                      onClick={() => setDialog(null)}
                      disabled={inboxBulkBusy}
                      className={`${secondaryButtonClass} ${focusClass}`}
                    >
                      {t("Hủy")}
                    </button>
                    <button
                      onClick={() => deleteSelectedInboxFiles(dialog.data.files)}
                      disabled={inboxBulkBusy}
                      className={`inline-flex items-center gap-2 rounded-lg bg-rose-600 px-4 py-2.5 text-[14px] font-medium text-white hover:bg-rose-700 disabled:opacity-50 ${focusClass}`}
                    >
                      <Trash2 size={14} />
                      {L("Slett", "Delete", "Xóa")} ({dialog.data.files.length})
                    </button>
                  </div>
                </div>
              )}
              {dialog.type === "record-payment" && (
                <form
                  className="space-y-3.5"
                  onSubmit={async (event) => {
                    event.preventDefault();
                    const amountVal = Number(paymentAmount);
                    if (!amountVal || amountVal <= 0) return;
                    const allocation = resolvedPaymentAllocation(dialog.data, paymentAmount);
                    if (allocation.unallocatedOre !== 0) {
                      setToast(selectedLanguage === "vi" ? "Số tiền vượt quá công nợ còn lại." : selectedLanguage === "en" ? "Amount exceeds the open balance." : "Beløpet overstiger utestående saldo.");
                      return;
                    }
                    setPaymentBusy(true);
                    try {
                      if (onRecordPayment) {
                        await onRecordPayment({
                          id: dialog.data.id || dialog.data.journalID || dialog.data.purchaseID,
                          date: paymentDate,
                          amount: amountVal.toFixed(2),
                          principalAmount: allocation.principalAmount,
                          claimAllocations: allocation.claimAllocations,
                          account: paymentAccount,
                          reference: paymentReference,
                        });
                      }
                      closeTopDialog(true);
                      setToast(t("Đã ghi nhận thanh toán thành công."));
                    } catch (err) {
                      setToast(err.message || t("Không thể ghi nhận thanh toán"));
                    } finally {
                      setPaymentBusy(false);
                    }
                  }}
                >
                  <div className="flex items-center justify-between gap-3 rounded-xl border border-slate-100 bg-slate-50/80 px-3.5 py-2.5">
                    <div className="min-w-0">
                      <p className="text-[12px] font-medium text-slate-400">
                        {["invoice", "creditNote", "externalSale", "migratedCustomerOpenItem"].includes(dialog.data?.source) || dialog.data?.type === "income"
                          ? selectedLanguage === "vi" ? "Khách hàng" : selectedLanguage === "en" ? "Customer" : "Kunde"
                          : t("Nhà cung cấp")}
                      </p>
                      <p className="truncate text-[14px] font-semibold text-slate-800">
                        {dialog.data.name || dialog.data.partnerName || "–"}
                      </p>
                    </div>
                    {(dialog.data.reference || dialog.data.invoiceNumber) && (
                      <div className="shrink-0 text-right">
                        <p className="text-[12px] font-medium text-slate-400">
                          {selectedLanguage === "vi" ? "Số HĐ / Tham chiếu" : selectedLanguage === "en" ? "Invoice / Ref." : "Faktura / Ref."}
                        </p>
                        <p className="font-mono text-[13px] font-semibold text-slate-700">
                          {dialog.data.reference || dialog.data.invoiceNumber}
                        </p>
                      </div>
                    )}
                  </div>
                  <ClaimPaymentAllocation transaction={dialog.data} amount={paymentAmount} account={paymentAccount}
                    language={selectedLanguage} money={money} claimKindLabel={claimKindLabel}
                    automatic={paymentAllocation(dialog.data, paymentAmount)} manual={manualPaymentAllocation}
                    setManual={setManualPaymentAllocation} inputClass={inputClass} />
                  <div className="grid grid-cols-2 gap-3">
                    <label className="block text-[13px] font-medium text-slate-600">
                      {t("Số tiền thanh toán ({0})", { 0: currency })}
                      <input
                        type="number"
                        step="0.01"
                        required
                        min="0.01"
                        value={paymentAmount}
                        onChange={(e) => setPaymentAmount(e.target.value)}
                        className={`${inputClass} mt-1 font-mono`}
                      />
                    </label>
                    <label className="block text-[13px] font-medium text-slate-600">
                      {t("Ngày thanh toán")}
                      <WorkspaceInput
                        type="date"
                        required
                        language={selectedLanguage}
                        value={paymentDate}
                        onChange={(e) => setPaymentDate(e.target.value)}
                        className={`${inputClass} mt-1`}
                      />
                    </label>
                  </div>
                  <label className="block text-[13px] font-medium text-slate-600">
                    {t("Tài khoản thanh toán")}
                    <select
                      value={paymentAccount}
                      onChange={(e) => setPaymentAccount(e.target.value)}
                      className={`${inputClass} mt-1`}
                    >
                      {paymentAccounts.map((acc) => (
                        <option key={acc.code} value={acc.code}>
                          {formatPaymentAccountOption(acc, true)}
                        </option>
                      ))}
                    </select>
                  </label>
                  <label className="block text-[13px] font-medium text-slate-600">
                    {t("Tham chiếu / Ghi chú")}
                    <input
                      type="text"
                      value={paymentReference}
                      onChange={(e) => setPaymentReference(e.target.value)}
                      placeholder={t("Ví dụ: Nettbank / Betalt")}
                      className={`${inputClass} mt-1`}
                    />
                  </label>
                  <div className="mt-4 flex justify-end gap-2 border-t border-slate-100 pt-3.5">
                    <button
                      type="button"
                      onClick={() => closeTopDialog()}
                      className={`${secondaryButtonClass} ${focusClass}`}
                    >
                      {t("Hủy")}
                    </button>
                    <button
                      type="submit"
                      disabled={paymentBusy}
                      className={`${primaryButtonClass} ${focusClass}`}
                    >
                      <Check size={14} />
                      {paymentBusy ? t("Đang lưu…") : t("Ghi nhận thanh toán")}
                    </button>
                  </div>
                </form>
              )}
              {dialog.type === "supplementary-claim" && (
                <SupplementaryClaimForm transaction={dialog.data} side={dialog.side} language={selectedLanguage}
                  defaultInterestMethod={interestSettings.method || "automatic"} officialRates={interestSettings.rates || []}
                  today={dateAfter(0)} defaultDue={dateAfter(14)} inputClass={inputClass}
                  secondaryButtonClass={secondaryButtonClass} primaryButtonClass={primaryButtonClass}
                  focusClass={focusClass} money={money} onPreview={onPreviewSupplementaryClaim} onCalculate={onCalculateLateInterest}
                  onIssue={onIssueSupplementaryClaim} onClose={() => closeTopDialog()} onComplete={() => closeTopDialog(true)}
                  onError={setToast} onSuccess={setToast} />
              )}
              {dialog.type === "noncash-settlement" && <NonCashSettlementForm transaction={dialog.data} side={dialog.side} language={selectedLanguage}
                today={dateAfter(0)} inputClass={inputClass} secondaryButtonClass={secondaryButtonClass} primaryButtonClass={primaryButtonClass}
                focusClass={focusClass} money={money} onCandidates={onNonCashCandidates} onPreview={onPreviewNonCashSettlement}
                onCreate={onCreateNonCashSettlement} onPreviewForgiveness={onPreviewDebtForgiveness} onCreateForgiveness={onCreateDebtForgiveness} onClose={() => closeTopDialog()} onComplete={() => closeTopDialog(true)} onError={setToast} onSuccess={setToast}/>}
              {dialog.type === "link-existing-posting" && (
                <LinkExistingPostingForm
                  transaction={dialog.data}
                  side={dialog.side}
                  language={selectedLanguage}
                  today={dateAfter(0)}
                  inputClass={inputClass}
                  secondaryButtonClass={secondaryButtonClass}
                  primaryButtonClass={primaryButtonClass}
                  focusClass={focusClass}
                  money={money}
                  onCandidates={onGetAllocationCandidates}
                  onAllocate={onAllocateExistingPosting}
                  onEvaluateCapacity={onEvaluateAllocationCapacity}
                  onClose={() => closeTopDialog()}
                  onComplete={() => closeTopDialog(true)}
                  onError={setToast}
                  onSuccess={setToast}
                />
              )}
              {dialog.type === "unlink-allocation" && (
                <form
                  className="space-y-3.5"
                  onSubmit={async event => {
                    event.preventDefault();
                    const data = new FormData(event.currentTarget);
                    try {
                      await onUnlinkAllocation({
                        allocationID: dialog.data.id,
                        date: claimReverseDate,
                        reason: String(data.get("reason")).trim()
                      });
                      setDialog(null);
                      setToast(
                        L(
                          "Koblingen er opphevet og saldo er gjenopprettet.",
                          "Allocation unlinked and balance restored.",
                          "Đã hủy liên kết và khôi phục số dư."
                        )
                      );
                    } catch (error) {
                      setToast(error.message, "error");
                    }
                  }}
                >
                  <p className="text-sm text-slate-600">
                    {L(
                      "Dette fjerner allokeringen mot bilaget og gjenoppretter gjenstående beløp. Ingen nye bilag opprettes.",
                      "This removes the allocation against the open item and restores the outstanding balance. No new journal entries are created.",
                      "Thao tác này hủy liên kết và khôi phục số dư còn lại của chứng từ. Không tạo thêm bút toán mới."
                    )}
                  </p>
                  <label className="block text-[13px] font-medium text-slate-600">
                    {L("Dato", "Date", "Ngày")}
                    <WorkspaceInput
                      type="date"
                      required
                      language={selectedLanguage}
                      value={claimReverseDate}
                      onChange={e => setClaimReverseDate(e.target.value)}
                      className={inputClass + " mt-1"}
                    />
                  </label>
                  <label className="block text-[13px] font-medium text-slate-600">
                    {L("Begrunnelse", "Reason", "Lý do")}
                    <input
                      name="reason"
                      required
                      placeholder={L(
                        "f.eks. Betaling gjaldt annen faktura",
                        "e.g. Payment belonged to another invoice",
                        "ví dụ: Thanh toán cho hóa đơn khác"
                      )}
                      className={inputClass + " mt-1"}
                    />
                  </label>
                  <div className="flex justify-end gap-2 border-t border-slate-100 pt-3.5">
                    <button
                      type="button"
                      onClick={() => setDialog(null)}
                      className={secondaryButtonClass + " " + focusClass}
                    >
                      {L("Avbryt", "Cancel", "Hủy")}
                    </button>
                    <button type="submit" className={primaryButtonClass + " " + focusClass}>
                      {L("Bekreft oppheving", "Confirm unlinking", "Xác nhận hủy")}
                    </button>
                  </div>
                </form>
              )}
              {(dialog.type === "reverse-noncash-settlement" || dialog.type === "reverse-debt-forgiveness") && <form className="space-y-3.5" onSubmit={async event => {
                event.preventDefault(); const data = new FormData(event.currentTarget);
                try { await (dialog.type === "reverse-debt-forgiveness" ? onReverseDebtForgiveness : onReverseNonCashSettlement)({ id: dialog.data.id, date: claimReverseDate, reason: data.get('reason') }); setDialog(null); setToast(L('Oppgjøret er tilbakeført.', 'Settlement reversed.', 'Đã đảo đối ứng.')); }
                catch (error) { setToast(error.message, "error"); }
              }}>
                <p className="text-sm text-slate-600">{L('En tilbakeføring med begrunnelse lagres.', 'A reversing entry and reason will be saved.', 'Bút toán đảo và lý do sẽ được lưu.')}</p>
                <label className="block text-[13px] font-medium text-slate-600">{L('Dato','Date','Ngày')}<WorkspaceInput type="date" required language={selectedLanguage} value={claimReverseDate} onChange={e => setClaimReverseDate(e.target.value)} className={inputClass + ' mt-1'}/></label>
                <label className="block text-[13px] font-medium text-slate-600">{L('Begrunnelse','Reason','Lý do')}<input name="reason" required className={inputClass + ' mt-1'}/></label>
                <div className="flex justify-end gap-2"><button type="button" onClick={() => setDialog(null)} className={secondaryButtonClass}>{L('Avbryt','Cancel','Hủy')}</button><button type="submit" className={primaryButtonClass}>{L('Tilbakefør','Reverse','Đảo')}</button></div>
              </form>}
              {dialog.type === "reverse-supplementary-claim" && (
                <form className="space-y-3.5" onSubmit={async event => {
                  event.preventDefault();
                  const data = new FormData(event.currentTarget);
                  try {
                    await onReverseSupplementaryClaim({ id: dialog.data.id, date: claimReverseDate, reason: data.get("reason") });
                    setDialog(null);
                    setToast(selectedLanguage === "vi" ? "Đã đảo khoản yêu cầu." : selectedLanguage === "en" ? "Claim reversed." : "Tilleggskravet er tilbakeført.");
                  } catch (error) { setToast(error.message, "error"); }
                }}>
                  <p className="text-sm text-slate-600">{selectedLanguage === "vi" ? "Bút toán đảo sẽ được lưu cùng lý do. Đảo thanh toán liên quan trước nếu có." : selectedLanguage === "en" ? "A reversing entry and reason will be saved. Reverse any related payments first." : "En tilbakeføring med begrunnelse lagres. Angre eventuelle tilhørende betalinger først."}</p>
                  <label className="block text-[13px] font-medium text-slate-600">
                    {selectedLanguage === "vi" ? "Ngày" : selectedLanguage === "en" ? "Date" : "Dato"}
                    <WorkspaceInput type="date" required language={selectedLanguage} value={claimReverseDate} onChange={e => setClaimReverseDate(e.target.value)} className={inputClass + " mt-1"} />
                  </label>
                  <label className="block text-[13px] font-medium text-slate-600">
                    {selectedLanguage === "vi" ? "Lý do" : selectedLanguage === "en" ? "Reason" : "Begrunnelse"}
                    <input name="reason" required className={inputClass + " mt-1"} />
                  </label>
                  <div className="flex justify-end gap-2 border-t border-slate-100 pt-3.5">
                    <button type="button" className={secondaryButtonClass + " " + focusClass} onClick={() => setDialog(null)}>{selectedLanguage === "vi" ? "Hủy" : selectedLanguage === "en" ? "Cancel" : "Avbryt"}</button>
                    <button type="submit" className={primaryButtonClass + " " + focusClass}>{selectedLanguage === "vi" ? "Xác nhận đảo" : selectedLanguage === "en" ? "Confirm reversal" : "Bekreft tilbakeføring"}</button>
                  </div>
                </form>
              )}
              {dialog.type === "company" && (
                <form
                  className="space-y-5"
                  onSubmit={async (event) => {
                    event.preventDefault();
                    const data = new FormData(event.currentTarget);
                    const name = String(data.get("name")).trim();
                    if (!name) return;
                    const industry = String(data.get("industry") ?? currentIndustry).trim();
                    const savedCompany = {
                      ...companyDetails,
                      ...companyOverride,
                      name,
                      orgNumber: String(data.get("orgNumber")).trim(),
                      industry,
                    };
                    if (onSaveCompany) {
                      try {
                        await onSaveCompany(savedCompany);
                      } catch (error) {
                        setToast(error.message, "error");
                        return;
                      }
                    }
                    setCompanyOverride(savedCompany);
                    setLocalIndustry(industry);
                    setDialog(null);
                    setToast(demo ? "Đã cập nhật hồ sơ trong phiên xem thử." : "Đã lưu hồ sơ công ty.");
                  }}
                >
                  {companyProfile(true)}
                  <label className="block text-[14px] font-medium text-slate-600">
                    {t("Tên công ty")}
                    <input
                      name="name"
                      required
                      maxLength={160}
                      defaultValue={displayCompany}
                      className={`${inputClass} mt-2`}
                    />
                  </label>
                  <label className="block text-[14px] font-medium text-slate-600">
                    {t("Số tổ chức")}
                    <input
                      name="orgNumber"
                      maxLength={40}
                      defaultValue={displayOrgNumber}
                      className={`${inputClass} mt-2`}
                    />
                  </label>
                  <label className="block text-[14px] font-medium text-slate-600">
                    {t("Bransje")}
                    <select
                      name="industry"
                      value={currentIndustry}
                      onChange={(e) => {
                        const val = e.target.value;
                        setLocalIndustry(val);
                        setCompanyOverride((prev) => ({ ...(prev || companyDetails), industry: val }));
                      }}
                      className={`${inputClass} mt-2`}
                    >
                      {industryOptions.map((opt) => (
                        <option key={opt.id} value={opt.id}>
                          {t(opt.labelKey)}
                        </option>
                      ))}
                    </select>
                  </label>
                  <button
                    type="submit"
                    className={`w-full rounded-lg bg-blue-600 px-4 py-2.5 text-[14px] font-medium text-white hover:bg-blue-700 ${focusClass}`}
                  >
                    {t("Lưu thay đổi")}
                  </button>
                </form>
              )}
              {(dialog.type === "transaction" || dialog.type === "action" || dialog.type === "invoice-detail") && (() => {
                const rawData = dialog.data || {};
                const fullTx =
                  allTransactions.find(
                    (item) =>
                      (rawData.journalID && item.journalID === rawData.journalID) ||
                      item.id === rawData.id
                  ) ||
                  allTransactions.find(
                    (item) =>
                      ((rawData.purchaseID && item.purchaseID === rawData.purchaseID) ||
                        (rawData.id && item.purchaseID === rawData.id)) &&
                      item.source === "purchase"
                  ) ||
                  allTransactions.find(
                    (item) =>
                      ((rawData.documentID && item.documentID === rawData.documentID) ||
                        (rawData.id && item.documentID === rawData.id)) &&
                      item.source === "invoice"
                  ) ||
                  allTransactions.find(
                    (item) =>
                      (rawData.purchaseID && item.purchaseID === rawData.purchaseID) ||
                      (rawData.documentID && item.documentID === rawData.documentID)
                  ) ||
                  rawData;
                const d = { ...rawData, ...fullTx };
                if (rawData.lines?.length && !d.lines?.length) d.lines = rawData.lines;
                if (rawData.postings?.length && !d.postings?.length) d.postings = rawData.postings;
                if (rawData.files?.length && !d.files?.length) d.files = rawData.files;
                if (fullTx && Array.isArray(fullTx.payments)) {
                  d.payments = fullTx.payments;
                }

                const L = (noStr, enStr, viStr) =>
                  selectedLanguage === "vi" ? viStr : selectedLanguage === "en" ? enStr : noStr;

                const isPayable =
                  d.type === "payable" ||
                  d.type === "expense" ||
                  ["purchase", "purchasePayment", "purchaseReversal", "migratedSupplierOpenItem"].includes(d.source);

                const rawPartner =
                  d.partnerName ||
                  (d.name?.startsWith("Kjøp fra ") ? d.name.replace(/^Kjøp fra\s+/i, "") : d.name) ||
                  (d.status === "draft" ? L("Utkast uten navn", "Unnamed draft", "Bản nháp chưa đặt tên") : L("Uten navn", "Unnamed", "Không có tên"));
                const partner = rawPartner;

                const rawInvoiceNum = d.invoiceNumber || d.reference || (d.number ? `#${d.number}` : "—");
                const invoiceNum = String(rawInvoiceNum);
                const bilagNr = d.number ? `#${d.number}` : invoiceNum;

                const openMatch =
                  payables.find((p) => p.id === d.id || p.id === d.journalID || p.id === d.purchaseID) ||
                  receivables.find((r) => r.id === d.id || r.id === d.journalID || r.id === d.documentID);

                const totalAmount = Math.abs(
                  Number(d.totalAmount !== undefined ? d.totalAmount : fullTx.totalAmount !== undefined ? fullTx.totalAmount : d.amount) || 0
                );

                const isReversed =
                  d.status === "reversed" ||
                  d.status === "credited" ||
                  ["purchaseReversal", "creditNote", "reversal", "paymentReversal", "purchasePaymentReversal"].includes(d.source);

                const remaining = isReversed
                  ? 0
                  : Number(
                      fullTx?.remainingAmount !== undefined
                        ? fullTx.remainingAmount
                        : openMatch?.amount !== undefined
                        ? openMatch.amount
                        : d.remainingAmount !== undefined
                        ? d.remainingAmount
                        : d.status === "pending" || d.type === "payable" || d.type === "receivable"
                        ? totalAmount
                        : 0
                    ) || 0;

                const isSettled = !isReversed && d.status !== "draft" && (d.isSettled !== undefined ? d.isSettled && remaining <= 0.001 : remaining <= 0.001);
                const todayIso = new Date().toISOString().slice(0, 10);
                const dueDateVal = d.dueDate || d.dueOn || fullTx.dueDate;
                const isOverdue = !isReversed && !isSettled && dueDateVal && dueDateVal <= todayIso;

                const rawFiles = Array.isArray(d.files) && d.files.length > 0
                  ? d.files
                  : (d.attachmentURL || d.fileURL || d.pdfURL || d.documentURL)
                  ? [{ id: "att-1", name: d.reference || "Bilag.pdf", url: d.attachmentURL || d.fileURL || d.pdfURL || d.documentURL, type: "application/pdf" }]
                  : [];
                const files = rawFiles;
                const hasFiles = files.length > 0;
                const activeFile = files[selectedDocFileIndex] || files[0];

                const formatBankAccountNumber = (raw) => {
                  const digits = String(raw || "").replace(/\D+/g, "");
                  if (digits.length === 11) {
                    return `${digits.slice(0, 4)}.${digits.slice(4, 6)}.${digits.slice(6)}`;
                  }
                  return String(raw || "").trim();
                };

                const resolvePaymentBankSubtitle = (code) => {
                  const strCode = String(code || "1920");
                  const matchedBank =
                    configuredBankAccounts.find((b) => String(b.accountCode) === strCode) ||
                    (strCode.startsWith("1920")
                      ? configuredBankAccounts.find((b) => b.isDefault) || configuredBankAccounts[0]
                      : null);
                  if (matchedBank?.accountNumber) {
                    const formattedNum = formatBankAccountNumber(matchedBank.accountNumber);
                    return matchedBank.name ? `${matchedBank.name} · ${formattedNum}` : formattedNum;
                  }
                  if (strCode.startsWith("1920") && companyDetails?.bankAccount) {
                    return formatBankAccountNumber(companyDetails.bankAccount);
                  }
                  const payAcc = paymentAccounts.find((a) => String(a.code) === strCode);
                  if (payAcc?.name) {
                    const digitMatch = payAcc.name.match(/\b(\d[\d.\s]{9,13}\d)\b/);
                    if (digitMatch) return formatBankAccountNumber(digitMatch[1]);
                    return payAcc.name.replace(/^\d{4}\s*[-·:]\s*/, "");
                  }
                  const acc = allAvailableAccounts.find((a) => String(a.code) === strCode);
                  return (acc?.name_no || acc?.name || strCode).replace(/^\d{4}\s*[-·:]\s*/, "");
                };

                const resolveAccLabel = (code) => {
                  if (!code) return "—";
                  const acc = allAvailableAccounts.find((a) => String(a.code) === String(code));
                  const name =
                    selectedLanguage === "vi"
                      ? acc?.name_vi || acc?.name_no || acc?.name
                      : selectedLanguage === "en"
                      ? acc?.name_en || acc?.name_no || acc?.name
                      : acc?.name_no || acc?.name;
                  return name ? `${code} · ${name}` : String(code);
                };

                const primaryAccountCode =
                  d.account ||
                  d.lines?.[0]?.account ||
                  d.postings?.find((p) => !["1500", "2400", "2700", "2710", "2711", "2714", "2740"].includes(String(p.account || p.accountCode)))?.account ||
                  d.postings?.[0]?.account ||
                  (isPayable ? "4000" : "3000");

                const rawLines =
                  Array.isArray(d.lines) && d.lines.length > 0
                    ? d.lines.map((l) => {
                        const gross = Number(l.amount ?? (Number(l.quantity || 1) * Number(l.unitPrice || 0))) || 0;
                        const vatRate = Number(l.vatRate ?? l.vat ?? 0);
                        const net = l.net !== undefined ? Number(l.net) : vatRate > 0 ? gross / (1 + vatRate / 100) : gross;
                        const vat = l.vat !== undefined && l.net !== undefined ? Number(l.vat) : gross - net;
                        return {
                          ...l,
                          description: l.description || d.description || d.name || (isPayable ? L("Varekjøp", "Purchase", "Khoản mua") : L("Salg", "Sale", "Khoản bán")),
                          account: l.account || primaryAccountCode,
                          net,
                          vat,
                          vatRate,
                          amount: gross,
                        };
                      })
                    : [
                        {
                          description: d.description || d.name || (isPayable ? L("Varekjøp", "Purchase", "Khoản mua") : L("Salg", "Sale", "Khoản bán")),
                          account: primaryAccountCode,
                          net: totalAmount,
                          vat: 0,
                          vatRate: 0,
                          amount: totalAmount,
                        },
                      ];

                const totalNet = rawLines.reduce((sum, l) => sum + (Number(l.net) || 0), 0);
                const totalVat = rawLines.reduce((sum, l) => sum + (Number(l.vat) || 0), 0);
                const paymentsList = Array.isArray(d.payments) ? d.payments : [];
                const totalPaid = isReversed ? 0 : paymentsList.reduce((sum, payment) => sum + Number(payment.principalAmount ?? payment.amount ?? 0), 0);

                const postingsList = (() => {
                  const withBankNumIfNeeded = (code, baseName) => {
                    const clean = String(baseName || "").replace(/^\d{4}\s*[-·:]\s*/, "");
                    const bankNum = resolveBankNumberForCode(code);
                    if (bankNum && !clean.includes(bankNum)) {
                      return `${clean} (${bankNum})`;
                    }
                    return clean;
                  };
                  const baseRows = Array.isArray(d.postings)
                    ? d.postings.map((p) => {
                        const code = String(p.account || p.accountCode || "");
                        const accObj = allAvailableAccounts.find((a) => String(a.code) === code);
                        const rawAccName =
                          (selectedLanguage === "vi"
                            ? accObj?.name_vi || accObj?.name_no || accObj?.name
                            : selectedLanguage === "en"
                            ? accObj?.name_en || accObj?.name_no || accObj?.name
                            : accObj?.name_no || accObj?.name) ||
                          p.accountName ||
                          p.name ||
                          p.description ||
                          "";
                        const accName = withBankNumIfNeeded(code, rawAccName);
                        const rawAmt = Number(p.amount ?? 0);
                        const debit = Number(p.debit) > 0 ? Number(p.debit) : rawAmt > 0 ? rawAmt : 0;
                        const credit = Number(p.credit) > 0 ? Number(p.credit) : rawAmt < 0 ? Math.abs(rawAmt) : 0;
                        return {
                          code,
                          accName,
                          debit,
                          credit,
                          voucherLabel: bilagNr,
                          isPaymentRow: false,
                        };
                      })
                    : [];
                  const paymentRows = [];
                  for (const pay of paymentsList) {
                    const pBilag = pay.number ? `#${pay.number}` : L("Betaling", "Payment", "Thanh toán");
                    if (Array.isArray(pay.postings) && pay.postings.length > 0) {
                      for (const pp of pay.postings) {
                        const code = String(pp.account || "");
                        const accObj = allAvailableAccounts.find((a) => String(a.code) === code);
                        const rawAccName =
                          (selectedLanguage === "vi"
                            ? accObj?.name_vi || accObj?.name_no || accObj?.name
                            : selectedLanguage === "en"
                            ? accObj?.name_en || accObj?.name_no || accObj?.name
                            : accObj?.name_no || accObj?.name) ||
                          pp.name ||
                          "";
                        const accName = withBankNumIfNeeded(code, rawAccName);
                        const rawAmt = Number(pp.amount ?? 0);
                        const debit = rawAmt > 0 ? rawAmt : 0;
                        const credit = rawAmt < 0 ? Math.abs(rawAmt) : 0;
                        paymentRows.push({
                          code,
                          accName: `${accName} (${L("Betaling", "Payment", "Thanh toán")} ${dateLabel(pay.date)})`,
                          debit,
                          credit,
                          voucherLabel: pBilag,
                          isPaymentRow: true,
                        });
                      }
                    } else if (Number(pay.amount) > 0) {
                      const amt = Number(pay.amount);
                      const counterCode = isPayable ? "2400" : "1500";
                      const bankCode = String(pay.account || "1920");
                      paymentRows.push(
                        {
                          code: isPayable ? counterCode : bankCode,
                          accName: `${withBankNumIfNeeded(isPayable ? counterCode : bankCode, resolveAccLabel(isPayable ? counterCode : bankCode).split(" · ")[1] || "")} (${L("Betaling", "Payment", "Thanh toán")})`,
                          debit: amt,
                          credit: 0,
                          voucherLabel: pBilag,
                          isPaymentRow: true,
                        },
                        {
                          code: isPayable ? bankCode : counterCode,
                          accName: `${withBankNumIfNeeded(isPayable ? bankCode : counterCode, resolveAccLabel(isPayable ? bankCode : counterCode).split(" · ")[1] || "")} (${L("Betaling", "Payment", "Thanh toán")})`,
                          debit: 0,
                          credit: amt,
                          voucherLabel: pBilag,
                          isPaymentRow: true,
                        }
                      );
                    }
                  }
                  return [...baseRows, ...paymentRows];
                })();

                const totalPostingDebit = postingsList.reduce((s, p) => s + p.debit, 0);
                const totalPostingCredit = postingsList.reduce((s, p) => s + p.credit, 0);

                const sidebarContent = (
                  <div className="flex flex-col gap-4 rounded-xl border border-slate-200 bg-slate-50/70 p-4">
                    {d.source === "invoice" && d.documentID && (onRecordCollectionEvent || onVerifyLegacyVATOrigin) && (
                      <CollectionEvidencePanel key={d.documentID} transaction={d} language={selectedLanguage} bankAccounts={bankAccounts}
                        cardClass={cardClass} secondaryButtonClass={secondaryButtonClass} primaryButtonClass={primaryButtonClass}
                        focusClass={focusClass} onRecordEvent={onRecordCollectionEvent} onRecordSecurity={onRecordSecurityEvent} onVerifyOrigin={onVerifyLegacyVATOrigin} />
                    )}
                    <div>
                      <span className="text-xs font-bold uppercase tracking-wider text-slate-500">
                        {L("Betalingsoversikt", "Payment summary", "Tổng quan thanh toán")}
                      </span>
                      <div className="mt-2.5 space-y-1.5 text-xs text-slate-600">
                        <div className="flex justify-between gap-2">
                          <span>{L("Netto (ekskl. mva)", "Net (excl. VAT)", "Chưa thuế (Netto)")}:</span>
                          <span className="font-mono font-medium text-slate-800 tabular-nums whitespace-nowrap">{money(totalNet, 2)}</span>
                        </div>
                        <div className="flex justify-between gap-2">
                          <span>{L("Mva", "VAT", "Thuế MVA")}:</span>
                          <span className="font-mono font-medium text-slate-800 tabular-nums whitespace-nowrap">{money(totalVat, 2)}</span>
                        </div>
                        <div className="flex justify-between gap-2 border-t border-slate-200/80 pt-1.5">
                          <span className="font-semibold text-slate-800">{L("Totalbeløp", "Total amount", "Tổng cộng")}:</span>
                          <span className="font-mono font-bold text-slate-900 tabular-nums whitespace-nowrap">{money(totalAmount, 2)}</span>
                        </div>
                        <div className="flex justify-between gap-2">
                          <span>{isPayable ? L("Utbetalt", "Paid out", "Đã chi trả") : L("Innbetalt", "Received", "Đã thu")}:</span>
                          <span className="font-mono font-medium text-emerald-700 tabular-nums whitespace-nowrap">{money(totalPaid, 2)}</span>
                        </div>
                      </div>
                    </div>

                    <div className="rounded-xl border border-slate-200 bg-surface p-3.5 shadow-sm">
                      <span className="text-xs font-semibold text-slate-500">
                        {isReversed
                          ? L("Status", "Status", "Trạng thái")
                          : L("Gjenstår å betale", "Remaining to pay", "Còn phải thanh toán")}
                      </span>
                      <p
                        className={`mt-1 font-mono text-2xl font-bold tabular-nums whitespace-nowrap ${
                          isReversed
                            ? "text-slate-500"
                            : isSettled
                            ? "text-emerald-600"
                            : "text-rose-600"
                        }`}
                      >
                        {money(remaining, 2)}
                      </p>
                      {isReversed && (
                        <p className="mt-1 text-[12px] text-slate-500">
                          {L("Bilaget er tilbakeført / kreditert", "Voucher is reversed / credited", "Chứng từ đã được đảo / hủy")}
                        </p>
                      )}
                    </div>

                    {Array.isArray(d.claims) && d.claims.length > 0 && (
                      <div className="space-y-1.5 text-xs text-slate-600">
                        <span className="font-semibold text-slate-800">{L("Renter og gebyrer", "Interest and fees", "Lãi và phí")}</span>
                        {d.claims.map(claim => <div key={claim.id} className="flex justify-between gap-2">
                          <span>{claimKindLabel(claim.kind)}{claim.reversed ? " · " + L("Tilbakeført", "Reversed", "Đã đảo") : ""}{claim.basis && <span className="mt-1 block text-slate-500">{claim.basis}</span>}</span>
                          <span className="flex items-center gap-2"><span className="font-mono tabular-nums">{money(claim.remainingAmount, 2)}</span>
                            {onReverseSupplementaryClaim && !claim.reversed && <button type="button" className="text-blue-600 hover:underline" onClick={() => { setClaimReverseDate(dateAfter(0)); setDialog({ type: "reverse-supplementary-claim", data: claim, title: L("Tilbakefør tilleggskrav", "Reverse claim", "Đảo khoản yêu cầu") }); }}>{L("Angre", "Reverse", "Đảo")}</button>}
                          </span>
                        </div>)}
                      </div>
                    )}
                    {Array.isArray(d.nonCashSettlements) && d.nonCashSettlements.length > 0 && <div className="space-y-1.5 text-xs text-slate-600">
                      <span className="font-semibold text-slate-800">{L('Andre oppgjør','Other settlements','Các khoản đối ứng')}</span>
                      {d.nonCashSettlements.map(item => <div key={item.id} className="flex justify-between gap-2"><span>{item.kind === 'offset' ? L('Motregning','Offset','Bù trừ') : L('Betalt av eier','Paid by owner','Chủ sở hữu trả')}{item.reversed ? ' · ' + L('Tilbakeført','Reversed','Đã đảo') : ''}</span><span className="flex items-center gap-2"><span className="font-mono tabular-nums">{money(item.amount,2)}</span>{onReverseNonCashSettlement && !item.reversed && <button type="button" className="text-blue-600 hover:underline" onClick={() => { setClaimReverseDate(dateAfter(0)); setDialog({type:'reverse-noncash-settlement',data:item,title:L('Tilbakefør oppgjør','Reverse settlement','Đảo đối ứng')}); }}>{L('Angre','Reverse','Đảo')}</button>}</span></div>)}
                    </div>}
                    {Array.isArray(d.debtForgiveness) && d.debtForgiveness.length > 0 && <div className="space-y-1.5 text-xs text-slate-600">
                      <span className="font-semibold text-slate-800">{L('Kommersiell ettergivelse','Commercial waiver','Miễn nợ thương mại')}</span>
                      {d.debtForgiveness.map(item => <div key={item.id} className="flex justify-between gap-2"><span>{dateLabel(item.date)}{item.reversed ? ' · ' + L('Tilbakeført','Reversed','Đã đảo') : ''}</span><span className="flex items-center gap-2"><span className="font-mono tabular-nums">{money(item.amount,2)}</span>{onReverseDebtForgiveness && !item.reversed && <button type="button" className="text-blue-600 hover:underline" onClick={() => { setClaimReverseDate(dateAfter(0)); setDialog({type:'reverse-debt-forgiveness',data:item,title:L('Tilbakefør ettergivelse','Reverse waiver','Đảo miễn nợ')}); }}>{L('Angre','Reverse','Đảo')}</button>}</span></div>)}
                    </div>}
                    {Array.isArray(d.openItemAllocations) && d.openItemAllocations.length > 0 && (
                      <div className="space-y-1.5 text-xs text-slate-600">
                        <span className="font-semibold text-slate-800">{L("Tilknyttede kildeposteringer", "Linked postings", "Bút toán đã phân bổ")}</span>
                        {d.openItemAllocations.map(alloc => (
                          <div key={alloc.id} className="flex justify-between gap-2">
                            <span>
                              {alloc.date} · Ref: {alloc.sourceReference || alloc.source?.journalID?.slice(0, 8) || "Kildepost"}
                              {alloc.unlinked ? " · " + L("Fjernet", "Unlinked", "Đã hủy") : ""}
                            </span>
                            <span className="flex items-center gap-2">
                              <span className={`font-mono tabular-nums ${alloc.unlinked ? "line-through text-slate-400" : "font-semibold text-emerald-700"}`}>
                                {money(alloc.amount, 2)}
                              </span>
                              {onUnlinkAllocation && !alloc.unlinked && (
                                <button
                                  type="button"
                                  className="text-blue-600 hover:underline"
                                  onClick={() => openUnlinkAllocation(alloc)}
                                >
                                  {L("Angre", "Unlink", "Hủy")}
                                </button>
                              )}
                            </span>
                          </div>
                        ))}
                      </div>
                    )}
                    {onAllocateExistingPosting && !isReversed && d.status !== "draft" && Number(d.principalRemainingAmount ?? d.remainingAmount ?? 0) > 0 && (
                      <button
                        type="button"
                        onClick={() => openLinkExisting(d, isPayable ? "purchase" : "sale")}
                        className="flex w-full items-center justify-center gap-2 rounded-xl border border-slate-200 bg-surface px-4 py-2.5 text-sm font-semibold text-slate-700 hover:bg-slate-50"
                      >
                        <Link2 size={16} />
                        {L("Koble til eksisterende bilag", "Link existing posting", "Gắn thanh toán đã có")}
                      </button>
                    )}
                    {onIssueSupplementaryClaim && !isReversed && d.canCreateSupplementaryClaim && (
                      <button type="button" onClick={() => openSupplementaryClaim(d, isPayable ? "purchase" : "sale")}
                        className="flex w-full items-center justify-center gap-2 rounded-xl border border-slate-200 bg-surface px-4 py-2.5 text-sm font-semibold text-slate-700 hover:bg-slate-50">
                        <Plus size={16} />{L("Registrer renter / gebyr", "Record interest / fee", "Ghi nhận lãi / phí")}
                      </button>
                    )}
                    {onCreateNonCashSettlement && !isReversed && d.canCreateSupplementaryClaim && Number(d.principalRemainingAmount) > 0 && (
                      <button type="button" onClick={() => openNonCash(d, isPayable ? "purchase" : "sale")}
                        className="flex w-full items-center justify-center gap-2 rounded-xl border border-slate-200 bg-surface px-4 py-2.5 text-sm font-semibold text-slate-700 hover:bg-slate-50">
                        {L("Andre måter å gjøre opp på", "Other ways to settle", "Các cách tất toán khác")}
                      </button>
                    )}
                    {!isSettled && !isReversed && d.status !== "draft" && (
                      <div>
                        {!showPaymentForm ? (
                          <button
                            type="button"
                            onClick={() => {
                              setPaymentAmount(remaining.toFixed(2));
                              setPaymentDate(todayIso);
                              setManualPaymentAllocation(null);
                              setPaymentAccount(defaultPaymentAccountCode);
                              setPaymentReference(d.reference || d.invoiceNumber || "");
                              setShowPaymentForm(true);
                            }}
                            className="flex w-full items-center justify-center gap-2 rounded-xl bg-blue-600 px-4 py-2.5 text-sm font-semibold text-white shadow-sm hover:bg-blue-700 transition-colors focus:outline-none focus:ring-2 focus:ring-blue-500"
                          >
                            <CreditCard size={16} />
                            {L("Registrer betaling...", "Record payment...", "Ghi nhận thanh toán...")}
                          </button>
                        ) : (
                          <div className="rounded-xl border border-blue-200 bg-blue-50/60 p-3.5">
                            <div className="mb-2.5 flex items-center justify-between">
                              <span className="text-xs font-bold uppercase tracking-wider text-blue-900">
                                {L("Registrer betaling", "Record payment", "Đăng ký thanh toán")}
                              </span>
                              <button
                                type="button"
                                onClick={() => setShowPaymentForm(false)}
                                className="text-xs font-medium text-slate-500 hover:text-slate-800"
                              >
                                {L("Avbryt", "Cancel", "Hủy")}
                              </button>
                            </div>
                            <div className="space-y-2.5">
                              <div>
                                <label className="block text-[13px] font-medium text-slate-600">
                                  {L("Betalingsdato", "Payment date", "Ngày thanh toán")}
                                </label>
                                <WorkspaceInput
                                  type="date"
                                  language={selectedLanguage}
                                  value={paymentDate}
                                  onInput={(e) => setPaymentDate(e.currentTarget.value)}
                                  onChange={(e) => setPaymentDate(e.target.value)}
                                  className={`${inputClass} mt-1 text-xs`}
                                />
                              </div>
                              <div>
                                <label className="block text-[13px] font-medium text-slate-600">
                                  {L("Betalingskonto", "Payment account", "Tài khoản thanh toán")}
                                </label>
                                <select
                                  value={paymentAccount}
                                  onChange={(e) => setPaymentAccount(e.target.value)}
                                  className={`${inputClass} mt-1 text-xs`}
                                >
                                  {paymentAccounts.map((acc) => (
                                    <option key={acc.code} value={acc.code}>
                                      {formatPaymentAccountOption(acc, true)}
                                    </option>
                                  ))}
                                </select>
                              </div>
                              <div>
                                <label className="block text-[13px] font-medium text-slate-600">
                                  {L("Beløp å betale", "Amount to pay", "Số tiền thanh toán")}
                                </label>
                                <input
                                  type="number"
                                  step="0.01"
                                  value={paymentAmount}
                                  onChange={(e) => setPaymentAmount(e.target.value)}
                                  className={`${inputClass} mt-1 font-mono text-xs`}
                                />
                              </div>
                              <div>
                                <label className="block text-[13px] font-medium text-slate-600">
                                  {L("Referanse (KID / bilag)", "Reference", "Tham chiếu")}
                                </label>
                                <input
                                  type="text"
                                  placeholder={L("KID eller bilagsreferanse", "Reference", "Tham chiếu thanh toán")}
                                  value={paymentReference}
                                  onChange={(e) => setPaymentReference(e.target.value)}
                                  className={`${inputClass} mt-1 text-xs`}
                                />
                              </div>
                              <ClaimPaymentAllocation transaction={d} amount={paymentAmount} account={paymentAccount}
                                language={selectedLanguage} money={money} claimKindLabel={claimKindLabel}
                                automatic={paymentAllocation(d, paymentAmount)} manual={manualPaymentAllocation}
                                setManual={setManualPaymentAllocation} inputClass={inputClass} />
                              <button
                                type="button"
                                disabled={paymentBusy}
                                onClick={async () => {
                                  try {
                                    const allocation = resolvedPaymentAllocation(d, paymentAmount);
                                    if (Number(paymentAmount) <= 0 || allocation.unallocatedOre !== 0) {
                                      throw new Error(L("Kontroller beløpet mot utestående saldo.", "Check the amount against the open balance.", "Kiểm tra số tiền với công nợ còn lại."));
                                    }
                                    setPaymentBusy(true);
                                    if (onRecordPayment) {
                                      await onRecordPayment({
                                        id: d.purchaseID || d.documentID || d.id || d.journalID,
                                        amount: paymentAmount,
                                        principalAmount: allocation.principalAmount,
                                        claimAllocations: allocation.claimAllocations,
                                        date: paymentDate,
                                        account: paymentAccount,
                                        reference: paymentReference,
                                      });
                                    }
                                    setToast(L("Betalingen er registrert.", "Payment recorded.", "Đã ghi nhận thanh toán."));
                                    setShowPaymentForm(false);
                                  } catch (err) {
                                    setToast(err.message || L("Kunne ikke registrere betaling", "Could not record payment", "Không thể ghi nhận thanh toán"));
                                  } finally {
                                    setPaymentBusy(false);
                                  }
                                }}
                                className="mt-2 w-full rounded-lg bg-blue-600 py-2 text-xs font-semibold text-white shadow hover:bg-blue-700 transition-colors"
                              >
                                {paymentBusy ? "..." : L("Bokfør betaling", "Post payment", "Ghi sổ thanh toán")}
                              </button>
                            </div>
                          </div>
                        )}
                      </div>
                    )}

                    {paymentsList.length > 0 && (
                      <div>
                        <span className="text-xs font-bold uppercase tracking-wider text-slate-500">
                          {L("Registrerte betalinger", "Recorded payments", "Lịch sử thanh toán")}
                        </span>
                        <div className="mt-1.5 divide-y divide-slate-200/70 text-xs">
                          {paymentsList.map((p, i) => {
                            const bankSubtitle = resolvePaymentBankSubtitle(p.account);
                            return (
                              <div key={p.id || i} className="flex flex-col gap-1.5 py-2">
                                <div className="flex items-center justify-between gap-2">
                                  <p className="font-medium text-slate-800 truncate">
                                    {dateLabel(p.date)}
                                  </p>
                                  <span className="font-mono font-semibold text-slate-900 tabular-nums shrink-0">
                                    {money(p.amount, 2)}
                                  </span>
                                </div>
                                <div className="flex items-center justify-between gap-2">
                                  <span className="font-mono text-[12px] text-slate-500 truncate" title={resolveAccLabel(p.account)}>
                                    {bankSubtitle}
                                  </span>
                                  {onReversePayment && p.id && !isReversed && (
                                    <button
                                      type="button"
                                      disabled={reversingPaymentId === p.id}
                                      onClick={async () => {
                                        try {
                                          setReversingPaymentId(p.id);
                                          await onReversePayment({
                                            paymentID: p.id,
                                            reason: L("Angret betaling", "Reversed payment", "Hủy thanh toán"),
                                          });
                                          setDialog((prev) =>
                                            prev
                                              ? {
                                                  ...prev,
                                                  data: {
                                                    ...prev.data,
                                                    status: "pending",
                                                    isSettled: false,
                                                    remainingAmount: Number(prev.data?.remainingAmount || 0) + Number(p.amount || 0),
                                                    payments: (prev.data?.payments || []).filter((item) => item.id !== p.id),
                                                  },
                                                }
                                              : prev
                                          );
                                          setToast(
                                            L(
                                              "Betalingen er angret og beløpet står nå som utestående.",
                                              "Payment reversed and amount is now outstanding.",
                                              "Đã hủy thanh toán, số dư đã trở lại trạng thái chờ thanh toán."
                                            )
                                          );
                                        } catch (err) {
                                          setToast(err.message || L("Kunne ikke angre betaling", "Could not reverse payment", "Không thể hủy thanh toán"));
                                        } finally {
                                          setReversingPaymentId(null);
                                        }
                                      }}
                                      className="inline-flex items-center gap-1 rounded-md border border-rose-200 bg-rose-50/80 px-2 py-1 text-[12px] font-medium text-rose-700 hover:bg-rose-100 transition-colors disabled:opacity-50 shrink-0"
                                    >
                                      <Trash2 size={11} />
                                      {reversingPaymentId === p.id
                                        ? "..."
                                        : L("Angre betaling", "Undo payment", "Hủy thanh toán (Angre betalt)")}
                                    </button>
                                  )}
                                </div>
                              </div>
                            );
                          })}
                        </div>
                      </div>
                    )}

                    <div className="mt-auto pt-2 flex flex-col gap-2">
                      {hasFiles && (
                        <button
                          type="button"
                          onClick={() => setShowDocPreview((p) => !p)}
                          className={`${secondaryButtonClass} ${focusClass} text-xs justify-center`}
                        >
                          <Eye size={13} />
                          {showDocPreview
                            ? L("Skjul vedlagt bilag", "Hide attached voucher", "Ẩn chứng từ đính kèm")
                            : L(`Vis vedlagt bilag (${files.length})`, `View attached voucher (${files.length})`, `Xem chứng từ đính kèm (${files.length})`)}
                        </button>
                      )}
                      {d.status === "draft" && (
                        <div className="flex gap-2">
                          <button
                            type="button"
                            onClick={() => {
                              setDialog(null);
                              createDocument(d.type === "income" ? "invoice" : "voucher", d);
                            }}
                            className={`${primaryButtonClass} ${focusClass} text-xs justify-center flex-1`}
                          >
                            <Pencil size={13} />
                            {L("Rediger utkast", "Edit draft", "Sửa bản nháp")}
                          </button>
                          <button
                            type="button"
                            onClick={() =>
                              setDialog({
                                type: "delete-draft",
                                title: L("Slett utkast", "Delete draft", "Xóa bản nháp"),
                                data: d,
                              })
                            }
                            className={`${secondaryButtonClass} text-rose-600 ${focusClass} text-xs justify-center`}
                          >
                            <Trash2 size={13} />
                          </button>
                        </div>
                      )}
                      {isPayable && d.purchaseID && !isReversed && onCancelPurchase && (
                        <>
                          {!confirmCancelPurchase ? (
                            <button
                              type="button"
                              onClick={() => setConfirmCancelPurchase(true)}
                              className={`${secondaryButtonClass} text-rose-600 hover:bg-rose-50 ${focusClass} text-xs justify-center`}
                            >
                              <Trash2 size={13} />
                              {L("Angre kjøpsregistrering", "Reverse purchase", "Đảo bút toán mua hàng")}
                            </button>
                          ) : (
                            <div className="rounded-xl border border-rose-200 bg-rose-50/80 p-3 text-xs text-rose-900 space-y-2">
                              <p className="font-semibold">{L("Angre kjøpsregistrering?", "Reverse purchase?", "Hủy đăng ký mua hàng?")}</p>
                              <input
                                type="text"
                                placeholder={L("Oppgi begrunnelse...", "Enter reason...", "Nhập lý do hủy...")}
                                value={cancelPurchaseReason}
                                onChange={(e) => setCancelPurchaseReason(e.target.value)}
                                className={`${inputClass} text-xs`}
                              />
                              <div className="flex justify-end gap-2">
                                <button
                                  type="button"
                                  onClick={() => setConfirmCancelPurchase(false)}
                                  className={`${secondaryButtonClass} text-xs py-1 px-2.5`}
                                >
                                  {L("Avbryt", "Cancel", "Hủy")}
                                </button>
                                <button
                                  type="button"
                                  disabled={cancelPurchaseBusy || !cancelPurchaseReason.trim()}
                                  onClick={async () => {
                                    try {
                                      setCancelPurchaseBusy(true);
                                      await onCancelPurchase({
                                        purchaseID: d.purchaseID,
                                        reason: cancelPurchaseReason.trim(),
                                      });
                                      setConfirmCancelPurchase(false);
                                      setDialog(null);
                                      setToast(L("Kjøpet er tilbakeført.", "Purchase reversed.", "Đã đảo chứng từ mua."));
                                    } catch (err) {
                                      setToast(err.message, "error");
                                    } finally {
                                      setCancelPurchaseBusy(false);
                                    }
                                  }}
                                  className="rounded-lg bg-rose-600 px-3 py-1.5 text-xs font-semibold text-white hover:bg-rose-700 disabled:opacity-40"
                                >
                                  {L("Bekreft", "Confirm", "Xác nhận")}
                                </button>
                              </div>
                            </div>
                          )}
                        </>
                      )}
                      <button
                        type="button"
                        onClick={() => setDialog(null)}
                        className={`${primaryButtonClass} ${focusClass} text-xs justify-center`}
                      >
                        {L("Lukk vindu", "Close window", "Đóng cửa sổ")}
                      </button>
                    </div>
                  </div>
                );

                return (
                  <div className="flex flex-col gap-5">
                    {dialog.previousDialog && (
                      <div>
                        <button
                          type="button"
                          onClick={() => setDialog(dialog.previousDialog)}
                          className={`inline-flex items-center gap-1.5 text-[13px] font-medium text-blue-600 hover:underline ${focusClass}`}
                        >
                          <ArrowLeft size={14} />
                          <span>{L("Tilbake til oversikt", "Back to list", "Quay lại danh sách")}</span>
                        </button>
                      </div>
                    )}

                    {/* Top Status Banner & Meta Summary Grid */}
                    <div className="flex flex-col gap-3">
                      {isReversed ? (
                        <div className="flex items-center justify-between rounded-xl border border-slate-300 bg-slate-100/90 px-4 py-3 text-slate-800">
                          <div className="flex items-center gap-2.5">
                            <span className="flex size-7 items-center justify-center rounded-full bg-slate-500 text-white shadow-sm shrink-0">
                              <AlertCircle size={16} strokeWidth={2.5} />
                            </span>
                            <div>
                              <span className="text-sm font-bold tracking-tight">
                                {L("Tilbakeført · Kreditert", "Reversed · Credited", "Đã đảo bút toán · Đã hủy")}
                              </span>
                              <p className="text-xs text-slate-600">
                                {L(
                                  "Dette bilaget er reversert i regnskapet og har 0,00 kr utestående.",
                                  "This voucher has been reversed in the accounts.",
                                  "Chứng từ này đã được đảo ngược trong sổ kế toán."
                                )}
                              </p>
                            </div>
                          </div>
                          <span className="font-mono text-sm font-bold tabular-nums text-slate-700 shrink-0">
                            0,00 kr
                          </span>
                        </div>
                      ) : isSettled ? (
                        <div className="flex items-center justify-between rounded-xl border border-emerald-200 bg-emerald-50/80 px-4 py-3 text-emerald-800">
                          <div className="flex items-center gap-2.5">
                            <span className="flex size-7 items-center justify-center rounded-full bg-emerald-500 text-white shadow-sm shrink-0">
                              <Check size={16} strokeWidth={2.5} />
                            </span>
                            <div>
                              <span className="text-sm font-bold tracking-tight">
                                {L("Oppgjort · Ferdig betalt", "Settled · Fully paid", "Đã tất toán · Đã thanh toán đủ")}
                              </span>
                              <p className="text-xs text-emerald-700">
                                {isPayable
                                  ? L("Dette kjøpet er betalt og bokført.", "This purchase is paid and posted.", "Khoản mua này đã được thanh toán.")
                                  : L("Innbetaling er mottatt og bokført.", "Payment received and posted.", "Khoản thu này đã được thanh toán.")}
                              </p>
                            </div>
                          </div>
                          <span className="font-mono text-sm font-bold tabular-nums text-emerald-700 shrink-0">
                            0,00 kr
                          </span>
                        </div>
                      ) : (
                        <div
                          className={`flex items-center justify-between rounded-xl border px-4 py-3 ${
                            isOverdue
                              ? "border-rose-300 bg-rose-50/90 text-rose-800"
                              : "border-amber-300 bg-amber-50/90 text-amber-800"
                          }`}
                        >
                          <div className="flex items-center gap-2.5">
                            <span
                              className={`flex size-7 items-center justify-center rounded-full text-white shadow-sm shrink-0 ${
                                isOverdue ? "bg-rose-500" : "bg-amber-500"
                              }`}
                            >
                              <AlertCircle size={16} strokeWidth={2.5} />
                            </span>
                            <div>
                              <span className="text-sm font-bold tracking-tight">
                                {isOverdue ? `${L("Forfalt", "Overdue", "Quá hạn")} · ` : ""}
                                {L("Uoppgjort · Venter på betaling", "Unsettled · Awaiting payment", "Chưa tất toán · Chờ thanh toán")}
                              </span>
                              <p className="text-xs opacity-85">
                                {dueDateVal
                                  ? `${L("Forfallsdato", "Due date", "Hạn thanh toán")}: ${dateLabel(dueDateVal, { day: "numeric", month: "short", year: "numeric" })}`
                                  : "—"}
                              </p>
                            </div>
                          </div>
                          <span className="font-mono text-sm font-bold tabular-nums shrink-0">
                            {money(remaining, 2)}
                          </span>
                        </div>
                      )}

                      <dl className="grid grid-cols-2 sm:grid-cols-5 gap-3 rounded-xl border border-slate-200 bg-slate-50/70 p-3.5 text-xs">
                        <div>
                          <dt className="text-slate-500 font-medium">
                            {isPayable ? L("Leverandør", "Supplier", "Nhà cung cấp") : L("Kunde", "Customer", "Khách hàng")}
                          </dt>
                          <dd className="mt-1 text-sm font-semibold text-slate-900 truncate" title={partner}>
                            {partner}
                          </dd>
                        </div>
                        <div>
                          <dt className="text-slate-500 font-medium">
                            {L("Faktura / Bilagsnr.", "Invoice / Voucher no.", "Số HĐ / Chứng từ")}
                          </dt>
                          <dd className="mt-1 font-mono text-sm font-semibold text-blue-600 truncate" title={`${invoiceNum} (${bilagNr})`}>
                            {invoiceNum.startsWith("#") ? invoiceNum : `#${invoiceNum}`}
                          </dd>
                        </div>
                        <div>
                          <dt className="text-slate-500 font-medium">
                            {L("Bilagsdato", "Voucher date", "Ngày chứng từ")}
                          </dt>
                          <dd className="mt-1 text-sm font-semibold text-slate-900 whitespace-nowrap">
                            {dateLabel(d.invoiceDate || d.date || d.issuedOn, { day: "numeric", month: "short", year: "numeric" }) || "—"}
                          </dd>
                        </div>
                        <div>
                          <dt className="text-slate-500 font-medium">
                            {L("Forfallsdato", "Due date", "Hạn thanh toán")}
                          </dt>
                          <dd className={`mt-1 text-sm font-semibold whitespace-nowrap ${isOverdue ? "text-rose-600" : "text-slate-900"}`}>
                            {dateLabel(dueDateVal || d.date, { day: "numeric", month: "short", year: "numeric" }) || "—"}
                          </dd>
                        </div>
                        <div className="col-span-2 sm:col-span-1">
                          <dt className="text-slate-500 font-medium">
                            {L("Hovedkonto", "Account", "Tài khoản")}
                          </dt>
                          <dd className="mt-1 font-mono text-xs font-semibold text-slate-800 truncate" title={resolveAccLabel(primaryAccountCode)}>
                            {resolveAccLabel(primaryAccountCode)}
                          </dd>
                        </div>
                      </dl>
                    </div>

                    {/* Main Content Area: Left (Line Items + Postings) & Right (Sidebar or Document Preview) */}
                    <div
                      className={`grid gap-5 ${
                        showDocPreview && hasFiles
                          ? "lg:grid-cols-2 items-stretch"
                          : dialogSize === "wide" || dialogSize === "full"
                          ? "grid-cols-1 md:grid-cols-[minmax(0,1.45fr)_minmax(340px,1fr)] items-start"
                          : "grid-cols-1 md:grid-cols-[minmax(0,1.35fr)_minmax(310px,1fr)] items-start"
                      }`}
                    >
                      {/* Left Column: Line Items + General Ledger Postings */}
                      <div className="flex flex-col gap-5 min-w-0">
                        {/* 1. Spesifikasjon / Fakturalinjer */}
                        <div className="rounded-xl border border-slate-200 overflow-hidden bg-surface">
                          <div className="px-4 py-2.5 border-b border-slate-200 bg-slate-50 font-semibold text-xs text-slate-600 uppercase tracking-wider flex items-center justify-between">
                            <span>
                              {isPayable
                                ? L("Kjøpsspesifikasjon (Kostnadslinjer)", "Purchase lines", "Chi tiết khoản mua")
                                : L("Fakturaspesifikasjon (Fakturalinjer)", "Invoice lines", "Chi tiết dòng hóa đơn")}
                            </span>
                            <span className="font-mono text-[12px] font-normal text-slate-500">
                              {rawLines.length} {L("linjer", "lines", "dòng")}
                            </span>
                          </div>
                          <div className="overflow-x-auto">
                            <table className="w-full text-left text-xs">
                              <thead>
                                <tr className="border-b border-slate-200 text-slate-500 bg-slate-50/40">
                                  <th className="py-2.5 px-3.5 font-medium">{L("Beskrivelse", "Description", "Mô tả")}</th>
                                  <th className="py-2.5 px-2.5 font-medium whitespace-nowrap">{L("Konto", "Account", "Tài khoản")}</th>
                                  <th className="py-2.5 px-2.5 font-medium text-right whitespace-nowrap">{L("Netto", "Net", "Chưa thuế")}</th>
                                  <th className="py-2.5 px-2.5 font-medium text-right whitespace-nowrap">{L("Mva", "VAT", "MVA")}</th>
                                  <th className="py-2.5 px-3.5 font-medium text-right whitespace-nowrap">{L("Sum", "Total", "Tổng")}</th>
                                </tr>
                              </thead>
                              <tbody className="divide-y divide-slate-100">
                                {rawLines.map((line, idx) => (
                                  <tr key={idx} className="hover:bg-slate-50/60">
                                    <td className="py-2.5 px-3.5 text-slate-900 font-medium">
                                      {line.description}
                                    </td>
                                    <td className="py-2.5 px-2.5 font-mono text-blue-600 whitespace-nowrap" title={resolveAccLabel(line.account)}>
                                      {line.account || primaryAccountCode}
                                    </td>
                                    <td className="py-2.5 px-2.5 text-right font-mono text-slate-700 tabular-nums whitespace-nowrap">
                                      {money(line.net, 2)}
                                    </td>
                                    <td className="py-2.5 px-2.5 text-right font-mono tabular-nums">
                                      {/* FIX3-G: the VAT rate sits on its own line
                                          above the VAT amount (it was appended
                                          inline, breaking the column rhythm).
                                          The rate is read from the line itself —
                                          never hardcoded — and the two-line
                                          layout is kept for 0% lines too. */}
                                      <span className="block text-[11px] leading-4 text-slate-400 whitespace-nowrap">{`${Number(line.vatRate) || 0}%`}</span>
                                      <span className="block text-slate-600 whitespace-nowrap">{money(line.vat, 2)}</span>
                                    </td>
                                    <td className="py-2.5 px-3.5 text-right font-mono font-semibold text-slate-900 tabular-nums whitespace-nowrap">
                                      {money(line.amount, 2)}
                                    </td>
                                  </tr>
                                ))}
                              </tbody>
                              <tfoot>
                                <tr className="border-t border-slate-200 bg-slate-50/70 font-semibold text-slate-800">
                                  <td className="py-2.5 px-3.5" colSpan={2}>{L("Sum totalt", "Total sum", "Tổng cộng")}</td>
                                  <td className="py-2.5 px-2.5 text-right font-mono tabular-nums whitespace-nowrap">{money(totalNet, 2)}</td>
                                  <td className="py-2.5 px-2.5 text-right font-mono tabular-nums whitespace-nowrap">{money(totalVat, 2)}</td>
                                  <td className="py-2.5 px-3.5 text-right font-mono text-sm font-bold text-slate-900 tabular-nums whitespace-nowrap">{money(totalAmount, 2)}</td>
                                </tr>
                              </tfoot>
                            </table>
                          </div>
                        </div>

                        {/* 2. Posteringer i hovedbok (Collapsible accordion — hidden by default, click to expand) */}
                        {postingsList.length > 0 && (
                          <div className="rounded-xl border border-slate-200 overflow-hidden bg-surface">
                            <button
                              type="button"
                              onClick={() => setShowPostingsDetail((prev) => !prev)}
                              className="w-full px-4 py-3 bg-slate-50 hover:bg-slate-100/80 transition-colors font-semibold text-xs text-slate-700 uppercase tracking-wider flex items-center justify-between text-left"
                            >
                              <span className="flex items-center gap-2">
                                {showPostingsDetail ? <ChevronDown size={15} className="text-blue-600" /> : <ChevronRight size={15} className="text-slate-500" />}
                                <span>
                                  {L("Posteringer i hovedbok", "General ledger postings", "Bút toán sổ cái")} ({postingsList.length})
                                </span>
                              </span>
                              <span className="flex items-center gap-2 font-normal normal-case">
                                <span className="font-mono text-[12px] text-slate-500">
                                  {L("Bilag", "Voucher", "Chứng từ")} {bilagNr}
                                </span>
                                <span className="rounded-md border border-slate-200 bg-surface px-2 py-0.5 text-[12px] font-medium text-blue-600">
                                  {showPostingsDetail
                                    ? L("Skjul bokføring", "Hide postings", "Ẩn bút toán")
                                    : L("Vis bokføring", "Show postings", "Xem bút toán")}
                                </span>
                              </span>
                            </button>
                            {showPostingsDetail && (
                              <div className="border-t border-slate-200 overflow-x-auto">
                                <table className="w-full text-left text-xs">
                                  <thead>
                                    <tr className="border-b border-slate-200 bg-slate-50/40 text-slate-500">
                                      <th className="px-3.5 py-2 font-medium whitespace-nowrap">{L("Konto", "Account", "Tài khoản")}</th>
                                      <th className="px-3.5 py-2 font-medium">{L("Kontonavn / Beskrivelse", "Account name", "Tên tài khoản")}</th>
                                      <th className="px-3.5 py-2 text-right font-medium whitespace-nowrap">Debet</th>
                                      <th className="px-3.5 py-2 text-right font-medium whitespace-nowrap">Kredit</th>
                                    </tr>
                                  </thead>
                                  <tbody className="divide-y divide-slate-100">
                                    {postingsList.map((p, idx) => (
                                      <tr key={idx} className={`hover:bg-slate-50/60 ${p.isPaymentRow ? "bg-emerald-50/20" : ""}`}>
                                        <td className="px-3.5 py-2 font-mono font-semibold text-blue-600 whitespace-nowrap">
                                          {p.code}
                                        </td>
                                        <td className="px-3.5 py-2 text-slate-800 font-medium">
                                          {p.accName || partner}
                                        </td>
                                        <td className="px-3.5 py-2 text-right font-mono tabular-nums text-slate-900 whitespace-nowrap">
                                          {p.debit > 0 ? money(p.debit, 2) : "—"}
                                        </td>
                                        <td className="px-3.5 py-2 text-right font-mono tabular-nums text-slate-900 whitespace-nowrap">
                                          {p.credit > 0 ? money(p.credit, 2) : "—"}
                                        </td>
                                      </tr>
                                    ))}
                                  </tbody>
                                  <tfoot>
                                    <tr className="border-t border-slate-200 bg-slate-50/70 font-semibold text-slate-800">
                                      <td className="px-3.5 py-2" colSpan={2}>{L("Sum posteringer (Balanse)", "Total postings", "Tổng đối ứng")}</td>
                                      <td className="px-3.5 py-2 text-right font-mono tabular-nums text-emerald-700 whitespace-nowrap">
                                        {money(totalPostingDebit, 2)}
                                      </td>
                                      <td className="px-3.5 py-2 text-right font-mono tabular-nums text-emerald-700 whitespace-nowrap">
                                        {money(totalPostingCredit, 2)}
                                      </td>
                                    </tr>
                                  </tfoot>
                                </table>
                              </div>
                            )}
                          </div>
                        )}

                        {showDocPreview && hasFiles && sidebarContent}
                      </div>

                      {/* Right Column: File Preview Panel (when Vis bilag is active) OR Payment Summary Sidebar */}
                      {showDocPreview && hasFiles ? (
                        <div className="flex flex-col gap-2 min-w-0 h-full">
                          <div className="flex items-center justify-between px-1 shrink-0">
                            <span className="text-xs font-bold uppercase tracking-wider text-slate-600 flex items-center gap-1.5">
                              <Paperclip size={13} /> {L("Vedlagt bilag", "Attached document", "Tài liệu đính kèm")} ({files.length})
                            </span>
                            {files.length > 1 && (
                              <div className="flex gap-1">
                                {files.map((f, i) => (
                                  <button
                                    key={i}
                                    type="button"
                                    onClick={() => setSelectedDocFileIndex(i)}
                                    className={`px-2 py-0.5 text-xs rounded font-medium transition-colors ${
                                      selectedDocFileIndex === i
                                        ? "bg-blue-600 text-white"
                                        : "bg-slate-100 text-slate-600 hover:bg-slate-200"
                                    }`}
                                  >
                                    {i + 1}
                                  </button>
                                ))}
                              </div>
                            )}
                          </div>
                          {activeFile && (
                            <div className="flex-1 min-h-[620px] flex flex-col">
                              {activeFile.type === "application/pdf" || (activeFile.name && activeFile.name.toLowerCase().endsWith(".pdf")) ? (
                                <PDFPreview
                                  url={activeFile.url}
                                  title={activeFile.name || invoiceNum}
                                  language={selectedLanguage}
                                  className="w-full flex-1 min-h-[620px] h-full"
                                  onOpenExternal={() => handleOpenExternalFile(activeFile)}
                                />
                              ) : (
                                <div className="flex-1 rounded-xl border border-slate-200 bg-surface flex flex-col items-center justify-center p-3">
                                  <PreviewImage
                                    src={activeFile.url}
                                    name={activeFile.name}
                                    rotation={previewRotationFor(activeFile)}
                                    onRotate={() => rotatePreviewFile(activeFile)}
                                    rotateLabel={L("Roter", "Rotate", "Xoay")}
                                    imgClassName="max-h-[580px] max-w-full rounded-lg object-contain shadow-sm"
                                    maxHeight={580}
                                  />
                                  <div className="mt-2 flex w-full items-center justify-between text-xs text-slate-500 px-2">
                                    <span className="truncate max-w-[200px]">{activeFile.name}</span>
                                    <button
                                      type="button"
                                      onClick={() => handleOpenExternalFile(activeFile)}
                                      className="inline-flex items-center gap-1 font-medium text-blue-600 hover:underline"
                                    >
                                      {L("Åpne i Forhåndsvisning", "Open in Preview", "Mở trong cửa sổ riêng")} <ExternalLink size={12} />
                                    </button>
                                  </div>
                                </div>
                              )}
                            </div>
                          )}
                        </div>
                      ) : (
                        sidebarContent
                      )}
                    </div>
                  </div>
                );
              })()}
            </div>
            {active && confirmDiscardDialog && <div ref={discardDialogRef} className="absolute inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" role="alertdialog" aria-modal="true" aria-labelledby="discard-dialog-title">
              <div className="w-full max-w-sm rounded-xl border border-slate-200 bg-surface p-6 shadow-xl">
                <h3 id="discard-dialog-title" className="font-semibold text-slate-900">{L('Forkaste endringer?', 'Discard changes?', 'Bỏ thay đổi?')}</h3>
                <p className="mt-2 text-sm text-slate-600">{L('Endringene er ikke lagret.', 'Your changes have not been saved.', 'Các thay đổi chưa được lưu.')}</p>
                <div className="mt-5 flex justify-end gap-2"><button type="button" autoFocus className={secondaryButtonClass} onClick={() => setConfirmDiscardDialog(false)}>{L('Fortsett å redigere','Keep editing','Tiếp tục chỉnh sửa')}</button><button type="button" className={primaryButtonClass} onClick={() => closeTopDialog(true)}>{L('Forkast','Discard','Bỏ thay đổi')}</button></div>
              </div>
            </div>}
            {/* Bottom, right, and corner drag handles so user can resize the modal window smoothly without closing */}
            {dialog.type !== "record-payment" && dialog.type !== "delete-draft" && (
              <>
                <div
                  onMouseDown={(e) => startDialogResize(e, "vertical")}
                  title={selectedLanguage === "vi" ? "Kéo xuống để mở rộng chiều dọc cửa sổ" : "Dra nedover for å gjøre vinduet høyere"}
                  className="group absolute inset-x-0 bottom-0 z-20 flex h-3.5 cursor-ns-resize items-center justify-center"
                >
                  <span className="h-1 w-10 rounded-full bg-slate-400/30 transition-colors group-hover:bg-blue-500/60" />
                </div>
                <div
                  onMouseDown={(e) => startDialogResize(e, "horizontal")}
                  title={selectedLanguage === "vi" ? "Kéo ngang để mở rộng chiều rộng cửa sổ" : "Dra sidelengs for å gjøre vinduet bredere"}
                  className="absolute inset-y-0 right-0 z-20 w-3 cursor-ew-resize"
                />
                <div
                  onMouseDown={(e) => startDialogResize(e, "both")}
                  title={selectedLanguage === "vi" ? "Kéo góc để thay đổi kích thước cửa sổ" : "Dra hjørnet for å endre størrelse"}
                  className="absolute bottom-0 right-0 z-30 h-5 w-5 cursor-nwse-resize"
                />
              </>
            )}
          </section>
        </div>
        ))(dialogForLayer);
      })}

      {toast && (
        <div
          role="status"
          aria-live="polite"
          className={`fixed bottom-5 left-1/2 z-[100] flex max-w-[calc(100%-2rem)] -translate-x-1/2 items-center gap-2.5 rounded-xl border px-4 py-3 text-[14px] shadow-lg ${
            toastKind === "error"
              ? "border-rose-200 bg-rose-50 text-rose-800"
              : "border-slate-200 bg-surface text-slate-700"
          }`}
        >
          <span className={`flex size-5 shrink-0 items-center justify-center rounded-full ${
            toastKind === "error" ? "bg-rose-100 text-rose-700" : "bg-emerald-50 text-emerald-600"
          }`}>
            {toastKind === "error" ? <AlertCircle size={12} strokeWidth={2.5} /> : <Check size={12} strokeWidth={2.5} />}
          </span>
          {t(toast)}
        </div>
      )}
    </div>
  );
}
