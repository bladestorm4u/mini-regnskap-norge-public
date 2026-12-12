import React, { useEffect, useId, useRef, useState } from "react";
import {
  ArrowRight,
  Check,
  ChevronDown,
  Download,
  FileText,
  LayoutTemplate,
  Printer,
} from "lucide-react";

export const exampleInvoice = {
  number: "2026-0041",
  date: "2026-10-23",
  dueDate: "2026-11-06",
  currency: "NOK",
  status: "pending",
  company: {
    name: "Nordlys Studio AS",
    address: "Eksempelveien 12",
    city: "0150 Oslo, Norge",
    orgNumber: "123 456 789",
    email: "post@example.invalid",
    phone: "+47 00 00 00 00",
  },
  customer: {
    name: "Fjord & Form AS",
    contact: "Økonomiavdelingen",
    address: "Kundegata 8",
    city: "5003 Bergen, Norge",
    email: "kunde@example.invalid",
  },
  payment: {
    bankAccount: "1234 56 78903",
    kid: "00000000417",
    iban: "NO93 1234 5678 903",
    swift: "EXAMPLENO",
  },
  lines: [
    {
      id: "1",
      description: "Design og rådgivning",
      detail: "Prosjektarbeid, oktober 2026",
      quantity: 12,
      unit: "timer",
      unitPrice: 1250,
      discount: 0,
      vatRate: 25,
    },
    {
      id: "2",
      description: "Oppsett og dokumentasjon",
      detail: "Leveranse i henhold til avtale",
      quantity: 1,
      unit: "stk",
      unitPrice: 3500,
      discount: 5,
      vatRate: 25,
    },
    {
      id: "3",
      description: "Drift og oppfølging",
      detail: "Månedlig oppfølging",
      quantity: 1,
      unit: "stk",
      unitPrice: 1800,
      discount: 0,
      vatRate: 25,
    },
  ],
  note: "Takk for samarbeidet. Oppgi KID-nummer ved betaling.",
};

/** Self-contained React + Tailwind + lucide-react component. All invoice data is replaceable. */
export default function InvoiceTemplates({
  invoice = exampleInvoice,
  uiLanguage = "no",
  documentLanguage = "no",
  selectedTemplate,
  onSelectTemplate,
  onUseTemplate,
  onDownload, onPrint,
}) {
  const [localTemplate, setLocalTemplate] = useState(1);
  const [pdfLanguage, setPdfLanguage] = useState(
    documentLanguage === "en" ? "en" : "no",
  );
  const [scale, setScale] = useState(1);
  const [paperHeight, setPaperHeight] = useState(1123);
  const host = useRef(null),
    paper = useRef(null);
  const active = selectedTemplate ?? localTemplate;
  const uid = useId().replace(/:/g, "");
  const ui = {
    no: {
      title: "Fakturamaler",
      subtitle:
        "Tre tydelige oppsett, samme innhold. Velg utseendet som passer bedriften.",
      standard: "Standard",
      modern: "Moderne",
      enterprise: "Detaljert",
      standardDesc: "Luftig og tradisjonelt",
      modernDesc: "Fokus på beløp og forfall",
      enterpriseDesc: "Detaljer og betalingsinformasjon",
      use: "Bruk denne malen",
      print: "Skriv ut",
      download: "Last ned PDF",
      language: "Fakturaspråk",
      sample: "Eksempeldata",
      a4: "A4 · 210 × 297 mm",
      preview: "Forhåndsvisning",
      template: "Mal",
    },
    en: {
      title: "Invoice templates",
      subtitle:
        "Three clear layouts, the same content. Choose the look that suits your business.",
      standard: "Standard",
      modern: "Modern",
      enterprise: "Detailed",
      standardDesc: "Airy and traditional",
      modernDesc: "Amount and due date in focus",
      enterpriseDesc: "Details and payment information",
      use: "Use this template",
      print: "Print",
      download: "Download PDF",
      language: "Invoice language",
      sample: "Sample data",
      a4: "A4 · 210 × 297 mm",
      preview: "Preview",
      template: "Template",
    },
    vi: {
      title: "Mẫu hóa đơn",
      subtitle:
        "Ba bố cục rõ ràng, cùng nội dung. Chọn mẫu phù hợp cho doanh nghiệp.",
      standard: "Tiêu chuẩn",
      modern: "Hiện đại",
      enterprise: "Chi tiết",
      standardDesc: "Tối giản và thoáng",
      modernDesc: "Nổi bật số tiền và hạn trả",
      enterpriseDesc: "Đầy đủ thông tin thanh toán",
      use: "Dùng mẫu này",
      print: "In hóa đơn",
      download: "Tải PDF",
      language: "Ngôn ngữ hóa đơn",
      sample: "Dữ liệu mẫu",
      a4: "A4 · 210 × 297 mm",
      preview: "Xem trước",
      template: "Mẫu",
    },
  }[uiLanguage];
  const en = pdfLanguage === "en";
  const copy = en
    ? {
        invoice: "INVOICE",
        to: "BILLED TO",
        from: "ISSUED BY",
        number: "Invoice number",
        date: "Invoice date",
        due: "Due date",
        amountDue: "Amount due",
        item: "Item",
        quantity: "Qty",
        price: "Unit price",
        discount: "Discount",
        vat: "VAT",
        amount: "Amount",
        net: "Subtotal",
        gross: "Total",
        pending: "Pending payment",
        paid: "Paid",
        details: "Payment details",
        bank: "Bank account",
        kid: "KID number",
        qr: "QR placeholder",
        qrHint: "Illustration only",
        note: "Thank you for your business. Please include the KID number with your payment.",
        org: "Org. no.",
        page: "Page",
        example: "SAMPLE",
      }
    : {
        invoice: "FAKTURA",
        to: "FAKTURERES TIL",
        from: "UTSTEDT AV",
        number: "Fakturanummer",
        date: "Fakturadato",
        due: "Forfallsdato",
        amountDue: "Å betale",
        item: "Beskrivelse",
        quantity: "Antall",
        price: "Enhetspris",
        discount: "Rabatt",
        vat: "MVA",
        amount: "Beløp",
        net: "Sum eks. MVA",
        gross: "Totalt",
        pending: "Venter på betaling",
        paid: "Betalt",
        details: "Betalingsinformasjon",
        bank: "Kontonummer",
        kid: "KID-nummer",
        qr: "QR-eksempel",
        qrHint: "Kun illustrasjon",
        note: "Takk for samarbeidet. Oppgi KID-nummer ved betaling.",
        org: "Org.nr.",
        page: "Side",
        example: "EKSEMPEL",
      };
  const format = (amount, decimals = 2) =>
    new Intl.NumberFormat(en ? "en-GB" : "nb-NO", {
      minimumFractionDigits: decimals,
      maximumFractionDigits: decimals,
    }).format(amount);
  const money = (amount) => `${format(amount)} kr`;
  const date = (value) =>
    new Intl.DateTimeFormat(en ? "en-GB" : "nb-NO", {
      day: "numeric",
      month: "long",
      year: "numeric",
    }).format(new Date(`${value}T12:00:00`));
  const lines = invoice.lines.map((line) => {
    const netOre = Math.round(
      line.quantity *
        line.unitPrice *
        (1 - Number(line.discount || 0) / 100) *
        100,
    );
    const vatOre = Math.round((netOre * line.vatRate) / 100);
    return { ...line, netOre, vatOre };
  });
  const netOre = lines.reduce((sum, line) => sum + line.netOre, 0),
    vatOre = lines.reduce((sum, line) => sum + line.vatOre, 0),
    grossOre = netOre + vatOre;
  const initials = invoice.company.name
    .split(/\s+/)
    .filter((word) => !["AS", "ENK"].includes(word))
    .slice(0, 2)
    .map((word) => word[0])
    .join("");
  const templates = [
    { id: 1, name: ui.standard, description: ui.standardDesc },
    { id: 2, name: ui.modern, description: ui.modernDesc },
    { id: 3, name: ui.enterprise, description: ui.enterpriseDesc },
  ];
  useEffect(() => {
    const element = host.current;
    const observer = new ResizeObserver(() =>
      setScale(Math.min(1, (element.clientWidth - 32) / 794)),
    );
    observer.observe(element);
    return () => observer.disconnect();
  }, []);
  useEffect(() => {
    const element = paper.current;
    const observer = new ResizeObserver(() =>
      setPaperHeight(element.offsetHeight),
    );
    observer.observe(element);
    return () => observer.disconnect();
  }, [active]);
  const select = (id) => {
    setLocalTemplate(id);
    onSelectTemplate?.(id);
  };
  const companyBlock = (center = false) => (
    <div className={center ? "text-center" : ""}>
      <div
        className={`flex items-center gap-3 ${center ? "justify-center" : ""}`}
      >
        <span className="flex size-11 shrink-0 items-center justify-center rounded-xl bg-blue-600 text-sm font-semibold text-white">
          {initials}
        </span>
        <h2 className="text-xl font-semibold tracking-tight text-slate-900">
          {invoice.company.name}
        </h2>
      </div>
      <div className="mt-4 space-y-1 text-[12px] leading-5 text-slate-500">
        <p>
          {invoice.company.address} · {invoice.company.city}
        </p>
        <p>
          {copy.org} {invoice.company.orgNumber} {copy.vat}
        </p>
        <p>{invoice.company.email}</p>
      </div>
    </div>
  );
  const customerBlock = () => (
    <div>
      <p className="mb-3 text-[10px] font-semibold uppercase tracking-wider text-slate-400">
        {copy.to}
      </p>
      <h3 className="text-[15px] font-semibold text-slate-800">
        {invoice.customer.name}
      </h3>
      <div className="mt-2 space-y-1 text-xs leading-5 text-slate-500">
        {invoice.customer.contact && <p>{invoice.customer.contact}</p>}
        <p>{invoice.customer.address}</p>
        <p>{invoice.customer.city}</p>
        <p>{invoice.customer.email}</p>
      </div>
    </div>
  );
  const meta = () => (
    <dl className="space-y-2.5 text-xs">
      {[
        [copy.number, invoice.number],
        [copy.date, date(invoice.date)],
        [copy.due, date(invoice.dueDate)],
      ].map(([label, value]) => (
        <div key={label} className="flex justify-between gap-5">
          <dt className="text-slate-400">{label}</dt>
          <dd className="font-medium text-slate-700">{value}</dd>
        </div>
      ))}
    </dl>
  );
  const statusBadge = () => (
    <span
      className={`inline-flex items-center gap-1.5 rounded-md px-2.5 py-1 text-[10px] font-medium ring-1 ring-inset ${invoice.status === "paid" ? "bg-emerald-50 text-emerald-700 ring-emerald-200" : "bg-amber-50 text-amber-800 ring-amber-200"}`}
    >
      <span
        className={`size-1.5 rounded-full ${invoice.status === "paid" ? "bg-emerald-500" : "bg-amber-500"}`}
      />
      {invoice.status === "paid" ? copy.paid : copy.pending}
    </span>
  );
  const table = (detailed = false) => (
    <table
      className={`${detailed ? "mt-6" : active === 2 ? "mt-8" : "mt-10"} w-full table-fixed border-collapse text-left text-xs`}
    >
      <colgroup>
        <col style={{ width: detailed ? "35%" : "48%" }} />
        <col style={{ width: detailed ? "9%" : "12%" }} />
        <col style={{ width: detailed ? "17%" : "20%" }} />
        {detailed && (
          <>
            <col style={{ width: "10%" }} />
            <col style={{ width: "10%" }} />
          </>
        )}
        <col style={{ width: detailed ? "19%" : "20%" }} />
      </colgroup>
      <thead className={detailed ? "bg-slate-50" : ""}>
        <tr className="border-b border-slate-200 text-[10px] text-slate-400">
          <th className={`pb-3 font-medium ${detailed ? "pl-3 pt-3" : ""}`}>
            {copy.item}
          </th>
          <th
            className={`pb-3 text-right font-medium ${detailed ? "pt-3" : ""}`}
          >
            {copy.quantity}
          </th>
          <th
            className={`pb-3 text-right font-medium ${detailed ? "pt-3" : ""}`}
          >
            {copy.price}
          </th>
          {detailed && (
            <>
              <th className="py-3 text-right font-medium">{copy.discount} %</th>
              <th className="py-3 text-right font-medium">{copy.vat} %</th>
            </>
          )}
          <th
            className={`pb-3 text-right font-medium ${detailed ? "pr-3 pt-3" : ""}`}
          >
            {copy.amount}
          </th>
        </tr>
      </thead>
      <tbody className="divide-y divide-slate-100">
        {lines.map((line) => (
          <tr key={line.id}>
            <td
              className={`${detailed ? "py-3" : "py-5"} pr-4 align-top ${detailed ? "pl-3" : ""}`}
            >
              <p className="break-words font-medium leading-5 text-slate-800">
                {line.description}
              </p>
              {line.detail && (
                <p className="mt-1 break-words text-[10px] leading-5 text-slate-400">
                  {line.detail}
                </p>
              )}
              {!detailed && Number(line.discount) > 0 && (
                <p className="mt-1 text-[10px] text-slate-400">
                  {copy.discount} {line.discount} %
                </p>
              )}
            </td>
            <td
              className={`${detailed ? "py-3" : "py-5"} text-right align-top tabular-nums text-slate-500`}
            >
              {format(line.quantity, Number.isInteger(line.quantity) ? 0 : 2)}
            </td>
            <td
              className={`${detailed ? "py-3" : "py-5"} text-right align-top tabular-nums text-slate-500`}
            >
              {format(line.unitPrice)}
            </td>
            {detailed && (
              <>
                <td
                  className={`${detailed ? "py-3" : "py-5"} text-right align-top text-slate-500`}
                >
                  {line.discount || 0} %
                </td>
                <td
                  className={`${detailed ? "py-3" : "py-5"} text-right align-top text-slate-500`}
                >
                  {line.vatRate} %
                </td>
              </>
            )}
            <td
              className={`${detailed ? "py-3" : "py-5"} text-right align-top font-medium tabular-nums text-slate-800 ${detailed ? "pr-3" : ""}`}
            >
              {format(line.netOre / 100)}
            </td>
          </tr>
        ))}
      </tbody>
    </table>
  );
  const totals = (highlight = false) => (
    <dl className="w-full space-y-3 text-xs">
      <div className="flex justify-between gap-5 text-slate-500">
        <dt>{copy.net}</dt>
        <dd className="tabular-nums">{money(netOre / 100)}</dd>
      </div>
      {[...new Set(lines.map((line) => line.vatRate))].map((rate) => (
        <div key={rate} className="flex justify-between gap-5 text-slate-500">
          <dt>
            {copy.vat} {rate} %
          </dt>
          <dd className="tabular-nums">
            {money(
              lines
                .filter((line) => line.vatRate === rate)
                .reduce((sum, line) => sum + line.vatOre, 0) / 100,
            )}
          </dd>
        </div>
      ))}
      <div
        className={`flex items-center justify-between gap-4 border-t border-slate-200 pt-4 ${highlight ? "text-blue-600" : "text-slate-900"}`}
      >
        <dt className="text-sm font-medium">{copy.gross}</dt>
        <dd className="whitespace-nowrap text-[25px] font-semibold tracking-tight tabular-nums">
          {money(grossOre / 100)}
        </dd>
      </div>
    </dl>
  );
  const paymentBox = () => (
    <div className="rounded-xl border border-slate-200 p-4">
      <h3 className="mb-4 text-[10px] font-semibold uppercase tracking-wider text-slate-500">
        {copy.details}
      </h3>
      <div className="flex gap-4">
        <dl className="min-w-0 flex-1 space-y-2.5 text-[10px]">
          {[
            [copy.bank, invoice.payment.bankAccount],
            [copy.kid, invoice.payment.kid],
            ["IBAN", invoice.payment.iban],
            ["SWIFT", invoice.payment.swift],
          ].map(([label, value]) => (
            <div key={label}>
              <dt className="text-slate-400">{label}</dt>
              <dd className="mt-1 break-words font-medium text-slate-700">
                {value}
              </dd>
            </div>
          ))}
        </dl>
        <div className="shrink-0 text-center">
          <svg
            aria-label={copy.qr}
            role="img"
            viewBox="0 0 25 25"
            className="size-[76px] rounded border border-slate-200 bg-white p-1.5"
          >
            {Array.from({ length: 21 * 21 }, (_, index) => {
              const x = index % 21,
                y = Math.floor(index / 21);
              const finder = (sx, sy) =>
                x >= sx &&
                x < sx + 7 &&
                y >= sy &&
                y < sy + 7 &&
                (x === sx ||
                  x === sx + 6 ||
                  y === sy ||
                  y === sy + 6 ||
                  (x >= sx + 2 && x <= sx + 4 && y >= sy + 2 && y <= sy + 4));
              return finder(0, 0) ||
                finder(14, 0) ||
                finder(0, 14) ||
                (((x > 7 && y > 7) || (x > 7 && x < 13) || (y > 7 && y < 13)) &&
                  (x * 17 + y * 13 + x * y) % 7 < 3) ? (
                <rect
                  key={index}
                  x={x + 2}
                  y={y + 2}
                  width="1"
                  height="1"
                  fill="#334155"
                />
              ) : null;
            })}
          </svg>
          <p className="mt-2 text-[8px] text-slate-400">{copy.qrHint}</p>
        </div>
      </div>
    </div>
  );
  return (
    <section className="font-sans text-slate-800">
      <div className="mb-6 flex flex-wrap items-start justify-between gap-4 print:hidden">
        <div>
          <div className="mb-2 flex flex-wrap items-center gap-3">
            <h1 className="text-[28px] font-semibold tracking-[-0.035em] text-slate-900">
              {ui.title}
            </h1>
            <span className="rounded-md border border-slate-200 bg-white px-2 py-0.5 text-[10px] text-slate-500">
              {ui.sample}
            </span>
          </div>
          <p className="max-w-xl text-xs leading-6 text-slate-500">
            {ui.subtitle}
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <label className="sr-only" htmlFor={`${uid}-language`}>
            {ui.language}
          </label>
          <select
            id={`${uid}-language`}
            value={pdfLanguage}
            onChange={(event) => setPdfLanguage(event.target.value)}
            className="rounded-lg border border-slate-200 bg-white px-3 py-2.5 text-xs text-slate-600 outline-none focus:ring-2 focus:ring-blue-200"
          >
            <option value="no">Norsk</option>
            <option value="en">English</option>
          </select>
          <button
            onClick={() =>
              onDownload
                ? onDownload(active, pdfLanguage, invoice)
                : onPrint ? onPrint() : window.print()
            }
            className="flex items-center gap-2 rounded-lg border border-slate-200 bg-white px-3 py-2.5 text-xs font-medium text-slate-600 hover:bg-slate-50 focus-visible:outline-blue-500"
          >
            {onDownload ? <Download size={15} /> : <Printer size={15} />}
            {onDownload ? ui.download : ui.print}
          </button>
        </div>
      </div>
      <div
        role="tablist"
        aria-label={ui.title}
        className="mb-6 grid gap-3 sm:grid-cols-3 print:hidden"
      >
        {templates.map((template) => (
          <button
            id={`${uid}-tab-${template.id}`}
            key={template.id}
            role="tab"
            aria-selected={active === template.id}
            aria-controls={`${uid}-panel`}
            onClick={() => select(template.id)}
            onKeyDown={(event) => {
              if (["ArrowLeft", "ArrowRight"].includes(event.key)) {
                event.preventDefault();
                const next =
                  ((active - 1 + (event.key === "ArrowRight" ? 1 : 2)) % 3) + 1;
                select(next);
                document.getElementById(`${uid}-tab-${next}`)?.focus();
              }
            }}
            className={`flex items-center gap-3 rounded-xl border p-4 text-left transition focus-visible:outline-blue-500 ${active === template.id ? "border-blue-300 bg-blue-50/60 ring-1 ring-blue-100" : "border-slate-200 bg-white hover:border-slate-300"}`}
          >
            <span
              className={`flex size-10 shrink-0 items-center justify-center rounded-lg ${active === template.id ? "bg-blue-600 text-white" : "bg-slate-100 text-slate-400"}`}
            >
              <LayoutTemplate size={18} strokeWidth={1.7} />
            </span>
            <span className="min-w-0 flex-1">
              <span
                className={`block text-xs font-medium ${active === template.id ? "text-blue-700" : "text-slate-700"}`}
              >
                {ui.template} {template.id} · {template.name}
              </span>
              <span className="mt-1.5 block text-[10px] leading-4 text-slate-400">
                {template.description}
              </span>
            </span>
            {active === template.id && (
              <Check size={15} className="shrink-0 text-blue-600" />
            )}
          </button>
        ))}
      </div>
      <div
        id={`${uid}-panel`}
        role="tabpanel"
        aria-labelledby={`${uid}-tab-${active}`}
        className="overflow-hidden rounded-xl border border-slate-200 bg-slate-100/70 print:overflow-visible print:rounded-none print:border-0 print:bg-white"
      >
        <div className="flex items-center justify-between border-b border-slate-200/70 px-5 py-3 text-[10px] text-slate-400 print:hidden">
          <span className="flex items-center gap-2">
            <FileText size={13} />
            {ui.preview}
          </span>
          <span>{ui.a4}</span>
        </div>
        <div ref={host} className="flex justify-center px-4 py-6 print:p-0">
          <div
            style={{ width: 794 * scale, height: paperHeight * scale }}
            className="invoice-paper-frame shrink-0"
          >
            <article
              id={`${uid}-print`}
              ref={paper}
              aria-label={`${copy.invoice} ${invoice.number}`}
              className="invoice-print-paper relative flex min-h-[1123px] flex-col bg-white p-10 shadow-md"
              style={{
                width: 794,
                transform: `scale(${scale})`,
                transformOrigin: "top left",
              }}
            >
              {active === 1 && (
                <>
                  <header className="grid grid-cols-[minmax(0,1fr)_250px] gap-12">
                    {companyBlock()}
                    <div>
                      <p className="mb-6 text-right text-[28px] font-semibold tracking-tight text-slate-900">
                        {copy.invoice}
                      </p>
                      {meta()}
                    </div>
                  </header>
                  <div className="mt-12">{customerBlock()}</div>
                  {table()}
                  <div className="ml-auto mt-7 w-[300px] border-t border-slate-100 pt-6">
                    {totals()}
                  </div>
                  <div className="mt-10 border-t border-slate-100 pt-5 text-[12px] leading-6 text-slate-500">
                    <p>
                      {copy.bank}:{" "}
                      <span className="font-medium text-slate-700">
                        {invoice.payment.bankAccount}
                      </span>
                      <span className="px-3 text-slate-300">·</span>
                      {copy.kid}:{" "}
                      <span className="font-medium text-slate-700">
                        {invoice.payment.kid}
                      </span>
                    </p>
                    <p className="mt-2">
                      {invoice.note && invoice !== exampleInvoice
                        ? invoice.note
                        : copy.note}
                    </p>
                  </div>
                </>
              )}
              {active === 2 && (
                <>
                  <header className="flex items-start justify-between gap-8">
                    {companyBlock()}
                    <div className="text-right">
                      <p className="text-[28px] font-semibold tracking-tight">
                        {copy.invoice}
                      </p>
                      <p className="mt-2 text-xs text-slate-400">
                        #{invoice.number}
                      </p>
                      <div className="mt-4">{statusBadge()}</div>
                    </div>
                  </header>
                  <div className="mt-8 grid grid-cols-2 gap-10">
                    <div className="pt-2">
                      {customerBlock()}
                      <p className="mt-6 text-[12px] text-slate-400">
                        {copy.date} · {date(invoice.date)}
                      </p>
                    </div>
                    <div className="rounded-xl border border-blue-100/70 bg-blue-50/60 p-6">
                      <p className="text-[12px] font-medium text-blue-600">
                        {copy.amountDue}
                      </p>
                      <p className="mt-3 whitespace-nowrap text-[32px] font-semibold tracking-tight tabular-nums text-slate-900">
                        {money(grossOre / 100)}
                      </p>
                      <div className="mt-6 border-t border-blue-100 pt-5">
                        <p className="text-[10px] text-slate-400">{copy.due}</p>
                        <p className="mt-2 text-base font-medium text-slate-800">
                          {date(invoice.dueDate)}
                        </p>
                      </div>
                    </div>
                  </div>
                  {table()}
                  <div className="ml-auto mt-7 w-[300px] border-t border-slate-100 pt-6">
                    {totals(true)}
                  </div>
                  <div className="mt-6 rounded-xl bg-slate-50 px-5 py-4 text-[12px] leading-6 text-slate-500">
                    <div className="flex justify-between gap-6">
                      <span>
                        {copy.bank}
                        <strong className="ml-3 font-medium text-slate-700">
                          {invoice.payment.bankAccount}
                        </strong>
                      </span>
                      <span>
                        {copy.kid}
                        <strong className="ml-3 font-medium text-slate-700">
                          {invoice.payment.kid}
                        </strong>
                      </span>
                    </div>
                    <p className="mt-3">
                      {invoice.note && invoice !== exampleInvoice
                        ? invoice.note
                        : copy.note}
                    </p>
                  </div>
                </>
              )}
              {active === 3 && (
                <>
                  <header className="border-b border-slate-200 pb-7">
                    {companyBlock(true)}
                  </header>
                  <div className="mt-8 flex items-center justify-between">
                    <h2 className="text-[25px] font-semibold tracking-tight">
                      {copy.invoice}{" "}
                      <span className="font-normal text-slate-400">
                        #{invoice.number}
                      </span>
                    </h2>
                    {statusBadge()}
                  </div>
                  <div className="mt-7 grid grid-cols-2 gap-12">
                    {customerBlock()}
                    <div className="pt-1">{meta()}</div>
                  </div>
                  {table(true)}
                  <div className="mt-7 grid grid-cols-[minmax(0,1fr)_280px] items-start gap-8">
                    {paymentBox()}
                    <div className="pt-2">{totals()}</div>
                  </div>
                  <p className="mt-8 text-[12px] leading-6 text-slate-500">
                    {invoice.note && invoice !== exampleInvoice
                      ? invoice.note
                      : copy.note}
                  </p>
                </>
              )}
              <footer className="mt-auto flex items-end justify-between gap-5 border-t border-slate-100 pt-5 text-[9px] text-slate-400">
                <div>
                  <p className="font-medium text-slate-500">
                    {invoice.company.name}
                  </p>
                  <p className="mt-1.5">
                    {copy.org} {invoice.company.orgNumber} ·{" "}
                    {invoice.company.email}
                  </p>
                </div>
                <p>
                  {copy.example} · {copy.page} 1
                </p>
              </footer>
            </article>
          </div>
        </div>
      </div>
      {onUseTemplate && (
        <div className="mt-5 flex justify-end print:hidden">
          <button
            onClick={() => onUseTemplate(active, pdfLanguage)}
            className="inline-flex items-center gap-2 rounded-lg bg-blue-600 px-4 py-2.5 text-xs font-medium text-white hover:bg-blue-700 focus-visible:outline-blue-500"
          >
            {ui.use}
            <ArrowRight size={14} />
          </button>
        </div>
      )}
      <style>{`@media print { html, body, #root, main {height:auto !important; overflow:visible !important;} body div {overflow:visible !important;} .invoice-print-paper tr {break-inside:avoid;} @page { size:A4; margin:0; } body * { visibility:hidden; } #${uid}-print, #${uid}-print * { visibility:visible; } #${uid}-print { position:absolute; left:0; top:0; width:210mm !important; min-height:297mm; transform:none !important; box-shadow:none; print-color-adjust:exact; } .invoice-paper-frame {width:210mm !important;height:auto !important;} }`}</style>
    </section>
  );
}
