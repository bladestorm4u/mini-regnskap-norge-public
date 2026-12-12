// Isolated UI harness: the bridge is mocked; this does not test native accounting.
import {createRequire} from 'node:module';
import assert from 'node:assert/strict';
const packagePath=process.env.PLAYWRIGHT_PACKAGE || 'playwright';
const require=createRequire(import.meta.url);
const {chromium}=require(packagePath);
const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'});
const page=await browser.newPage();
try {
 await page.goto(process.env.CLAIM_HARNESS_URL || 'http://127.0.0.1:5199/tests/claim-harness.html');
 await page.getByLabel('Rentemetode').selectOption('manual');
 await page.getByLabel('Kundetype').selectOption('consumer');
 await page.getByLabel('Beløp (kr)').fill('5.00');
 await page.getByLabel('Bilagsreferanse').fill('UI-SYN-1');
 await page.getByLabel('Grunnlag for kravet').selectOption('other');
 await page.getByLabel('Beskriv grunnlaget').fill('Dokumentert syntetisk grunnlag');
 await page.getByLabel('Tilleggsopplysninger (valgfritt)').fill('Testnotat');
 await page.getByLabel('Grunnlag for kravet').selectOption('unpaid_due');
 await page.getByLabel('Grunnlag for kravet').selectOption('other');
 assert.equal(await page.getByLabel('Beskriv grunnlaget').inputValue(),'Dokumentert syntetisk grunnlag');
 assert.equal(await page.getByLabel('Tilleggsopplysninger (valgfritt)').inputValue(),'Testnotat');
 await page.locator('input[type=file]').setInputFiles({name:'synthetic.pdf',mimeType:'application/pdf',buffer:Buffer.from('%PDF-1.4 synthetic only')});
 await page.getByRole('button',{name:'Forhåndsvis'}).click();
 await page.getByText('Vis bokføring').click();
 assert.match(await page.locator('form').innerText(),/Debet 1500 · Kredit 8055/);
 assert.match(await page.locator('form').innerText(),/Dokumentert syntetisk grunnlag/);
 await page.getByLabel('Kravet er sendt til kunden og er klart for bokføring.').check();
 await page.getByRole('button',{name:'Bekreft krav'}).click();
 const result=JSON.parse(await page.getByTestId('result').textContent());
 assert.equal(result.reasonCode,'other'); assert.equal(result.interestMethod,'manual');
 assert.deepEqual(result.files,['synthetic.pdf']);
 assert.match(result.basis,/Dokumentert syntetisk grunnlag.*T-100.*Testnotat/);
 await page.screenshot({path:'/private/tmp/mini-claim-browser.png',fullPage:true});
 console.log('PASS mocked browser: manual mode, custom reason retention, attachment, preview, confirmation and submitted payload');
} finally { await browser.close(); }
