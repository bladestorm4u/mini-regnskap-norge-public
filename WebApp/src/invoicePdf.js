import { jsPDF } from "jspdf";

export const roundOre = (value) =>
  Math.round((Number(value) + Number.EPSILON) * 100);
// Calculate from decimal inputs and round once, after the line discount.
// Integer fractions avoid floating-point drift at half-øre boundaries.
function decimalFraction(value) {
  const number = Number(value || 0);
  if (!Number.isFinite(number) || number < 0) throw new Error("Invalid decimal");
  const [mantissa, exponent = "0"] = String(number).toLowerCase().split("e");
  const [whole, fraction = ""] = mantissa.split(".");
  const scale = fraction.length - Number(exponent);
  return scale < 0
    ? [BigInt(whole + fraction) * 10n ** BigInt(-scale), 1n]
    : [BigInt(whole + fraction), 10n ** BigInt(scale)];
}
function discountedNetOre(line) {
  try {
    const discount = Number(line.discountPercent ?? 0);
    const basisPoints = Math.round(discount * 100);
    if (discount < 0 || discount > 100 || Math.abs(discount * 100 - basisPoints) > 1e-8) return NaN;
    const [quantity, qScale] = decimalFraction(line.quantity);
    const [price, pScale] = decimalFraction(line.unitPrice);
    const numerator = quantity * price * 100n * BigInt(10000 - basisPoints);
    const denominator = qScale * pScale * 10000n;
    const result = Number((numerator * 2n + denominator) / (denominator * 2n));
    return Number.isSafeInteger(result) ? result : NaN;
  } catch { return NaN; }
}
export function invoiceTotals(lines) {
  const calculated = lines.map((line) => {
    const netOre = discountedNetOre(line);
    const vatOre = Math.round((netOre * Number(line.vatRate || 0)) / 100);
    return { ...line, netOre, vatOre, grossOre: netOre + vatOre };
  });
  return {
    lines: calculated,
    netOre: calculated.reduce((sum, line) => sum + line.netOre, 0),
    vatOre: calculated.reduce((sum, line) => sum + line.vatOre, 0),
    grossOre: calculated.reduce((sum, line) => sum + line.grossOre, 0),
  };
}
let fontPromise;
export function loadInvoiceFonts() {
  if (!fontPromise)
    fontPromise = Promise.all(
      [
        new URL("./assets/LiberationSans-Regular.ttf", import.meta.url),
        new URL("./assets/LiberationSans-Bold.ttf", import.meta.url),
      ].map(async (url) => {
        const response = await fetch(url);
        if (!response.ok)
          throw new Error("Không tải được font PDF. Vui lòng thử lại.");
        const bytes = new Uint8Array(await response.arrayBuffer());
        let binary = "";
        for (let index = 0; index < bytes.length; index += 8192)
          binary += String.fromCharCode(...bytes.subarray(index, index + 8192));
        return btoa(binary);
      }),
    ).catch((error) => {
      fontPromise = undefined;
      throw error;
    });
  return fontPromise;
}

export async function loadInvoicePaymentQR(invoice) {
  if (invoice.paymentQRCodeDataURL || !invoice.paymentQRCode?.name) return invoice;
  const qr=invoice.paymentQRCode;
  const blob=qr.file || await fetch(qr.url).then(response=>{
    if(!response.ok)throw new Error('QR-bildet kunne ikke åpnes.');
    return response.blob();
  });
  if(!['image/png','image/jpeg'].includes(blob.type)||blob.size>2*1024*1024)
    throw new Error('Velg QR-bildet som PNG eller JPEG, maks. 2 MB.');
  const data=await new Promise((resolve,reject)=>{
    const reader=new FileReader();reader.onload=()=>resolve(reader.result);reader.onerror=()=>reject(reader.error);reader.readAsDataURL(blob);
  });
  return {...invoice,paymentQRCodeDataURL:data};
}

// Pure document renderer. No posting, numbering, network requests, or storage mutations.
export function createInvoicePDF(invoice, fonts) {
  const english = invoice.language === "en";
  const L = english
    ? {
        invoice: "INVOICE",
        invoiceTitle: "Invoice",
        draft: "DRAFT",
        draftTitle: "Invoice - draft",
        draftMark: "DRAFT - NOT ISSUED",
        draftSubject: "Draft - not issued",
        issuedSubject: "Invoice",
        number: "No.",
        org: "Org. no.",
        vat: "VAT",
        billTo: "BILL TO",
        date: "Invoice date",
        due: "Due date",
        reference: "Your reference",
        description: "Description",
        quantity: "Qty",
        unitPrice: "Unit price",
        amount: "Amount",
        subtotal: "Subtotal excl. VAT",
        none: "No VAT",
        total: "Amount due",
        payment: "PAYMENT INFORMATION",
        account: "Bank account",
      }
    : {
        invoice: "FAKTURA",
        invoiceTitle: "Faktura",
        draft: "UTKAST",
        draftTitle: "Faktura - utkast",
        draftMark: "UTKAST - IKKE UTSTEDT",
        draftSubject: "Utkast - ikke utstedt",
        issuedSubject: "Faktura",
        number: "Nr.",
        org: "Org.nr.",
        vat: "MVA",
        billTo: "FAKTURERES TIL",
        date: "Fakturadato",
        due: "Forfallsdato",
        reference: "Deres referanse",
        description: "Beskrivelse",
        quantity: "Antall",
        unitPrice: "Enhetspris",
        amount: "Beløp",
        subtotal: "Sum eks. MVA",
        none: "Ingen MVA",
        total: "Å betale",
        payment: "BETALINGSINFORMASJON",
        account: "Kontonummer",
      };
  if (
    !invoice.lines?.length ||
    invoice.lines.some(
      (line) =>
        !String(line.description).trim() ||
        Number(line.quantity) <= 0 ||
        !Number.isFinite(Number(line.unitPrice)) ||
        Number(line.unitPrice) < 0 ||
        !Number.isFinite(discountedNetOre(line)) ||
        ![0, 12, 15, 25].includes(Number(line.vatRate)),
    )
  )
    throw new Error("Invalid invoice lines");
  const totals = invoiceTotals(invoice.lines);
  if (!Number.isSafeInteger(totals.grossOre) || totals.grossOre <= 0)
    throw new Error("Invalid invoice total");
  const doc = new jsPDF({
    unit: "mm",
    format: "a4",
    compress: true,
    putOnlyUsedFonts: true,
  });
  doc.addFileToVFS("LiberationSans-Regular.ttf", fonts[0]);
  doc.addFileToVFS("LiberationSans-Bold.ttf", fonts[1]);
  doc.addFont("LiberationSans-Regular.ttf", "InvoiceSans", "normal");
  doc.addFont("LiberationSans-Bold.ttf", "InvoiceSans", "bold");
  const colors = {
    ink: [15, 23, 42],
    muted: [100, 116, 139],
    blue: [37, 99, 235],
    pale: [239, 246, 255],
    border: [226, 232, 240],
    slate: [248, 250, 252],
  };
  const money = (ore) =>
    new Intl.NumberFormat(english ? "en-GB" : "nb-NO", {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2,
    })
      .format(ore / 100)
      .replace(/\u00a0|\u202f/g, " ");
  const date = (value) =>
    new Intl.DateTimeFormat(english ? "en-GB" : "nb-NO", {
      day: "2-digit",
      month: "2-digit",
      year: "numeric",
    }).format(new Date(`${value}T12:00:00`));
  const text = (
    value,
    x,
    y,
    size = 10,
    color = "ink",
    bold = false,
    options = {},
  ) => {
    doc.setFont("InvoiceSans", bold ? "bold" : "normal");
    doc.setFontSize(size);
    doc.setTextColor(...colors[color]);
    doc.text(
      Array.isArray(value) ? value.map(String) : String(value ?? ""),
      x,
      y,
      options,
    );
  };
  const wrap = (value, width, size = 10, bold = false) => {
    doc.setFont("InvoiceSans", bold ? "bold" : "normal");
    doc.setFontSize(size);
    return doc.splitTextToSize(String(value ?? ""), width);
  };
  const line = (y) => {
    doc.setDrawColor(...colors.border);
    doc.setLineWidth(0.25);
    doc.line(20, y, 190, y);
  };
  const box = (x, y, w, h, color = "slate") => {
    doc.setFillColor(...colors[color]);
    doc.roundedRect(x, y, w, h, 3, 3, "F");
  };
  const title = invoice.number
    ? `${L.invoiceTitle} ${invoice.number}`
    : L.draftTitle;
  const footer = () => {
    line(274);
    text(invoice.company.name, 20, 281, 8, "muted", true);
    const companyMeta = [
      invoice.company.orgNumber &&
        `${L.org} ${invoice.company.orgNumber}${invoice.company.vatRegistered ? ` ${L.vat}` : ""}`,
      invoice.company.email,
    ]
      .filter(Boolean)
      .join("  |  ");
    text(wrap(companyMeta, 140, 7), 20, 286, 7, "muted");
    text(`${doc.getNumberOfPages()}`, 190, 283, 8, "muted", false, {
      align: "right",
    });
    if (invoice.draft)
      text(L.draftMark, 105, 266, 8, "blue", true, {
        align: "center",
      });
  };
  const layout=Number(invoice.template ?? 1);
  if(![1,2,3].includes(layout))throw new Error('Invalid invoice template');
  const initials=invoice.company.name.split(/\s+/).filter(Boolean).slice(0,2).map(w=>w[0]).join('').toUpperCase();
  const address=party=>[party.address,[party.postalCode,party.city].filter(Boolean).join(' ')].filter(Boolean).join(', ');
  const companyBlock=(center=false)=>{
    if(center){box(57,18,10,10,'blue');text(initials,62,25,9,'pale',true,{align:'center'});text(wrap(invoice.company.name,118,15,true),74,25,15,'ink',true);
      let cy=36;for(const value of [address(invoice.company),`${L.org} ${invoice.company.orgNumber}${invoice.company.vatRegistered?` ${L.vat}`:''}`,invoice.company.email].filter(Boolean)){const parts=wrap(value,160,8.5);text(parts,105,cy,8.5,'muted',false,{align:'center'});cy+=parts.length*4+2;}return cy;}
    box(20,19,11,11,'blue');text(initials,25.5,26.5,9,'pale',true,{align:'center'});
    const names=wrap(invoice.company.name,81,15,true);text(names,35,26,15,'ink',true);
    let cy=Math.max(39,26+(names.length-1)*6+9);
    for(const value of [address(invoice.company),`${L.org} ${invoice.company.orgNumber}${invoice.company.vatRegistered?` ${L.vat}`:''}`,invoice.company.email].filter(Boolean)){const parts=wrap(value,93,8.5);text(parts,20,cy,8.5,'muted');cy+=parts.length*4+2;}return cy;
  };
  const customerBlock=(top)=>{text(L.billTo,20,top,8,'muted',true);const names=wrap(invoice.customer.name,85,12,true);text(names,20,top+9,12,'ink',true);let cy=top+9+names.length*5+3;for(const value of [address(invoice.customer),invoice.customer.orgNumber&&`${L.org} ${invoice.customer.orgNumber}`,invoice.customer.email].filter(Boolean)){const parts=wrap(value,85,9);text(parts,20,cy,9,'muted');cy+=parts.length*4+2;}return cy;};
  const meta=(top)=>{let cy=top;for(const[label,value]of[[L.number,invoice.number??L.draft],[L.date,date(invoice.date)],[L.due,date(invoice.dueDate)],[L.reference,invoice.reference||'-']]){text(label,122,cy,8,'muted');const parts=wrap(value,40,9);text(parts,190,cy,9,'ink',false,{align:'right'});cy+=Math.max(8,parts.length*4+3);}return cy;};
  let y;
  const detailed=layout===3;
  const cols=detailed?{qty:101,price:125,discount:144,vat:162,total:188}:{qty:119,price:151,total:188};
  const tableHead=()=>{
    if(detailed)box(20,y,170,10);else line(y+9);
    text(L.description,23,y+6.5,8,'muted',true);
    text(L.quantity,cols.qty,y+6.5,8,'muted',true,{align:'right'});
    text(L.unitPrice,cols.price,y+6.5,8,'muted',true,{align:'right'});
    if(detailed){text(english?'Disc. %':'Rab. %',cols.discount,y+6.5,8,'muted',true,{align:'right'});text(`${L.vat} %`,cols.vat,y+6.5,8,'muted',true,{align:'right'});}
    text(L.amount,cols.total,y+6.5,8,'muted',true,{align:'right'});y+=14;
  };
  const newPage=(includeTable=true)=>{footer();doc.addPage();text(title,20,25,15,'ink',true);text(invoice.company.name,190,25,9,'muted',false,{align:'right'});y=38;if(includeTable)tableHead();};
  const ensure=(height,includeTable=true)=>{if(y+height>260)newPage(includeTable);};
  if(layout===3){const companyY=companyBlock(true);line(companyY+2);text(L.invoice,20,companyY+15,20,'ink',true);text(invoice.number?`#${invoice.number}`:L.draft,190,companyY+15,11,'blue',true,{align:'right'});const infoY=companyY+29;y=Math.max(customerBlock(infoY),meta(infoY))+12;}
  else {
    const companyY=companyBlock();text(L.invoice,190,27,24,'ink',true,{align:'right'});
    if(layout===1){const metaBottom=meta(40);y=customerBlock(Math.max(companyY+9,metaBottom))+10;}
    else {text(invoice.number?`#${invoice.number}`:L.draft,190,37,10,'muted',false,{align:'right'});box(161,43,29,8,invoice.paid?'pale':'slate');text(invoice.draft?L.draft:invoice.paid?(english?'Paid':'Betalt'):(english?'Pending':'Ubetalt'),175.5,48.3,8,'blue',true,{align:'center'});
      const infoY=Math.max(64,companyY+8);const bottom=customerBlock(infoY);box(118,infoY-4,72,44,'pale');text(`${L.total} (${invoice.currency})`,124,infoY+3,9,'blue',true);text(money(totals.grossOre),124,infoY+15,20,'ink',true);text(L.due,124,infoY+25,8,'muted');text(date(invoice.dueDate),124,infoY+33,12,'ink',true);text(`${L.date} · ${date(invoice.date)}`,20,bottom+5,8,'muted');y=Math.max(bottom+14,infoY+52);
    }
  }
  tableHead();
  for (const row of totals.lines) {
    const discount = new Intl.NumberFormat(english ? 'en-GB' : 'nb-NO', { maximumFractionDigits: 2 }).format(Number(row.discountPercent || 0));
    const label = !detailed && Number(row.discountPercent || 0) > 0 ? `${row.description}\n${english ? 'Discount' : 'Rabatt'} ${discount} %` : row.description;
    const descriptions = wrap(label, detailed ? 64 : 83, 9.5);
    const height = Math.max(14, descriptions.length * 4 + 6);
    if (height > 190) throw new Error(english ? 'Split this long item into several lines.' : 'Del den lange beskrivelsen over flere linjer.');
    ensure(height);
    text(descriptions, 23, y, 9.5);
    text(String(row.quantity), cols.qty, y, 9, 'ink', false, { align: 'right' });
    text(money(roundOre(row.unitPrice)), cols.price, y, 9, 'muted', false, { align: 'right' });
    if (detailed) {
      text(`${discount} %`, cols.discount, y, 8.5, 'muted', false, { align: 'right' });
      text(`${row.vatRate || 0} %`, cols.vat, y, 8.5, 'muted', false, { align: 'right' });
    }
    text(money(row.netOre), cols.total, y, 9, 'ink', true, { align: 'right' });
    y += height;
    line(y - 5);
  }
  const rates=[...new Set(totals.lines.map(row=>Number(row.vatRate)))].sort((a,b)=>b-a);
  ensure(35+rates.length*8);y+=3;const summaryY=y;
  text(L.subtotal,121,y,9,'muted');text(money(totals.netOre),188,y,10,'ink',false,{align:'right'});y+=9;
  for(const rate of rates){const vat=totals.lines.filter(row=>Number(row.vatRate)===rate).reduce((sum,row)=>sum+row.vatOre,0);text(rate?`${L.vat} ${rate} %`:L.none,121,y,9,'muted');text(money(vat),188,y,9,'ink',false,{align:'right'});y+=7;}
  doc.setDrawColor(...colors.border);doc.line(121,y-2,190,y-2);y+=6;text(`${L.total} (${invoice.currency})`,121,y,9,layout===2?'blue':'ink',true);text(money(totals.grossOre),188,y+10,18,layout===2?'blue':'ink',true,{align:'right'});y+=18;
  const payment=invoice.payment||{};
  const details=[[L.account,payment.bankAccount||invoice.company.bankAccount],['KID',payment.kid],['IBAN',payment.iban||invoice.company.iban],['SWIFT',payment.swift||invoice.company.swift]].filter(([,v])=>v);
  if(layout===3){box(20,summaryY-4,91,Math.max(42,details.length*11+14));text(L.payment,25,summaryY+3,8,'muted',true);let py=summaryY+12;for(const[label,value]of details){text(label,25,py,8,'muted');text(wrap(value,56,9),106,py,9,'ink',false,{align:'right'});py+=11;}y=Math.max(y,py+8);}
  else {ensure(20);if(layout===2)box(20,y-2,170,17);text(`${L.account}: ${invoice.company.bankAccount||'-'}`,layout===2?25:20,y+4,9,'muted');if(payment.kid)text(`KID: ${payment.kid}`,185,y+4,9,'muted',false,{align:'right'});y+=19;}
  let noteRendered=false;
  if(invoice.paymentQRCodeDataURL){
    if(!/^data:image\/(png|jpeg);base64,/.test(invoice.paymentQRCodeDataURL))throw new Error('Invalid QR image');
    const noteParts=invoice.note?wrap(invoice.note,105,9):[];
    const inlineNote=noteParts.length<=30;
    const blockHeight=inlineNote?Math.max(48,34+noteParts.length*4.5):48;
    ensure(blockHeight,false);
    const image=doc.getImageProperties(invoice.paymentQRCodeDataURL);
    if(!image.width||!image.height||image.width>4096||image.height>4096)throw new Error('Invalid QR image dimensions');
    const width=Math.min(36,36*image.width/image.height),height=Math.min(36,36*image.height/image.width);
    // Preserve provider artwork and its quiet zone. Never synthesize a payment payload.
    doc.setFillColor(255,255,255);doc.rect(20,y,44,44,'F');
    doc.addImage(invoice.paymentQRCodeDataURL,image.fileType,24+(36-width)/2,y+4+(36-height)/2,width,height);
    text(english?'Scan to pay':'Skann for å betale',70,y+13,10,'ink',true);
    const hint=english?'Check the recipient and amount in the payment app.':'Kontroller mottaker og beløp i betalingsappen.';
    text(wrap(hint,105,9),70,y+22,9,'muted');
    if(inlineNote&&noteParts.length){text(noteParts,70,y+34,9,'muted');noteRendered=true;}
    y+=blockHeight;
  }
  if(invoice.note&&!noteRendered){for(const part of wrap(invoice.note,166,9)){ensure(5,false);text(part,22,y,9,'muted');y+=4.5;}}
  footer();
  doc.setProperties({
    title,
    subject: invoice.draft ? L.draftSubject : L.issuedSubject,
    author: invoice.company.name,
    creator: "Mini Regnskap",
  });
  return doc;
}
