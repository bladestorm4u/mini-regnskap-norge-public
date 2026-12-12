import {invoiceTotals} from './invoicePdf.js';

export function invoiceEmailTemplate(invoice) {
  const english = invoice.language === 'en';
  const locale = english ? 'en-GB' : 'nb-NO';
  const amount = new Intl.NumberFormat(locale, {style:'currency',currency:invoice.currency || 'NOK'}).format(invoiceTotals(invoice.lines).grossOre / 100);
  const due = new Intl.DateTimeFormat(locale,{day:'numeric',month:'long',year:'numeric'}).format(new Date(`${invoice.dueDate}T12:00:00`));
  const seller = invoice.company.name;
  const customer = invoice.customer.name;
  const bank = invoice.company.bankAccount;
  return {
    recipient: invoice.customer.email || '',
    subject: english ? `Invoice ${invoice.number} from ${seller}` : `Faktura ${invoice.number} fra ${seller}`,
    body: english
      ? `Hello${customer ? ` ${customer}` : ''},\n\nPlease find attached invoice ${invoice.number} from ${seller}.\n\nInvoice total: ${amount}\n${invoice.paid ? 'Payment has been received. Thank you.' : `Due date: ${due}${bank ? `\nBank account: ${bank}` : ''}\nPayment reference: ${invoice.number}`}\n\nIf you have any questions, please contact us.\n\nKind regards,\n${seller}${invoice.company.email ? `\n${invoice.company.email}` : ''}`
      : `Hei${customer ? ` ${customer}` : ''},\n\nVedlagt finner du faktura ${invoice.number} fra ${seller}.\n\nFakturabeløp: ${amount}\n${invoice.paid ? 'Betalingen er mottatt. Takk!' : `Forfallsdato: ${due}${bank ? `\nKontonummer: ${bank}` : ''}\nOppgi fakturanummer ${invoice.number} ved betaling.`}\n\nTa gjerne kontakt dersom du har spørsmål.\n\nMed vennlig hilsen\n${seller}${invoice.company.email ? `\n${invoice.company.email}` : ''}`,
  };
}
