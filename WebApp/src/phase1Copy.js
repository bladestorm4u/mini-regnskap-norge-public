// Copy for the Migrering / Fri postering / Rapporter screens (Norwegian, English, Vietnamese).
export const phase1Copy = {
  no: {
    title: 'Migrering, fri postering og eksport', badge: 'Lokalt regnskap',
    tabs: { migration: 'SAF-T & Eksport', posting: 'Fri postering', reports: 'Rapporter' },
    native: 'Denne funksjonen krever Mini Regnskap-appen. Nettleserforhåndsvisningen lagrer ingenting.',
    close: 'Lukk',
    m: {
      title: 'Flytt fra et annet regnskapssystem', intro: 'Velg SAF-T-filen (XML) fra Fiken, Tripletex eller et annet system. Tallene leses fra filen og kontrolleres før noe lagres.',
      sourceTitle: 'Hvor flytter du fra?', chooseSource: 'Velg Fiken, Tripletex eller et annet system først.', otherSource: 'Annet system', sourceHelp: 'Kontonumrene i SAF-T beholdes. Forslaget til betalingskontoer kan kontrolleres før import.',
      paymentMapping: 'Bank- og betalingskontoer', paymentMappingHelp: 'Hver konto beholdes separat. Fjern haken hvis en foreslått konto ikke skal brukes til betaling.', fileSoftware: 'System oppgitt i filen', unknownSoftware: 'Ikke oppgitt', noPaymentCandidates: 'Ingen betalingskontoer ble foreslått. Kontroller kontoplanen etter import.',
      choose: 'Velg eller slipp SAF-T XML eller ZIP her', reading: 'Leser og kontrollerer filen…', invalid: 'Velg en .xml- eller .zip-fil på høyst 100 MB.',
      file: 'Fil', company: 'Foretak', period: 'Periode i filen', transactions: 'Transaksjoner i filen', customers: 'Kunder', suppliers: 'Leverandører',
      ib: 'Inngående balanse fra filen', account: 'Konto', name: 'Kontonavn', debit: 'Debet', credit: 'Kredit', sum: 'Sum',
      balanced: 'Debet og kredit stemmer', unbalanced: 'Debet og kredit stemmer ikke. Import er stoppet.', noBalances: 'Filen inneholder ingen inngående balanse. Import er ikke mulig.',
      already: 'Dette firmaet har allerede en importert inngående balanse. Bruk et nytt testfirma.',
      date: 'Overgangsdato', dateHelp: 'Foreslått dato er dagen etter siste bilag. Inngående balanse beholder datoen ved SAF-T-periodens start.',
      confirm: 'Jeg har sammenlignet saldoene med det gamle systemet.', commit: 'Importer til dette firmaet', committing: 'Lagrer…', reset: 'Velg en annen fil',
      done: 'Migreringen er lagret og lest tilbake fra regnskapsfilen', doneLines: '{0} saldolinjer importert. Overgangsdato {1}. {2} nye kunder, {3} nye leverandører.', doneAccounts: 'Nye kontoer lagt til: {0}.',
      limits: 'Bilag og utledede åpne poster importeres bare når alle bilag er gyldige og åpne poster stemmer nøyaktig med konto 1500/2400. SAF-T inneholder ikke alltid fakturanummer og forfallsdato; hent da egen oversikt over åpne fakturaer før overføring.',
      openReports: 'Se rapporter'
    },
    e: {
      title: 'Eksport for Skatteetaten og arkiv', intro: 'Eksporter standard SAF-T Financial XML eller CSV-rapporter for valgt regnskapsår.',
      year: 'Regnskapsår', exportSAFT: 'Eksporter SAF-T XML (1.40)', exporting: 'Eksporterer…',
      saftDesc: 'SAF-T Financial XML. Kontroller eksporten før den brukes eksternt.',
      csvDesc: 'Norsk standard semikolon-separert format tilpasset Excel.',
      saldoCSV: 'Saldobalanse (CSV)', resultatCSV: 'Resultatregnskap (CSV)', balanseCSV: 'Balanse (CSV)', hovedbokCSV: 'Hovedbok (CSV)',
      completeTitle: 'Komplett eksport', completeDesc: 'ZIP med regnskapsdata og dokumenter for sikkerhetskopi eller flytting til et annet system.', completeButton: 'Last ned komplett arkiv', saved: 'Lagret',
      documentsTitle: 'Dokumenter', documentsDesc: 'Velg alle dokumenter, bare fakturaer eller opplastede bilag.', allDocuments: 'Alle dokumenter (ZIP)', invoices: 'Fakturaer (ZIP)', attachments: 'Bilag (ZIP)'
    },
    p: {
      title: 'Fri postering', intro: 'Før et bilag med valgfrie debet- og kreditlinjer. Bilaget kontrolleres og lagres i regnskapet.',
      templates: 'Maler', date: 'Dato', memo: 'Beskrivelse', reference: 'Referanse (valgfri)', account: 'Konto', debit: 'Debet', credit: 'Kredit', choose: 'Velg konto',
      add: 'Legg til linje', remove: 'Fjern linje', balanced: 'I balanse', diff: 'Differanse', post: 'Bokfør bilag', posting: 'Bokfører…',
      posted: 'Bilag #{0} er bokført {1}.', needMemo: 'Skriv en beskrivelse.', amountHelp: 'Beløp i kroner, f.eks. 1250,50.',
      tpl: { egenuttak: 'Privatuttak', forskuddsskatt: 'Forskuddsskatt', bankgebyr: 'Bankgebyr', avskrivning: 'Avskrivning' },
      chooseTemplate: 'Velg bokføringsmal',
      searchTemplate: 'Søk etter mal (navn, konto, synonym) …',
      clearTemplate: 'Nullstill mal (manuell føring)',
      noTemplatesFound: 'Ingen maler matcher søket',
      activeTemplate: 'Aktiv mal',
      shareholderName: 'Aksjonærens navn / identitet',
      shareholderNamePlaceholder: 'F.eks. Ola Nordmann',
      sendingBank: 'Fra bankkonto (kredit)',
      receivingBank: 'Til bankkonto (debet)',
      currentBookedBalance: 'Gjeldende bokført saldo',
      newCountedValue: 'Ny telt varelagerverdi (kr)',
      calculatedDifference: 'Beregnet endring',
      inventoryCountAttachmentRequired: 'Varetellingsliste er påkrevd som bilagsvedlegg.',
      annualDepreciationAmount: 'Årets avskrivningsbeløp (kr)',
      remainingCarryingValue: 'Beregnet restverdi etter avskrivning',
      depreciationExceedsBookValue: 'Avskrivningsbeløpet kan ikke overstige bokført restverdi.',
      missingAccount: 'Konto mangler i kontoplanen',
      checkBeforePosting: 'Kontroller før bokføring',
      attachments: 'Bilagsdokumentasjon (Audit Trail)',
      dropFiles: 'Dra og slipp bilag her (PDF, PNG, JPG), eller klikk for å velge',
      fileHelp: 'Flere filer tillatt (maks 25 MB per fil). Lagres trygt som revisjonsbevis for Skatteetaten.',
      attached: 'Vedlagte filer', noFiles: 'Ingen filer vedlagt ennå.'
    },
    r: {
      title: 'Rapporter', intro: 'Beregnet fra regnskapet for valgt år, inkludert importert inngående balanse.', year: 'År', refresh: 'Oppdater', loading: 'Beregner…',
      tabs: { saldo: 'Saldobalanse', resultat: 'Resultatregnskap', balanse: 'Balanse', hovedbok: 'Hovedbok' },
      account: 'Konto', name: 'Kontonavn', ib: 'Inngående', debit: 'Debet', credit: 'Kredit', ub: 'Utgående', sum: 'Sum',
      balanced: 'Rapporten går opp', unbalanced: 'Rapporten går ikke opp – kontroller føringene', empty: 'Ingen bevegelser eller saldoer for valgt år.',
      sections: { driftsinntekter: 'Driftsinntekter', varekostnad: 'Varekostnad', lonnskostnad: 'Lønnskostnad', andreDriftskostnader: 'Andre driftskostnader', finansinntekter: 'Finansinntekter', finanskostnader: 'Finanskostnader' },
      driftsresultat: 'Driftsresultat', nettoFinans: 'Netto finans', aarsresultat: 'Årsresultat',
      assets: 'Eiendeler', anlegg: 'Anleggsmidler', omlop: 'Omløpsmidler', sumAssets: 'Sum eiendeler', equityDebt: 'Egenkapital og gjeld',
      equity: 'Egenkapital', yearResult: 'Årsresultat hittil', longDebt: 'Langsiktig gjeld', shortDebt: 'Kortsiktig gjeld', sumEquityDebt: 'Sum egenkapital og gjeld',
      chooseAccount: 'Velg konto', date: 'Dato', voucher: 'Bilag', text: 'Tekst', balance: 'Saldo', opening: 'Inngående saldo', noLines: 'Ingen føringer på kontoen i valgt år.'
    }
  },
  en: {
    title: 'Migration, free posting and export', badge: 'Local ledger',
    tabs: { migration: 'SAF-T & Export', posting: 'Free posting', reports: 'Reports' },
    native: 'This feature requires the Mini Regnskap app. The browser preview saves nothing.',
    close: 'Close',
    m: {
      title: 'Move from another accounting system', intro: 'Choose the SAF-T file (XML) from Fiken, Tripletex or another system. Figures are read from the file and checked before anything is saved.',
      sourceTitle: 'Which system are you moving from?', chooseSource: 'Choose Fiken, Tripletex or another system first.', otherSource: 'Other system', sourceHelp: 'SAF-T account IDs are kept. Review the suggested payment accounts before importing.',
      paymentMapping: 'Bank and payment accounts', paymentMappingHelp: 'Each account stays separate. Untick an account that should not be used for payments.', fileSoftware: 'Software named in file', unknownSoftware: 'Not specified', noPaymentCandidates: 'No payment accounts suggested. Review the chart of accounts after importing.',
      choose: 'Choose or drop SAF-T XML or ZIP here', reading: 'Reading and checking the file…', invalid: 'Choose an .xml or .zip file up to 100 MB.',
      file: 'File', company: 'Company', period: 'Period in file', transactions: 'Transactions in file', customers: 'Customers', suppliers: 'Suppliers',
      ib: 'Opening balance from the file', account: 'Account', name: 'Account name', debit: 'Debit', credit: 'Credit', sum: 'Total',
      balanced: 'Debit and credit agree', unbalanced: 'Debit and credit do not agree. Import is blocked.', noBalances: 'The file contains no opening balance. Import is not possible.',
      already: 'This company already has an imported opening balance. Use a new test company.',
      date: 'Transition date', dateHelp: 'Suggested date is the day after the last source transaction. Opening balances retain the SAF-T period start date.',
      confirm: 'I have compared the balances with the old system.', commit: 'Import into this company', committing: 'Saving…', reset: 'Choose another file',
      done: 'Migration saved and read back from the ledger file', doneLines: '{0} opening balance lines imported. Transition date {1}. {2} new customers, {3} new suppliers.', doneAccounts: 'New accounts added: {0}.',
      limits: 'Journals and inferred open items import only when every transaction is valid and open items exactly match accounts 1500/2400. SAF-T may omit invoice numbers and due dates; obtain a separate open-invoice list before transfer in that case.',
      openReports: 'View reports'
    },
    e: {
      title: 'Export for tax authorities and archive', intro: 'Export standard SAF-T Financial XML or CSV reports for the selected fiscal year.',
      year: 'Fiscal year', exportSAFT: 'Export SAF-T XML (1.40)', exporting: 'Exporting…',
      saftDesc: 'SAF-T Financial XML. Check the export before external use.',
      csvDesc: 'Norwegian standard semicolon-separated format suited for Excel.',
      saldoCSV: 'Trial balance (CSV)', resultatCSV: 'Income statement (CSV)', balanseCSV: 'Balance sheet (CSV)', hovedbokCSV: 'General ledger (CSV)',
      completeTitle: 'Complete export', completeDesc: 'ZIP with ledger data and documents for backup or moving to another system.', completeButton: 'Download complete archive', saved: 'Saved',
      documentsTitle: 'Documents', documentsDesc: 'Choose all documents, invoices only, or uploaded vouchers.', allDocuments: 'All documents (ZIP)', invoices: 'Invoices (ZIP)', attachments: 'Vouchers (ZIP)'
    },
    p: {
      title: 'Free posting', intro: 'Post an entry with any debit and credit lines. The entry is validated and saved in the ledger.',
      templates: 'Templates', date: 'Date', memo: 'Description', reference: 'Reference (optional)', account: 'Account', debit: 'Debit', credit: 'Credit', choose: 'Choose account',
      add: 'Add line', remove: 'Remove line', balanced: 'Balanced', diff: 'Difference', post: 'Post entry', posting: 'Posting…',
      posted: 'Entry #{0} posted on {1}.', needMemo: 'Enter a description.', amountHelp: 'Amount in NOK, e.g. 1250.50.',
      tpl: { egenuttak: 'Owner withdrawal', forskuddsskatt: 'Advance tax', bankgebyr: 'Bank fee', avskrivning: 'Depreciation' },
      chooseTemplate: 'Choose bookkeeping template',
      searchTemplate: 'Search template (name, account, synonym) …',
      clearTemplate: 'Clear template (manual entry)',
      noTemplatesFound: 'No templates match the search',
      activeTemplate: 'Active template',
      shareholderName: 'Shareholder name / identity',
      shareholderNamePlaceholder: 'E.g. John Doe',
      sendingBank: 'From bank account (credit)',
      receivingBank: 'To bank account (debit)',
      currentBookedBalance: 'Current booked balance',
      newCountedValue: 'New physical count value (NOK)',
      calculatedDifference: 'Calculated change',
      inventoryCountAttachmentRequired: 'Physical stocktaking list is required as attachment.',
      annualDepreciationAmount: 'Annual depreciation amount (NOK)',
      remainingCarryingValue: 'Estimated carrying value after depreciation',
      depreciationExceedsBookValue: 'Depreciation amount cannot exceed carrying value.',
      missingAccount: 'Account missing in chart of accounts',
      checkBeforePosting: 'Review before posting',
      attachments: 'Voucher attachments (Audit Trail)',
      dropFiles: 'Drag and drop vouchers here (PDF, PNG, JPG), or click to browse',
      fileHelp: 'Multiple files allowed (max 25 MB each). Safely stored as audit trail for tax audits.',
      attached: 'Attached files', noFiles: 'No attachments yet.'
    },
    r: {
      title: 'Reports', intro: 'Calculated from the ledger for the selected year, including the imported opening balance.', year: 'Year', refresh: 'Refresh', loading: 'Calculating…',
      tabs: { saldo: 'Trial balance', resultat: 'Income statement', balanse: 'Balance sheet', hovedbok: 'General ledger' },
      account: 'Account', name: 'Account name', ib: 'Opening', debit: 'Debit', credit: 'Credit', ub: 'Closing', sum: 'Total',
      balanced: 'The report balances', unbalanced: 'The report does not balance – check the entries', empty: 'No movements or balances for the selected year.',
      sections: { driftsinntekter: 'Operating revenue', varekostnad: 'Cost of goods', lonnskostnad: 'Payroll', andreDriftskostnader: 'Other operating expenses', finansinntekter: 'Financial income', finanskostnader: 'Financial expenses' },
      driftsresultat: 'Operating result', nettoFinans: 'Net financial items', aarsresultat: 'Net result',
      assets: 'Assets', anlegg: 'Fixed assets', omlop: 'Current assets', sumAssets: 'Total assets', equityDebt: 'Equity and liabilities',
      equity: 'Equity', yearResult: 'Result to date', longDebt: 'Long-term liabilities', shortDebt: 'Current liabilities', sumEquityDebt: 'Total equity and liabilities',
      chooseAccount: 'Choose account', date: 'Date', voucher: 'Entry', text: 'Text', balance: 'Balance', opening: 'Opening balance', noLines: 'No entries on this account in the selected year.'
    }
  },
  vi: {
    title: 'Chuyển dữ liệu, bút toán tự do & xuất báo cáo', badge: 'Sổ trên máy',
    tabs: { migration: 'SAF-T & Xuất dữ liệu', posting: 'Bút toán tự do', reports: 'Báo cáo' },
    native: 'Chức năng này cần chạy trong app Mini Regnskap. Bản xem trên trình duyệt không lưu gì.',
    close: 'Đóng',
    m: {
      title: 'Chuyển từ phần mềm kế toán khác', intro: 'Chọn tệp SAF-T (XML) từ Fiken, Tripletex hoặc hệ thống khác. Số liệu được đọc từ tệp và kiểm tra trước khi lưu.',
      sourceTitle: 'Chuyển từ hệ thống nào?', chooseSource: 'Hãy chọn Fiken, Tripletex hoặc hệ thống khác trước.', otherSource: 'Hệ thống khác', sourceHelp: 'Giữ nguyên mã tài khoản trong SAF-T. Kiểm tra gợi ý tài khoản thanh toán trước khi nhập.',
      paymentMapping: 'Tài khoản ngân hàng và thanh toán', paymentMappingHelp: 'Mỗi tài khoản được giữ riêng. Bỏ chọn nếu tài khoản gợi ý không dùng để thanh toán.', fileSoftware: 'Phần mềm ghi trong file', unknownSoftware: 'Không ghi', noPaymentCandidates: 'Chưa gợi ý tài khoản thanh toán. Kiểm tra hệ thống tài khoản sau khi nhập.',
      choose: 'Chọn hoặc kéo thả SAF-T XML hoặc ZIP vào đây', reading: 'Đang đọc và kiểm tra tệp…', invalid: 'Chọn tệp .xml hoặc .zip tối đa 100 MB.',
      file: 'Tệp', company: 'Doanh nghiệp', period: 'Kỳ trong tệp', transactions: 'Số giao dịch trong tệp', customers: 'Khách hàng', suppliers: 'Nhà cung cấp',
      ib: 'Số dư đầu kỳ từ tệp', account: 'Tài khoản', name: 'Tên tài khoản', debit: 'Nợ', credit: 'Có', sum: 'Tổng',
      balanced: 'Nợ và Có khớp nhau', unbalanced: 'Nợ và Có không khớp. Đã chặn nhập.', noBalances: 'Tệp không có số dư đầu kỳ. Không thể nhập.',
      already: 'Công ty này đã nhập số dư đầu kỳ rồi. Hãy dùng một công ty test mới.',
      date: 'Ngày chuyển hệ thống', dateHelp: 'Đề xuất là ngày sau giao dịch cuối trong tệp. Số dư đầu kỳ vẫn giữ ngày đầu kỳ SAF-T.',
      confirm: 'Tôi đã đối chiếu số dư với hệ thống cũ.', commit: 'Nhập vào công ty này', committing: 'Đang lưu…', reset: 'Chọn tệp khác',
      done: 'Đã lưu và đọc lại từ tệp sổ kế toán', doneLines: 'Đã nhập {0} dòng số dư. Ngày chuyển {1}. {2} khách hàng mới, {3} nhà cung cấp mới.', doneAccounts: 'Đã thêm tài khoản mới: {0}.',
      limits: 'Chỉ nhập bút toán và công nợ suy ra khi mọi giao dịch hợp lệ và công nợ khớp tuyệt đối với tài khoản 1500/2400. SAF-T có thể thiếu số hóa đơn và hạn thanh toán; khi đó cần lấy thêm danh sách hóa đơn còn mở.',
      openReports: 'Xem báo cáo'
    },
    e: {
      title: 'Xuất dữ liệu cho cơ quan thuế & lưu trữ', intro: 'Xuất tệp chuẩn SAF-T Financial XML hoặc các báo cáo CSV cho năm tài chính đã chọn.',
      year: 'Năm tài chính', exportSAFT: 'Xuất SAF-T XML (1.40)', exporting: 'Đang xuất…',
      saftDesc: 'Tệp SAF-T Financial XML. Kiểm tra trước khi dùng bên ngoài.',
      csvDesc: 'Định dạng chấm phẩy chuẩn Châu Âu/Na Uy tương thích với Excel.',
      saldoCSV: 'Cân đối phát sinh (CSV)', resultatCSV: 'Kết quả kinh doanh (CSV)', balanseCSV: 'Cân đối kế toán (CSV)', hovedbokCSV: 'Sổ cái (CSV)',
      completeTitle: 'Xuất toàn bộ', completeDesc: 'ZIP gồm sổ kế toán và chứng từ để sao lưu hoặc chuyển hệ thống.', completeButton: 'Tải bản lưu đầy đủ', saved: 'Đã lưu',
      documentsTitle: 'Chứng từ', documentsDesc: 'Chọn toàn bộ chứng từ, riêng hóa đơn hoặc tệp đã tải lên.', allDocuments: 'Toàn bộ chứng từ (ZIP)', invoices: 'Hóa đơn (ZIP)', attachments: 'Chứng từ tải lên (ZIP)'
    },
    p: {
      title: 'Bút toán tự do', intro: 'Ghi bút toán với các dòng Nợ/Có tùy chọn. Bút toán được kiểm tra và lưu vào sổ.',
      templates: 'Mẫu', date: 'Ngày', memo: 'Diễn giải', reference: 'Tham chiếu (tùy chọn)', account: 'Tài khoản', debit: 'Nợ', credit: 'Có', choose: 'Chọn tài khoản',
      add: 'Thêm dòng', remove: 'Xóa dòng', balanced: 'Cân bằng', diff: 'Chênh lệch', post: 'Ghi sổ', posting: 'Đang ghi sổ…',
      posted: 'Đã ghi sổ bút toán #{0} ngày {1}.', needMemo: 'Nhập diễn giải.', amountHelp: 'Số tiền bằng NOK, ví dụ 1250,50.',
      tpl: { egenuttak: 'Rút vốn cá nhân', forskuddsskatt: 'Thuế tạm nộp', bankgebyr: 'Phí ngân hàng', avskrivning: 'Khấu hao' },
      chooseTemplate: 'Chọn mẫu bút toán',
      searchTemplate: 'Tìm mẫu (tên, tài khoản, từ đồng nghĩa) …',
      clearTemplate: 'Hủy mẫu (ghi thủ công)',
      noTemplatesFound: 'Không tìm thấy mẫu phù hợp',
      activeTemplate: 'Mẫu đang chọn',
      shareholderName: 'Tên / thông tin cổ đông',
      shareholderNamePlaceholder: 'Ví dụ: Nguyễn Văn A',
      sendingBank: 'Từ tài khoản ngân hàng (có)',
      receivingBank: 'Đến tài khoản ngân hàng (nợ)',
      currentBookedBalance: 'Số dư sổ sách hiện tại',
      newCountedValue: 'Giá trị kiểm kê thực tế mới (NOK)',
      calculatedDifference: 'Chênh lệch tính toán',
      inventoryCountAttachmentRequired: 'Biên bản kiểm kê kho là chứng từ bắt buộc đính kèm.',
      annualDepreciationAmount: 'Số tiền khấu hao trong năm (NOK)',
      remainingCarryingValue: 'Giá trị còn lại sau khấu hao',
      depreciationExceedsBookValue: 'Số tiền khấu hao không được vượt quá giá trị còn lại.',
      missingAccount: 'Tài khoản không có trong hệ thống tài khoản',
      checkBeforePosting: 'Kiểm tra trước khi ghi sổ',
      attachments: 'Chứng từ đính kèm (Bằng chứng kiểm toán)',
      dropFiles: 'Kéo thả chứng từ vào đây (PDF, PNG, JPG), hoặc nhấp để chọn',
      fileHelp: 'Cho phép nhiều tệp (tối đa 25 MB/tệp). Lưu trữ an toàn làm bằng chứng kiểm toán cho Sở thuế.',
      attached: 'Chứng từ đính kèm', noFiles: 'Chưa đính kèm chứng từ.'
    },
    r: {
      title: 'Báo cáo', intro: 'Tính từ sổ kế toán của năm đang chọn, gồm cả số dư đầu kỳ đã nhập.', year: 'Năm', refresh: 'Làm mới', loading: 'Đang tính…',
      tabs: { saldo: 'Bảng cân đối số phát sinh', resultat: 'Kết quả kinh doanh', balanse: 'Bảng cân đối kế toán', hovedbok: 'Sổ cái' },
      account: 'Tài khoản', name: 'Tên tài khoản', ib: 'Đầu kỳ', debit: 'Nợ', credit: 'Có', ub: 'Cuối kỳ', sum: 'Tổng',
      balanced: 'Báo cáo cân', unbalanced: 'Báo cáo không cân – kiểm tra bút toán', empty: 'Không có phát sinh hoặc số dư trong năm đã chọn.',
      sections: { driftsinntekter: 'Doanh thu hoạt động', varekostnad: 'Giá vốn', lonnskostnad: 'Chi phí lương', andreDriftskostnader: 'Chi phí hoạt động khác', finansinntekter: 'Thu nhập tài chính', finanskostnader: 'Chi phí tài chính' },
      driftsresultat: 'Lợi nhuận hoạt động', nettoFinans: 'Tài chính thuần', aarsresultat: 'Lợi nhuận',
      assets: 'Tài sản', anlegg: 'Tài sản dài hạn', omlop: 'Tài sản ngắn hạn', sumAssets: 'Tổng tài sản', equityDebt: 'Vốn chủ sở hữu và nợ',
      equity: 'Vốn chủ sở hữu', yearResult: 'Lợi nhuận lũy kế năm', longDebt: 'Nợ dài hạn', shortDebt: 'Nợ ngắn hạn', sumEquityDebt: 'Tổng vốn và nợ',
      chooseAccount: 'Chọn tài khoản', date: 'Ngày', voucher: 'Bút toán', text: 'Diễn giải', balance: 'Số dư', opening: 'Số dư đầu kỳ', noLines: 'Tài khoản không có phát sinh trong năm đã chọn.'
    }
  }
};

export const fill = (template, values) => template.replace(/\{(\d+)\}/g, (_, index) => values[index] ?? '');
export const localeFor = language => ({ no: 'nb-NO', en: 'en-GB', vi: 'vi-VN' })[language] ?? 'nb-NO';
export const formatKr = (language, value) => new Intl.NumberFormat(localeFor(language), { style: 'currency', currency: 'NOK' }).format(value ?? 0);
export const formatDate = (language, value) => (value ? new Intl.DateTimeFormat(localeFor(language)).format(new Date(`${value}T12:00:00`)) : '—');
export const card = 'rounded-xl border border-app-thin bg-app-card shadow-sm text-app-main transition-colors';
export const primaryButton = 'inline-flex items-center justify-center gap-2 rounded-lg bg-app-accent px-4 py-2.5 text-sm font-semibold text-app-accent-text shadow-app-glow hover:bg-app-accent-hover disabled:cursor-not-allowed disabled:opacity-40 transition-all';
export const secondaryButton = 'inline-flex items-center justify-center gap-2 rounded-lg border border-app-border bg-app-surface px-4 py-2.5 text-sm font-medium text-app-main hover:bg-app-card-hover disabled:opacity-40 transition-all';
export const inputClass = 'mt-1.5 w-full rounded-lg border border-app-border bg-app-surface px-3 py-2 text-sm text-app-main placeholder-app-muted outline-none transition focus:border-app-accent focus:ring-2 focus:ring-app-accent/20';
export const balancedBadge = 'inline-flex items-center gap-1.5 rounded-lg border border-emerald-500/30 bg-emerald-500/10 text-emerald-400 px-3 py-1.5 text-xs font-semibold shadow-xs';
export const unbalancedBadge = 'inline-flex items-center gap-1.5 rounded-lg border border-amber-500/30 bg-amber-500/10 text-amber-400 px-3 py-1.5 text-xs font-semibold';

export async function downloadFile(fileName, content, mimeType = 'text/plain;charset=utf-8') {
  const nativeChannel = typeof window !== 'undefined' ? window.webkit?.messageHandlers?.miniRegnskap : null;
  if (nativeChannel) {
    const result = await nativeChannel.postMessage({
      action: 'saveTextFile',
      payload: { fileName, content: String(content ?? ''), mimeType }
    });
    if (result?.error) throw new Error(result.error);
    return Boolean(result?.saved);
  }
  const blob = new Blob([content], { type: mimeType });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = fileName;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  setTimeout(() => URL.revokeObjectURL(url), 60000);
  return true;
}
