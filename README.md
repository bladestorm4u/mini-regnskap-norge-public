# Mini Regnskap

Mini Regnskap is a local macOS accounting prototype for Norwegian small businesses. It combines a Swift ledger engine with a React interface in a native WebKit window. The interface supports Norwegian, English and Vietnamese.

This is the first public source snapshot. It comes from earlier private development. The public history begins here to keep accounting records, private reviews and test exports outside the repository.

**Use synthetic data for evaluation.** The prototype has not been certified for statutory accounting or tax filing. Keep independent records and backups. Do not use it as your only ledger.

## What you can try

- Create a company profile, enter purchases and sales, and review balanced journal entries.
- Preview invoices and credit notes, generate PDFs, and record payments and partial settlements.
- Match imported bank statement rows to entries, review open items and inspect VAT periods.
- Explore reports, CSV export, local backups and limited SAF-T import and export.

The guide uses 149 starter accounts from the Swift engine and accounts in the active company. It does not reproduce a licensed Norwegian standard. The guide can display reference entries, while posting choices come from company accounts. Check all tax choices, dates and calculations independently. No automatic tax submission or Peppol delivery is included.

## Run the web preview

Use Node.js 24.11 or a newer supported release and pnpm 11. The browser preview uses sample data. It does not connect to a native ledger.

```sh
cd WebApp
pnpm install --frozen-lockfile --ignore-scripts
pnpm dev
```

Open the loopback URL printed by Vite. See [the interface notes](WebApp/README.md) for details in Norwegian.

## Build the Mac app

Use macOS 14 or later, a compatible Xcode installation with command line tools, Python 3, rsync, Node.js and pnpm. From the repository root on Apple silicon, run

```sh
Tools/build_test_app.sh
```

This builds the interface, checks translations, workspace behaviour and PDF output, copies the generated WebUI resources and generates the Xcode project. The final app is signed locally for testing. Use a fresh checkout for a clean build. The default build folder is `/private/tmp/mini-regnskap-oss-build`. The build is not notarized.

The public app uses its own bundle ID. Its default data and profile folders under Application Support begin with `MiniRegnskap Open Source`. Leave `MINIREGNSKAP_DATA_DIR` unset unless you have created a separate disposable test location. Never share a live accounting directory between builds.

## Verify a change

From the root, run the web checks and prepare the Swift package resources.

```sh
cd WebApp
pnpm install --frozen-lockfile --ignore-scripts
node --test tests/*.test.js
node tools/verify-translations.mjs
node tools/verify-workspace.mjs
node tools/verify-pdf.mjs
pnpm build
cd ..
mkdir -p Sources/MiniRegnskapApp/WebUI
rsync -a WebApp/dist/ Sources/MiniRegnskapApp/WebUI/
swift test --filter MiniRegnskapCoreTests.BankReconciliationTests
```

Swift Package Manager needs the generated WebUI even for some filtered tests. The full suite includes interactive and optional fixture tests. Do not set external import or export paths when testing a public change. Use only synthetic examples. The browser harness in `WebApp/tests/claims-browser.mjs` needs Playwright and a separately running preview server. Its native bridge is simulated.

## Contributing

Bug reports and focused pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to reproduce an issue safely and [SECURITY.md](SECURITY.md) for private reporting. The maintainer is [@bladestorm4u](https://github.com/bladestorm4u).

## License

The project code is available under the [MIT License](LICENSE). Bundled fonts retain their own licenses. See [third-party notices](THIRD_PARTY.md).
