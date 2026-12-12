import fs from "node:fs";
import assert from "node:assert/strict";
import { createInvoicePDF, invoiceTotals } from "../src/invoicePdf.js";
fs.mkdirSync("output/pdf",{recursive:true});
fs.mkdirSync("tmp/pdfs",{recursive:true});
const fonts = ["Regular", "Bold"].map((style) =>
  fs.readFileSync(`src/assets/LiberationSans-${style}.ttf`).toString("base64"),
);
const lines = [
  {
    description: "Rådgivning og regnskapsarbeid – tháng 10",
    quantity: 2,
    unitPrice: 4000,
    vatRate: 25,
  },
  {
    description: "Dokumentbehandling",
    quantity: 1,
    unitPrice: 250,
    vatRate: 15,
  },
  { description: "Tjeneste uten MVA", quantity: 1, unitPrice: 100, vatRate: 0 },
];
const result = invoiceTotals(lines);
const discountedLines = [{ description: "Rabattert rådgivning", quantity: 2, unitPrice: 1000, discountPercent: 12.34, vatRate: 25 }];
assert.deepEqual(invoiceTotals(discountedLines).lines.map(({netOre,vatOre,grossOre})=>[netOre,vatOre,grossOre]), [[175320,43830,219150]]);
assert.equal(invoiceTotals([{quantity: 0.5, unitPrice: 0.01, discountPercent: 10, vatRate: 0}]).netOre,0);
assert.equal(invoiceTotals([{quantity: 1, unitPrice: 0.15, discountPercent: 70, vatRate: 0}]).netOre,5);
assert.equal(result.netOre, 835000);
assert.equal(result.vatOre, 203750);
assert.equal(result.grossOre, 1038750);
assert.equal(
  invoiceTotals([{ quantity: 3, unitPrice: 0.1, vatRate: 25 }]).grossOre,
  38,
);
const invoice = {
  company: {
    name: "Eksempelbedrift AS",
    orgNumber: "123 456 789",
    address: "Eksempelveien 12, 0150 Oslo",
    email: "post@example.invalid",
    bankAccount: "1234 56 78903",
    vatRegistered: true,
  },
  customer: {
    name: "Kundeeksempel AS",
    address: "Kundegata 8, 5003 Bergen",
    orgNumber: "987 654 321",
    email: "kunde@example.invalid",
  },
  date: "2026-10-23",
  dueDate: "2026-11-06",
  reference: "Prosjekt 2026-041",
  currency: "NOK",
  lines,
  note: "Takk for oppdraget. Vennligst oppgi fakturanummer ved betaling.",
  draft: true,
};
for (const language of ["no", "en"]) for(const template of [1,2,3]) {
  const doc = createInvoicePDF({ ...invoice, language,template }, fonts);
  const path =
    language === "no"
      ? `output/pdf/Faktura-utkast-${template}.pdf`
      : `tmp/pdfs/invoice-english-${template}.pdf`;
  fs.writeFileSync(path, new Uint8Array(doc.output("arraybuffer")));
  assert.equal(doc.getNumberOfPages(), 1, `${language} template ${template}`);
  const discounted=createInvoicePDF({...invoice,lines:discountedLines,language,template},fonts);
  fs.writeFileSync(`tmp/pdfs/discount-${language}-${template}.pdf`,new Uint8Array(discounted.output('arraybuffer')));
  assert.equal(discounted.getNumberOfPages(),1);
}
for(const discountPercent of [-1,100.01,0.001,NaN]) assert.throws(()=>createInvoicePDF({...invoice,lines:[{...discountedLines[0],discountPercent}]},fonts));
const longLines = Array.from({ length: 70 }, (_, i) => ({
  ...lines[i % 3],
  description: `${i + 1}. Lang beskrivelse med norske tegn: ÆØÅ æøå. Công ty kế toán Việt Nam. Gjennomgang og dokumentasjon av kjøp og salg.`,
}));
const testImage='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgYGAAAAAEAAH2FzhVAAAAAElFTkSuQmCC';
for(const template of [1,2,3]){
  const withQR=createInvoicePDF({...invoice,language:'no',template,paymentQRCodeDataURL:testImage},fonts);
  assert.match(withQR.output(),/\/Subtype \/Image/);
  assert.doesNotMatch(createInvoicePDF({...invoice,template},fonts).output(),/\/Subtype \/Image/);
  fs.writeFileSync(`tmp/pdfs/invoice-qr-${template}.pdf`,new Uint8Array(withQR.output('arraybuffer')));
}
assert.throws(()=>createInvoicePDF({...invoice,paymentQRCodeDataURL:'https://example.invalid/qr.png'},fonts));
const longDoc = createInvoicePDF(
  { ...invoice, language: "en", lines: longLines, note: "Note ".repeat(500) },
  fonts,
);
fs.writeFileSync(
  "tmp/pdfs/invoice-pagination.pdf",
  new Uint8Array(longDoc.output("arraybuffer")),
);
assert.ok(longDoc.getNumberOfPages() > 2);
assert.throws(() =>
  createInvoicePDF(
    {
      ...invoice,
      lines: [
        { description: "Invalid", quantity: 1, unitPrice: -1, vatRate: 25 },
      ],
    },
    fonts,
  ),
);
console.log(
  JSON.stringify({
    totals: result.grossOre / 100,
    standardPages: 1,templates:[1,2,3],
    longPages: longDoc.getNumberOfPages(),
    languages: ["no", "en"],
    negativeRejected: true,
  }),
);
