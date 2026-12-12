# Mini Regnskap — React-grensesnitt

React, Tailwind CSS og lucide-react brukes i macOS-appens WKWebView. `NativeDashboard.jsx` leser det aktive firmaets data fra `AppStore` gjennom en avgrenset WebKit-bro. Lagring og bokføring går via eksisterende `LocalRepository`, `LedgerEngine`, `PurchaseEngine` og `VATEngine`. Ingen regnskapsdata leveres gjennom HTTP. Den lokale ressursserveren lytter bare på 127.0.0.1.

Når siden åpnes alene i en nettleser, brukes fiktive eksempeldata i minnet. En slik nettleserforhåndsvisning er ikke det aktive regnskapet og lagrer ikke til appens datamappe.

## Bygg og kjør

Installer Node.js og pnpm. Kjør `pnpm install --frozen-lockfile` i denne mappen. Fra depotroten bygger `Tools/build_test_app.sh` React, kontrollerer PDF-er, kopierer ressursene inn i appen og bygger en lokalt signert macOS-testapp. Genererte ressurser og node_modules er ikke versjonert.

For nettleserforhåndsvisning: `pnpm dev`. React-komponentene kan også brukes med utskiftbare data-props og callbacks. UI-språk: Norsk, English og Tiếng Việt. PDF-språk: Norsk eller English.

## Faktura og PDF

Fakturanummer tildeles av Swift-kjernen ved utstedelse. Forfall følger fakturadato + 14 dager frem til brukeren endrer datoen manuelt. I PDF-forhåndsvisningen velger brukeren Standard, Moderne eller Detaljert. Det finnes ingen separat malmeny. Samme valgte oppsett brukes ved eksport. Mal og dokumentspråk lagres med utkastet og det låste salgsdokumentet.

`invoicePdf.js` lager vektorbaserte A4-PDF-er med innebygde Liberation Sans-fonter, sideskift og gjentatte tabelloverskrifter. PDF.js viser den faktiske PDF-en i appen. En utstedt PDF arkiveres i appens datamappe før dialogen for lagring av brukerens kopi åpnes. Manglende KID, IBAN eller QR-betalingsdata blir ikke erstattet med oppdiktede betalingsdetaljer.

`InvoiceTemplates.jsx` beholdes som en selvstendig eksempelkomponent, men brukes ikke som en egen meny i appen. Faktiske eksportmaler ligger i PDF-rendereren og velges i utkastets forhåndsvisning.

## MVA og varsler

MVA-siden viser periodenes faktiske oppgjørsstatus, restsaldo og bokførte bevegelser. Betaling eller refusjon registreres med dato, beløp og betalingskonto. Swift-kjernen krever registrert innsending og kvittering, kontrollerer beløp/dato og bokfører mot 2740. Ferdigstilling krever null restsaldo; et nulloppgjør trenger ingen bankbetaling. Intern godkjenning og dokumentasjon av innsending åpnes i den eksisterende native arbeidsflyten.

Frister viser først tre rader med Se alle / Vis færre samt en egen knapp for å skjule listen. MVA-frister åpner MVA-oppgjøret. En avkrysning på dashboardet erstatter ikke bokføring av betaling.

En aktiv leverandørfaktura med samme leverandør og fakturanummer gir varsel også om datoen er ulik. Utstedte fakturanumre kan ikke tastes manuelt og kontrolleres for duplikater av kjernen. Tilbakeførte kjøp behandles etter eksisterende korreksjonsregler.

## Verifikasjon

`node tools/verify-pdf.mjs` kontrollerer alle tre eksportmalene på begge språk, øreavrunding, MVA, feilbeløp og sideskift. Swift-testene dekker også broens lagring, idempotent utstedelse, bevaring av vedleggsnavn, MVA-delbetaling før ferdigstilling og bakoverkompatibel lagring av malvalg.

## Avstemming og uferdige skjemaer

BankWorkspace bruker Swift-broen til forhåndsvisning, CSV-import, kobling og sporbar Angre kobling. Avstemming-kortet viser bare bekreftet banksaldo per en bestemt dato. MVA-kortet bruker rapport/oppgjørsdata fra kjernen. Frittstående nettleserforhåndsvisning bruker eksempeldata og kan ikke lagre regnskap.

Uferdige faktura- og kjøpsskjemaer mellomlagres separat fra bokførte poster. Rabatt, PDF-mal, dokumentspråk og QR følger fakturautkastet. Select-felter har felles typografi i styles.css, også i WebKit på macOS.
