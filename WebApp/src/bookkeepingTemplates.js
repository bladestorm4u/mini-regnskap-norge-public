/**
 * Mini Regnskap - Smart Bookkeeping Templates (Fri postering maler)
 * Complete implementation supporting ENK and AS with Norwegian accounting rules.
 */

export const TEMPLATE_GROUPS = [
  {
    id: 'eier',
    label: {
      no: 'Eier og privat / aksjonær',
      en: 'Owner & equity / shareholder',
      vi: 'Chủ sở hữu & cá nhân / cổ đông',
    },
  },
  {
    id: 'skatt',
    label: {
      no: 'Skatt',
      en: 'Tax',
      vi: 'Thuế',
    },
  },
  {
    id: 'bank',
    label: {
      no: 'Bank og kontanter',
      en: 'Bank and cash',
      vi: 'Ngân hàng và tiền mặt',
    },
  },
  {
    id: 'varelager',
    label: {
      no: 'Varelager og årsavslutning',
      en: 'Inventory & year-end',
      vi: 'Hàng tồn kho & kết chuyển cuối năm',
    },
  },
  {
    id: 'avskrivning',
    label: {
      no: 'Avskrivning og anleggsmidler',
      en: 'Depreciation & fixed assets',
      vi: 'Khấu hao & tài sản cố định',
    },
  },
];

export const BOOKKEEPING_TEMPLATES = [
  // --- Group A: Eier og privat (ENK only) ---
  {
    id: 'enk-privatuttak',
    category: 'owner',
    group: 'eier',
    companyTypes: ['ENK'],
    kind: 'SIMPLE_AUTO',
    debitAccount: '2060',
    debitFallback: ['2060'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Privatuttak (egenuttak)',
      en: 'Owner withdrawal',
      vi: 'Rút vốn cá nhân (ENK)',
    },
    defaultText: {
      no: 'Privatuttak',
      en: 'Owner withdrawal',
      vi: 'Rút vốn cá nhân',
    },
    description: {
      no: 'Overføring av penger fra bedriftskonto til privat konto (ENK). Ikke fradragsberettiget driftskostnad.',
      en: 'Transfer from business account to private account (ENK). Non-deductible expense.',
      vi: 'Chuyển tiền từ tài khoản kinh doanh sang tài khoản cá nhân (ENK).',
    },
    synonyms: ['egenuttak', 'privat', 'uttak', 'lønn enk', '2060', 'overføring til privat', 'privatkonto'],
    notice: null,
    additionalRequirements: [],
  },
  {
    id: 'enk-innskudd-eier',
    category: 'owner',
    group: 'eier',
    companyTypes: ['ENK'],
    kind: 'SIMPLE_AUTO',
    debitAccount: 'BANK',
    debitFallback: [],
    creditAccount: '2055',
    creditFallback: ['2055', '2050'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Innskudd fra eier',
      en: 'Owner contribution',
      vi: 'Chủ sở hữu góp vốn (ENK)',
    },
    defaultText: {
      no: 'Innskudd fra eier',
      en: 'Owner contribution',
      vi: 'Chủ sở hữu góp vốn',
    },
    description: {
      no: 'Privat innskudd av egne penger til foretakets bankkonto (ENK). Øker egenkapitalen.',
      en: 'Private deposit into business bank account (ENK). Increases equity.',
      vi: 'Chủ sở hữu nộp tiền túi vào tài khoản kinh doanh (ENK).',
    },
    synonyms: ['egenkapital', 'innskudd', 'privat innskudd', '2055', 'kapitaltilførsel'],
    notice: null,
    additionalRequirements: [],
  },
  {
    id: 'enk-forskuddsskatt',
    category: 'tax',
    group: 'skatt',
    companyTypes: ['ENK'],
    kind: 'SIMPLE_AUTO',
    debitAccount: '2070',
    debitFallback: ['2070'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Forskuddsskatt ENK',
      en: 'Advance tax (ENK)',
      vi: 'Thuế tạm nộp cá nhân ENK',
    },
    defaultText: {
      no: 'Forskuddsskatt ENK',
      en: 'Advance tax ENK',
      vi: 'Thuế tạm nộp ENK',
    },
    description: {
      no: 'Betaling av forskuddsskatt til Skatteetaten for innehaver. Føres mot egenkapitalen (2070), ikke som driftskostnad.',
      en: 'Advance tax payment to Tax Administration for sole proprietor. Booked to equity, not business expense.',
      vi: 'Nộp thuế tạm nộp cá nhân cho cơ quan thuế. Ghi giảm vốn chủ sở hữu.',
    },
    synonyms: ['skatt', 'forskuddsskatt', 'skatteetaten', '2070', 'restskatt', 'skatteoppgjør'],
    notice: {
      no: 'Forskuddsskatt for ENK er en privat skatt og føres mot egenkapitalen (2070), ikke som driftskostnad.',
      en: 'Advance tax for ENK is a private tax and booked to equity (2070), not as an operating expense.',
      vi: 'Thuế tạm nộp cho ENK là thuế cá nhân, ghi vào tài khoản vốn (2070).',
    },
    additionalRequirements: [],
  },
  {
    id: 'enk-privat-kjop-firmakort',
    category: 'owner',
    group: 'eier',
    companyTypes: ['ENK'],
    kind: 'SIMPLE_AUTO',
    debitAccount: '2060',
    debitFallback: ['2060'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Privat kjøp med firmakort',
      en: 'Private purchase with business card (ENK)',
      vi: 'Chi tiêu cá nhân bằng thẻ công ty (ENK)',
    },
    defaultText: {
      no: 'Privat kjøp med firmakort',
      en: 'Private purchase with business card',
      vi: 'Chi tiêu cá nhân bằng thẻ công ty',
    },
    description: {
      no: 'Privat kjøp betalt med bedriftens kort eller konto (ENK). Føres som privatuttak uten MVA-fradrag.',
      en: 'Private purchase paid with business card/account (ENK). Booked as owner withdrawal without VAT deduction.',
      vi: 'Chi tiêu cá nhân thanh toán bằng thẻ công ty (ENK). Không khấu trừ VAT.',
    },
    synonyms: ['firmakort', 'privat kort', 'kortkjøp privat', '2060', 'egenuttak'],
    notice: {
      no: 'Privat kjøp gir ikke skattefradrag eller inngående MVA for foretaket.',
      en: 'Private purchases do not qualify for tax deduction or input VAT.',
      vi: 'Chi tiêu cá nhân không được tính chi phí được trừ hay khấu trừ VAT.',
    },
    additionalRequirements: [],
  },
  {
    id: 'enk-privat-tilbakebetaling',
    category: 'owner',
    group: 'eier',
    companyTypes: ['ENK'],
    kind: 'SIMPLE_AUTO',
    debitAccount: 'BANK',
    debitFallback: [],
    creditAccount: '2055',
    creditFallback: ['2055', '2060'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Privat innbetaling tilbake til foretaket',
      en: 'Private repayment to business',
      vi: 'Chủ sở hữu hoàn trả tiền vào tài khoản (ENK)',
    },
    defaultText: {
      no: 'Privat innbetaling tilbake til foretaket',
      en: 'Private repayment to business',
      vi: 'Chủ sở hữu hoàn trả tiền vào tài khoản',
    },
    description: {
      no: 'Tilbakebetaling eller oppgjør fra innehaver for tidligere privatuttak eller feilaktig belastning.',
      en: 'Repayment from sole proprietor for prior withdrawal or private charge.',
      vi: 'Hoàn trả tiền từ chủ sở hữu cho các khoản đã rút trước đó.',
    },
    synonyms: ['tilbakebetaling', 'tilbakeføring', 'privat oppgjør', '2055', '2060'],
    notice: null,
    additionalRequirements: [],
  },

  // --- Group B: Eier og aksjonær (AS only) ---
  {
    id: 'as-forskuddsskatt',
    category: 'tax',
    group: 'skatt',
    companyTypes: ['AS'],
    kind: 'SIMPLE_AUTO',
    debitAccount: '2540',
    debitFallback: ['2540'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Forskuddsskatt AS',
      en: 'Advance corporate tax (AS)',
      vi: 'Thuế TNDN tạm nộp (AS)',
    },
    defaultText: {
      no: 'Forskuddsskatt AS',
      en: 'Advance corporate tax AS',
      vi: 'Thuế TNDN tạm nộp AS',
    },
    description: {
      no: 'Betaling av forskuddsskatt for aksjeselskap. Føres mot 2540 (Forskuddsskatt/betalbar skatt), ikke direkte mot 8300.',
      en: 'Advance corporate tax payment for AS. Booked against 2540 (Tax payable/advance tax), not directly to 8300.',
      vi: 'Nộp thuế TNDN tạm tính cho công ty cổ phần (AS). Ghi Nợ 2540, không ghi trực tiếp 8300.',
    },
    synonyms: ['selskapsskatt', 'forskuddsskatt as', 'skatt as', '2540', 'skatteetaten', 'termin skatt'],
    notice: {
      no: 'Forskuddsskatt for AS føres mot balansekonto 2540, ikke direkte som skattekostnad på 8300.',
      en: 'Advance tax for AS is booked against balance account 2540, not directly as tax expense on 8300.',
      vi: 'Thuế tạm nộp cho AS ghi vào tài khoản bảng cân đối 2540, không ghi vào chi phí 8300.',
    },
    additionalRequirements: [],
  },
  {
    id: 'as-laan-fra-eier',
    category: 'owner',
    group: 'eier',
    companyTypes: ['AS'],
    kind: 'SIMPLE_AUTO',
    debitAccount: 'BANK',
    debitFallback: [],
    creditAccount: '2915',
    creditFallback: ['2915'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Kortsiktig lån fra eier',
      en: 'Short-term loan from owner (AS)',
      vi: 'Vay ngắn hạn từ chủ sở hữu / cổ đông (AS)',
    },
    defaultText: {
      no: 'Kortsiktig lån fra eier',
      en: 'Short-term loan from owner',
      vi: 'Vay ngắn hạn từ chủ sở hữu',
    },
    description: {
      no: 'Eier eller aksjonær låner penger til selskapet. Registreres som kortsiktig gjeld på konto 2915.',
      en: 'Owner loans funds to company. Recorded as short-term liability on account 2915.',
      vi: 'Cổ đông cho công ty vay tiền. Ghi nhận nợ ngắn hạn tài khoản 2915.',
    },
    synonyms: ['eierlån', 'lån fra aksjonær', 'aksjonærlån inn', '2915', 'innskutt lån', 'mellomregning eier'],
    notice: null,
    additionalRequirements: [],
  },
  {
    id: 'as-tilbakebetaling-eierlaan',
    category: 'owner',
    group: 'eier',
    companyTypes: ['AS'],
    kind: 'CONDITIONAL_AUTO',
    debitAccount: '2915',
    debitFallback: ['2915'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Tilbakebetaling av kortsiktig eierlån',
      en: 'Repayment of owner loan (AS)',
      vi: 'Trả nợ vay ngắn hạn cho chủ sở hữu (AS)',
    },
    defaultText: {
      no: 'Tilbakebetaling av kortsiktig eierlån',
      en: 'Repayment of owner loan',
      vi: 'Trả nợ vay ngắn hạn cho chủ sở hữu',
    },
    description: {
      no: 'Selskapet tilbakebetaler lån til eier/aksjonær. Beløpet kan ikke overstige bokført gjeld.',
      en: 'Company repays loan to owner/shareholder. Repayment cannot exceed booked liability.',
      vi: 'Công ty trả lại nợ vay cho cổ đông. Số tiền không được vượt quá số dư nợ.',
    },
    synonyms: ['tilbakebetaling lån', 'nedbetaling eierlån', '2915', 'avdrag eierlån'],
    notice: {
      no: 'Tilbakebetaling kan ikke overstige selskapets verifiserte gjeld til eier (konto 2915). Kontroller saldo før utbetaling.',
      en: 'Repayment cannot exceed verified liability to owner (account 2915). Verify balance before disbursement.',
      vi: 'Số tiền trả không được vượt quá số dư nợ đã xác minh với chủ sở hữu (TK 2915).',
    },
    additionalRequirements: [],
  },
  {
    id: 'as-privat-firmakort-aksjonaer',
    category: 'owner',
    group: 'eier',
    companyTypes: ['AS'],
    kind: 'CONDITIONAL_AUTO',
    debitAccount: '1574',
    debitFallback: ['1574', '1570'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Privat kjøp med firmakort – aksjonær',
      en: 'Shareholder private expense with company card',
      vi: 'Cổ đông chi tiêu cá nhân bằng thẻ công ty (AS)',
    },
    defaultText: {
      no: 'Privat kjøp med firmakort – lån til aksjonær',
      en: 'Private charge – shareholder receivable',
      vi: 'Chi tiêu cá nhân – nợ cổ đông',
    },
    description: {
      no: 'Aksjonær har brukt selskapets kort privat. Føres som fordring på aksjonær (1574). Underlagt skatteregler for aksjonærlån (§ 10-11).',
      en: 'Shareholder used company card privately. Booked as receivable (1574). Governed by shareholder loan tax rules (§ 10-11).',
      vi: 'Cổ đông dùng thẻ công ty cho mục đích cá nhân. Ghi nhận khoản phải thu cổ đông (1574).',
    },
    synonyms: ['aksjonærlån', 'firmakort as', 'privat utlegg aksjonær', '1574', 'fordring aksjonær', 'lån til aksjonær'],
    notice: {
      no: 'Skatteetaten: Lån til personlig aksjonær kan skattlegges som utbytte etter skatteloven § 10-11. Unntak gjelder bl.a. kreditt under 100 000 kr innfridd innen 60 dager. Føring på 1574 gjør ikke transaksjonen automatisk skattefri. Krever dokumentasjon og skattemessig vurdering.',
      en: 'Norwegian Tax Admin: Loans to personal shareholders may be taxed as dividend under § 10-11. Exceptions include credit under 100,000 NOK repaid within 60 days. Booking to 1574 is not automatically tax-exempt.',
      vi: 'Cơ quan thuế Na Uy: Cho cổ đông cá nhân vay có thể bị đánh thuế như cổ tức theo điều 10-11. Cần xem xét điều kiện và có chứng từ.',
    },
    additionalRequirements: ['shareholder_identity'],
  },
  {
    id: 'as-aksjonaer-tilbakebetaling',
    category: 'owner',
    group: 'eier',
    companyTypes: ['AS'],
    kind: 'SIMPLE_AUTO',
    debitAccount: 'BANK',
    debitFallback: [],
    creditAccount: '1574',
    creditFallback: ['1574', '1570'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Aksjonær tilbakebetaler privat utlegg',
      en: 'Shareholder repays private charge',
      vi: 'Cổ đông hoàn trả khoản chi tiêu cá nhân (AS)',
    },
    defaultText: {
      no: 'Aksjonær tilbakebetaling av privat utlegg',
      en: 'Shareholder repayment of private charge',
      vi: 'Cổ đông hoàn trả khoản chi tiêu cá nhân',
    },
    description: {
      no: 'Aksjonær overfører penger til selskapet for å gjøre opp tidligere lån/privat kjøp på konto 1574.',
      en: 'Shareholder transfers money to settle prior receivable/charge on account 1574.',
      vi: 'Cổ đông nộp tiền vào công ty để bù đắp khoản chi tiêu cá nhân trước đó.',
    },
    synonyms: ['aksjonær oppgjør', 'innfri lån', '1574', 'tilbakebetaling aksjonærlån', 'innbetaling aksjonær'],
    notice: null,
    additionalRequirements: [],
  },

  // --- Group C: Bank og kontanter (ENK + AS) ---
  {
    id: 'bank-uttak-kontanter',
    category: 'bank',
    group: 'bank',
    companyTypes: ['ENK', 'AS'],
    kind: 'SIMPLE_AUTO',
    debitAccount: '1901',
    debitFallback: ['1901', '1900', '1905'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Uttak av kontanter fra bank',
      en: 'Cash withdrawal from bank',
      vi: 'Rút tiền mặt từ ngân hàng',
    },
    defaultText: {
      no: 'Uttak av kontanter fra bank',
      en: 'Cash withdrawal from bank',
      vi: 'Rút tiền mặt từ ngân hàng',
    },
    description: {
      no: 'Penger tatt ut fra bankkonto til fysisk kontantkasse (1901). Ingen ny kostnad eller inntekt.',
      en: 'Cash withdrawn from bank into physical cash register (1901). Not an expense or sale.',
      vi: 'Rút tiền gửi ngân hàng nhập quỹ tiền mặt (1901).',
    },
    synonyms: ['kontanter', 'uttak kontanter', 'kasse', '1901', '1900', 'minibank', 'vekslepenger'],
    notice: null,
    additionalRequirements: [],
  },
  {
    id: 'bank-innskudd-kontanter',
    category: 'bank',
    group: 'bank',
    companyTypes: ['ENK', 'AS'],
    kind: 'SIMPLE_AUTO',
    debitAccount: 'BANK',
    debitFallback: [],
    creditAccount: '1901',
    creditFallback: ['1901', '1900', '1905'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Innskudd av kontanter i bank',
      en: 'Cash deposit to bank',
      vi: 'Nộp tiền mặt vào ngân hàng',
    },
    defaultText: {
      no: 'Innskudd av kontanter i bank',
      en: 'Cash deposit to bank',
      vi: 'Nộp tiền mặt vào ngân hàng',
    },
    description: {
      no: 'Penger fra kontantkasse satt inn på bankkonto. Ingen ny inntekt eller salg.',
      en: 'Cash from till deposited into bank account. Not a new sale.',
      vi: 'Nộp tiền mặt từ quỹ vào tài khoản ngân hàng.',
    },
    synonyms: ['kontantinnskudd', 'nattsafe', 'kasseinnskudd', '1901', '1900', 'innskudd kontanter'],
    notice: null,
    additionalRequirements: [],
  },
  {
    id: 'bank-overforing-egne-kontoer',
    category: 'bank',
    group: 'bank',
    companyTypes: ['ENK', 'AS'],
    kind: 'CONDITIONAL_AUTO',
    debitAccount: 'BANK',
    debitFallback: [],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Overføring mellom egne bankkontoer',
      en: 'Transfer between own bank accounts',
      vi: 'Chuyển tiền giữa các tài khoản ngân hàng nội bộ',
    },
    defaultText: {
      no: 'Overføring mellom egne bankkontoer',
      en: 'Transfer between own bank accounts',
      vi: 'Chuyển tiền giữa các tài khoản ngân hàng',
    },
    description: {
      no: 'Intern overføring av midler mellom to av foretakets egne bankkontoer.',
      en: 'Internal transfer between two of the company’s own bank accounts.',
      vi: 'Chuyển tiền nội bộ giữa hai tài khoản ngân hàng của công ty.',
    },
    synonyms: ['internoverføring', 'kontooverføring', 'skattekonto', 'driftskonto', 'mellomregning bank'],
    notice: {
      no: 'Krever to ulike bankkontoer. Velg mottakerkonto (Debet) og avsenderkonto (Kredit). Samme konto kan ikke velges på begge sider.',
      en: 'Requires two distinct bank accounts. Select receiving account (Debit) and sending account (Credit). Cannot be identical.',
      vi: 'Cần hai tài khoản ngân hàng khác nhau. Không được chọn cùng một tài khoản cho cả hai bên.',
    },
    additionalRequirements: ['second_bank_account'],
  },
  {
    id: 'bank-gebyr',
    category: 'bank',
    group: 'bank',
    companyTypes: ['ENK', 'AS'],
    kind: 'SIMPLE_AUTO',
    debitAccount: '7770',
    debitFallback: ['7770'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Bank- og kortgebyr',
      en: 'Bank and card fee',
      vi: 'Phí ngân hàng và thẻ',
    },
    defaultText: {
      no: 'Bank- og kortgebyr',
      en: 'Bank and card fee',
      vi: 'Phí ngân hàng và thẻ',
    },
    description: {
      no: 'Månedlig konto- eller transaksjonsgebyr fra banken. Ordinære finansielle tjenester er unntatt MVA.',
      en: 'Account maintenance or transaction fees from bank. Exempt financial services.',
      vi: 'Phí duy trì tài khoản hoặc phí giao dịch ngân hàng (miễn thuế VAT).',
    },
    synonyms: ['gebyr', 'bankgebyr', 'kortgebyr', 'årsgebyr', '7770', 'transaksjonsgebyr'],
    notice: {
      no: 'Gjelder ordinære unntatte finansielle bankgebyrer. Tjenester med MVA (f.eks. terminalleie) må føres som Kjøp med bilag.',
      en: 'Applies to exempt financial fees. Services with VAT (e.g. terminal rental) must be posted via Purchases.',
      vi: 'Áp dụng cho phí dịch vụ tài chính miễn VAT. Dịch vụ có VAT cần ghi nhận qua Kjøp.',
    },
    additionalRequirements: [],
  },
  {
    id: 'bank-renteinntekt',
    category: 'bank',
    group: 'bank',
    companyTypes: ['ENK', 'AS'],
    kind: 'SIMPLE_AUTO',
    debitAccount: 'BANK',
    debitFallback: [],
    creditAccount: '8051',
    creditFallback: ['8051', '8050'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Renteinntekt bankinnskudd',
      en: 'Interest income bank deposit',
      vi: 'Lãi tiền gửi ngân hàng',
    },
    defaultText: {
      no: 'Renteinntekt bankinnskudd',
      en: 'Interest income bank deposit',
      vi: 'Lãi tiền gửi ngân hàng',
    },
    description: {
      no: 'Mottatte renter på bedriftens bankkonto fra årsoppgjør eller månedlig kreditering.',
      en: 'Interest earned on company bank account.',
      vi: 'Tiền lãi nhận được từ số dư tài khoản ngân hàng.',
    },
    synonyms: ['renter', 'renteinntekt', 'kredittrente', '8051', '8050', 'bankrente inn'],
    notice: null,
    additionalRequirements: [],
  },
  {
    id: 'bank-rentekostnad-laan',
    category: 'bank',
    group: 'bank',
    companyTypes: ['ENK', 'AS'],
    kind: 'SIMPLE_AUTO',
    debitAccount: '8151',
    debitFallback: ['8151', '8150'],
    creditAccount: 'BANK',
    creditFallback: [],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Betalte renter på banklån',
      en: 'Interest paid on bank loan',
      vi: 'Chi phí lãi vay ngân hàng',
    },
    defaultText: {
      no: 'Betalte renter på banklån',
      en: 'Interest paid on bank loan',
      vi: 'Chi phí lãi vay ngân hàng',
    },
    description: {
      no: 'Rentekostnad betalt på næringslån eller kassekreditt. Gjelder kun rentedelen, ikke avdrag.',
      en: 'Interest expense paid on business loan. Interest only, not principal.',
      vi: 'Lãi tiền vay ngân hàng. Chỉ gồm phần lãi, không gồm nợ gốc.',
    },
    synonyms: ['lånerente', 'rentekostnad', 'gjeldsrente', '8151', '8150', 'renter lån'],
    notice: {
      no: 'Gjelder kun renter. Avdrag på lånekapital må føres mot gjeldskonto (f.eks. 2240).',
      en: 'Interest only. Principal repayments must be booked to liability account (e.g. 2240).',
      vi: 'Chỉ áp dụng cho tiền lãi. Trả nợ gốc phải hạch toán vào tài khoản nợ phải trả (ví dụ TK 2240).',
    },
    additionalRequirements: [],
  },

  // --- Group D: Varelager / Varetelling ---
  {
    id: 'inventory-resale',
    category: 'inventory',
    group: 'varelager',
    companyTypes: ['ENK', 'AS'],
    kind: 'GUIDED_CALCULATION',
    debitAccount: '1461',
    debitFallback: ['1461', '1460'],
    creditAccount: '4390',
    creditFallback: ['4390', '4300'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Varelagerendring – Varer for videresalg',
      en: 'Inventory change – Trading goods',
      vi: 'Thay đổi hàng tồn kho – Hàng hóa bán lại',
    },
    defaultText: {
      no: 'Varelagerendring per 31.12 – varer for videresalg',
      en: 'Year-end inventory change – trading goods',
      vi: 'Thay đổi tồn kho 31.12 – hàng hóa bán lại',
    },
    description: {
      no: 'Justering av varelager for handelsvarer basert på fysisk varetelling ved årsslutt. Differanse beregnes automatisk mot bokført saldo.',
      en: 'Adjustment of merchandise inventory based on year-end physical count. Difference calculated against current book balance.',
      vi: 'Điều chỉnh hàng tồn kho dựa trên kiểm kê thực tế cuối năm.',
    },
    synonyms: ['varelager', 'varetelling', 'handelsvarer', 'beholdningsendring', '1461', '1460', '4390', 'årsavslutning', 'varebeholdning'],
    notice: {
      no: 'Varetellingsliste er lovpålagt dokumentasjon ved justering av varelager. Husk å legge ved tellingsliste som bilagsvedlegg.',
      en: 'Physical stocktaking list is legally required documentation. Please attach the stocktaking list as voucher documentation.',
      vi: 'Bảng kiểm kê kho là chứng từ bắt buộc theo luật. Vui lòng đính kèm biên bản kiểm kê.',
    },
    additionalRequirements: ['inventory_difference'],
    defaultDate: (year) => `${year || new Date().getFullYear()}-12-31`,
  },
  {
    id: 'inventory-raw-materials',
    category: 'inventory',
    group: 'varelager',
    companyTypes: ['ENK', 'AS'],
    kind: 'GUIDED_CALCULATION',
    debitAccount: '1401',
    debitFallback: ['1401', '1400'],
    creditAccount: '4090',
    creditFallback: ['4090', '4000'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Varelagerendring – Råvarer og materialer',
      en: 'Inventory change – Raw materials',
      vi: 'Thay đổi tồn kho – Nguyên vật liệu',
    },
    defaultText: {
      no: 'Varelagerendring per 31.12 – råvarer og materialer',
      en: 'Year-end inventory change – raw materials',
      vi: 'Thay đổi tồn kho 31.12 – nguyên vật liệu',
    },
    description: {
      no: 'Justering av råvarelager basert på fysisk varetelling ved årsslutt.',
      en: 'Adjustment of raw material inventory based on year-end physical count.',
      vi: 'Điều chỉnh tồn kho nguyên vật liệu dựa trên kiểm kê cuối năm.',
    },
    synonyms: ['råvarer', 'materialer', 'varetelling råvarer', '1401', '1400', '4090', 'beholdningsendring råvarer'],
    notice: {
      no: 'Varetellingsliste er lovpålagt dokumentasjon ved justering av varelager. Husk å legge ved tellingsliste som bilagsvedlegg.',
      en: 'Physical stocktaking list is legally required documentation. Please attach the stocktaking list as voucher documentation.',
      vi: 'Bảng kiểm kê kho là chứng từ bắt buộc theo luật. Vui lòng đính kèm biên bản kiểm kê.',
    },
    additionalRequirements: ['inventory_difference'],
    defaultDate: (year) => `${year || new Date().getFullYear()}-12-31`,
  },

  // --- Group F: Avskrivning og anleggsmidler ---
  {
    id: 'depreciation-inventar',
    category: 'depreciation',
    group: 'avskrivning',
    companyTypes: ['ENK', 'AS'],
    kind: 'GUIDED_CALCULATION',
    debitAccount: '6017',
    debitFallback: ['6017'],
    creditAccount: '1250',
    creditFallback: ['1250'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Årlig avskrivning – Inventar og utstyr',
      en: 'Annual depreciation – Fixtures and fittings',
      vi: 'Khấu hao hàng năm – Nội thất và thiết bị',
    },
    defaultText: {
      no: 'Årlig avskrivning inventar og verktøy',
      en: 'Annual depreciation fixtures and equipment',
      vi: 'Khấu hao hàng năm nội thất và thiết bị',
    },
    description: {
      no: 'Regnskapsmessig avskrivning på inventar og driftsmidler (konto 1250). Avskrivningsbeløpet kan ikke overstige bokført restverdi.',
      en: 'Accounting depreciation on fixtures/assets (account 1250). Cannot exceed carrying value.',
      vi: 'Khấu hao kế toán nội thất và thiết bị (TK 1250). Không vượt quá giá trị còn lại.',
    },
    synonyms: ['avskrivning', 'inventar', 'driftsmidler', '6017', '6000', '1250', 'saldoavskrivning', 'årsavskrivning'],
    notice: {
      no: 'Gjelder regnskapsmessig avskrivning (lineær eller saldo). Skattemessig saldoavskrivning håndteres separat i skattemeldingen. Avskrivningsbeløpet kan ikke overstige bokført restverdi.',
      en: 'Applies to book depreciation. Tax depreciation is handled separately in tax return. Depreciation cannot exceed carrying amount.',
      vi: 'Áp dụng cho khấu hao kế toán. Khấu hao thuế tính riêng trong tờ khai thuế.',
    },
    additionalRequirements: ['depreciation_amount'],
    defaultDate: (year) => `${year || new Date().getFullYear()}-12-31`,
  },
  {
    id: 'depreciation-machinery',
    category: 'depreciation',
    group: 'avskrivning',
    companyTypes: ['ENK', 'AS'],
    kind: 'GUIDED_CALCULATION',
    debitAccount: '6010',
    debitFallback: ['6010'],
    creditAccount: '1200',
    creditFallback: ['1200'],
    vatTreatment: 'NO_VAT',
    label: {
      no: 'Årlig avskrivning – Maskiner og transportmidler',
      en: 'Annual depreciation – Machinery & vehicles',
      vi: 'Khấu hao hàng năm – Máy móc & phương tiện',
    },
    defaultText: {
      no: 'Årlig avskrivning maskiner og anlegg',
      en: 'Annual depreciation machinery and equipment',
      vi: 'Khấu hao hàng năm máy móc thiết bị',
    },
    description: {
      no: 'Regnskapsmessig avskrivning på maskiner, anlegg eller biler (konto 1200).',
      en: 'Accounting depreciation on machinery or vehicles (account 1200).',
      vi: 'Khấu hao kế toán máy móc thiết bị (TK 1200).',
    },
    synonyms: ['avskrivning maskin', 'biler', 'transportmidler', '6010', '1200', 'anlegg'],
    notice: {
      no: 'Gjelder regnskapsmessig avskrivning. Avskrivningen kan ikke overstige bokført restverdi på anleggsmiddelet.',
      en: 'Applies to book depreciation. Cannot exceed carrying value of the fixed asset.',
      vi: 'Áp dụng cho khấu hao kế toán. Không vượt quá giá trị còn lại.',
    },
    additionalRequirements: ['depreciation_amount'],
    defaultDate: (year) => `${year || new Date().getFullYear()}-12-31`,
  },
];

/**
 * Filter templates strictly by company type ('ENK' or 'AS').
 */
export function getAvailableTemplates(companyType) {
  const normType = String(companyType || 'ENK').toUpperCase();
  const effectiveType = normType === 'AS' ? 'AS' : 'ENK';
  return BOOKKEEPING_TEMPLATES.filter((t) => t.companyTypes.includes(effectiveType));
}

/**
 * Search templates across name, synonym, code and description.
 */
export function searchTemplates(templates, query, language = 'no') {
  if (!query || !query.trim()) return templates;
  const q = query.trim().toLowerCase();

  return templates.filter((t) => {
    const label = (t.label[language] || t.label.no || '').toLowerCase();
    const defaultText = (t.defaultText[language] || t.defaultText.no || '').toLowerCase();
    const description = (t.description[language] || t.description.no || '').toLowerCase();
    const matchesSynonym = (t.synonyms || []).some((s) => s.toLowerCase().includes(q));
    const matchesCode =
      (t.debitAccount && t.debitAccount.toLowerCase().includes(q)) ||
      (t.creditAccount && t.creditAccount.toLowerCase().includes(q)) ||
      (t.debitFallback || []).some((c) => c.toLowerCase().includes(q)) ||
      (t.creditFallback || []).some((c) => c.toLowerCase().includes(q));

    return (
      label.includes(q) ||
      defaultText.includes(q) ||
      description.includes(q) ||
      matchesSynonym ||
      matchesCode
    );
  });
}

/**
 * Cash accounts in the standard chart. Cash is a payment means, never a bank:
 * a bank account must be established by the company's own bank configuration
 * or by an explicit bank/payment classification — never by number range.
 */
export const CASH_ACCOUNT_CODES = ['1900', '1901', '1905'];

/**
 * Accounts that identify as skattetrekk (payroll withholding) accounts.
 * The separate skattetrekkskonto requirement ended on 1 January 2026
 * (Skatteetaten), so a historical withholding account must never be
 * silently treated as the company's operating bank. Such an account is
 * eligible only when the company has explicitly configured it as a bank
 * account — see isValidBankAccountSelection. Round 3 / R3-04.
 */
export const SKATTETREKK_ACCOUNT_CODES = ['1930', '1950'];

export function isSkattetrekkAccount(code, chartEntry) {
  const accountCode = String(code ?? '').trim();
  if (SKATTETREKK_ACCOUNT_CODES.includes(accountCode)) return true;
  return String(chartEntry?.name ?? '').toLowerCase().includes('skattetrekk');
}

/**
 * Authoritative bank-account validation (F-05).
 *
 * A code is a valid business bank account only when:
 * - it is not a cash account (1900/1901/1905),
 * - it exists in the chart of accounts (when a chart is available),
 * - it is not explicitly classified as non-bank (`isBank === false`) or inactive,
 * - and either the company has configured it as one of its bank accounts
 *   (`companyProfile.bankAccounts`), or — when the company has configured no
 *   bank accounts at all — the chart positively classifies it as a payment
 *   account (`payment`) or bank account (`isBank`).
 *
 * The numeric range 1900–1999 is never sufficient: it contains cash accounts.
 */
export function isValidBankAccountSelection(code, companyProfile, chartOfAccounts = []) {
  const accountCode = String(code ?? '').trim();
  if (!accountCode) return false;
  if (CASH_ACCOUNT_CODES.includes(accountCode)) return false;

  const chart = chartOfAccounts || [];
  const chartEntry = chart.find((a) => String(a.code) === accountCode);
  if (chart.length > 0 && !chartEntry) return false;
  if (chartEntry?.isBank === false) return false;
  if (chartEntry?.active === false) return false;

  const configuredAccounts = companyProfile?.bankAccounts || [];
  const configuredEntry = configuredAccounts.find((b) => String(b.accountCode) === accountCode);
  if (configuredEntry) return configuredEntry.active !== false;
  if (configuredAccounts.length > 0) return false;

  // Round 3 / R3-04: without explicit bank configuration, a skattetrekk
  // account is accepted only when the profile explicitly names it as the
  // default bank account — never through the generic chart fallback.
  if (isSkattetrekkAccount(accountCode, chartEntry)) {
    return String(companyProfile?.defaultBankAccount ?? '').trim() === accountCode;
  }

  return Boolean(chartEntry?.payment) || chartEntry?.isBank === true;
}

/**
 * Resolves concrete Debit and Credit accounts for a template given the company profile and chart of accounts.
 */
export function resolveBookkeepingTemplate(template, companyProfile, chartOfAccounts = [], currentPosting = {}, options = {}) {
  const warnings = [];
  const language = options.language || 'no';
  const currentYear = options.currentYear || new Date().getFullYear();

  // 1. Resolve company type
  const rawForm = companyProfile?.businessForm || companyProfile?.companyType || 'ENK';
  const companyType = String(rawForm).toUpperCase() === 'AS' ? 'AS' : 'ENK';

  // 2. Resolve default company bank account
  const bankAccounts = companyProfile?.bankAccounts || [];
  let explicitDefaultCode = null;
  const explicitlyDefaultBankObj = bankAccounts.find((b) => b.isDefault);
  if (explicitlyDefaultBankObj?.accountCode) {
    explicitDefaultCode = String(explicitlyDefaultBankObj.accountCode).trim();
  } else if (companyProfile?.defaultBankAccount) {
    explicitDefaultCode = String(companyProfile.defaultBankAccount).trim();
  } else if (bankAccounts.length === 1 && bankAccounts[0]?.accountCode) {
    explicitDefaultCode = String(bankAccounts[0].accountCode).trim();
  }

  let defaultBankCode = '';
  let requiresBankSelection = false;

  if (!explicitDefaultCode) {
    requiresBankSelection = true;
    defaultBankCode = '';
    warnings.push('Ingen standard bankkonto er valgt for foretaket. Velg bankkonto manuelt.');
  } else if (isValidBankAccountSelection(explicitDefaultCode, companyProfile, chartOfAccounts)) {
    defaultBankCode = explicitDefaultCode;
  } else {
    requiresBankSelection = true;
    defaultBankCode = '';
    warnings.push(`Bankkonto ${explicitDefaultCode} finnes ikke i kontoplanen eller er ikke en gyldig bankkonto. Velg en gyldig bankkonto manuelt.`);
  }

  // 3. Resolve default cash account (prefer 1901, fallback 1900, fallback 1905)
  let defaultCashCode = '1901';
  if (chartOfAccounts.length > 0) {
    if (chartOfAccounts.some((a) => String(a.code) === '1901')) {
      defaultCashCode = '1901';
    } else if (chartOfAccounts.some((a) => String(a.code) === '1900')) {
      defaultCashCode = '1900';
    } else if (chartOfAccounts.some((a) => String(a.code) === '1905')) {
      defaultCashCode = '1905';
    }
  }

  // Helper to resolve specific account with fallbacks against chartOfAccounts
  const resolveAccount = (target, fallbacks = []) => {
    if (target === 'BANK') return defaultBankCode;
    if (target === 'CASH') return defaultCashCode;

    if (!chartOfAccounts || chartOfAccounts.length === 0) {
      return target;
    }

    const candidateList = [target, ...fallbacks];
    for (const code of candidateList) {
      if (chartOfAccounts.some((a) => String(a.code) === String(code))) {
        return code;
      }
    }
    // If none of the candidates exist in chart, warn and return preferred
    warnings.push(`Konto mangler i kontoplanen: ${target}${fallbacks.length > 0 ? ` (eller ${fallbacks.join(', ')})` : ''}.`);
    return target;
  };

  const debitAccount = resolveAccount(template.debitAccount, template.debitFallback);
  const creditAccount = resolveAccount(template.creditAccount, template.creditFallback);

  // Check same account validation
  if (debitAccount === creditAccount && template.id !== 'bank-overforing-egne-kontoer') {
    warnings.push('Debet og kredit kan ikke være samme konto.');
  }

  // Posting date default
  let date = currentPosting.date;
  if (template.defaultDate) {
    date = template.defaultDate(currentYear);
  } else if (!date) {
    date = `${currentYear}-${new Date().toISOString().slice(5, 10)}`;
  }

  const defaultText = template.defaultText[language] || template.defaultText.no;
  const notice = template.notice ? (template.notice[language] || template.notice.no) : null;

  return {
    template,
    companyType,
    debitAccount,
    creditAccount,
    requiresBankSelection,
    vatCode: template.vatTreatment === 'NO_VAT' ? '0' : '',
    defaultText,
    date,
    notice,
    warnings,
    requiresShareholderIdentity: template.additionalRequirements?.includes('shareholder_identity') || false,
    requiresSecondBankAccount: template.additionalRequirements?.includes('second_bank_account') || false,
    isGuidedInventory: template.additionalRequirements?.includes('inventory_difference') || false,
    isGuidedDepreciation: template.additionalRequirements?.includes('depreciation_amount') || false,
  };
}

/**
 * Guided inventory change difference calculation.
 * Calculation: Difference = New physical inventory value - Current booked inventory value
 * If positive: Debit asset / Credit change
 * If negative: Debit change / Credit asset
 * If zero: No journal entry
 */
export function calculateInventoryAdjustment({ assetAccount, changeAccount, bookedBalance = 0, newCountedValue = 0 }) {
  const booked = Number(bookedBalance) || 0;
  const counted = Number(newCountedValue) || 0;
  // Round to 2 decimals to prevent IEEE floating point inaccuracies
  const diff = Math.round((counted - booked) * 100) / 100;

  if (diff === 0) {
    return {
      difference: 0,
      debitAccount: assetAccount,
      creditAccount: changeAccount,
      amount: 0,
      action: 'none',
      explanation: 'Ingen beholdningsendring å bokføre (fysisk verdi er lik bokført saldo).',
    };
  }

  if (diff > 0) {
    return {
      difference: diff,
      debitAccount: assetAccount,
      creditAccount: changeAccount,
      amount: diff,
      action: 'increase',
      explanation: `Lagerøkning på ${diff.toLocaleString('nb-NO', { minimumFractionDigits: 2 })} kr: Debet ${assetAccount} / Kredit ${changeAccount}.`,
    };
  }

  // diff < 0
  const absDiff = Math.abs(diff);
  return {
    difference: diff,
    debitAccount: changeAccount,
    creditAccount: assetAccount,
    amount: absDiff,
    action: 'decrease',
    explanation: `Lagerreduksjon på ${absDiff.toLocaleString('nb-NO', { minimumFractionDigits: 2 })} kr: Debet ${changeAccount} / Kredit ${assetAccount}.`,
  };
}

/**
 * Guided depreciation calculation.
 * Checks that depreciation does not exceed carrying amount.
 */
export function calculateDepreciation({ assetAccount, expenseAccount, bookedBalance = 0, depreciationAmount = 0 }) {
  const booked = Number(bookedBalance) || 0;
  const dep = Number(depreciationAmount) || 0;

  if (dep <= 0) {
    return {
      valid: false,
      amount: 0,
      debitAccount: expenseAccount,
      creditAccount: assetAccount,
      error: 'Avskrivningsbeløpet må være større enn 0.',
    };
  }

  if (booked <= 0) {
    return {
      valid: false,
      amount: dep,
      debitAccount: expenseAccount,
      creditAccount: assetAccount,
      error: 'Eiendelen er allerede fullt avskrevet (bokført restverdi er 0 kr).',
    };
  }

  if (dep > booked) {
    return {
      valid: false,
      amount: dep,
      debitAccount: expenseAccount,
      creditAccount: assetAccount,
      error: `Avskrivningsbeløpet (${dep.toLocaleString('nb-NO')} kr) kan ikke overstige bokført restverdi (${booked.toLocaleString('nb-NO')} kr).`,
    };
  }

  return {
    valid: true,
    amount: dep,
    debitAccount: expenseAccount,
    creditAccount: assetAccount,
    remainingBalance: Math.max(0, Math.round((booked - dep) * 100) / 100),
    explanation: `Avskrivning på ${dep.toLocaleString('nb-NO', { minimumFractionDigits: 2 })} kr: Debet ${expenseAccount} / Kredit ${assetAccount}.`,
  };
}
