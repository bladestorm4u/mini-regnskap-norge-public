# Third-party notices

The MIT license covers this project's code. The following bundled fonts are distributed separately under the SIL Open Font License 1.1.

| Typeface | Files under WebApp/src/assets | Notice |
| --- | --- | --- |
| Liberation Sans | LiberationSans-Regular.ttf and LiberationSans-Bold.ttf | [Copyright and OFL](WebApp/src/assets/LICENSE_LIBERATION) |
| EB Garamond | fonts/garamond-600.woff2 and fonts/garamond-700.woff2 | [Copyright and OFL](WebApp/src/assets/fonts/OFL.txt) |
| Lato | fonts/lato-400.woff2 and fonts/lato-700.woff2 | [Copyright and OFL](WebApp/src/assets/fonts/OFL.txt) |

The build uses packages declared in [package.json](WebApp/package.json) and pinned in [pnpm-lock.yaml](WebApp/pnpm-lock.yaml). They retain their upstream licenses. The source repository does not include node_modules or compiled application bundles. Review and include applicable notices before distributing compiled builds.

The application icon can be regenerated on macOS with `swift Tools/generate_app_icon.swift`. The account guide uses this project's starter chart and company records supplied at runtime. No external chart of accounts is bundled.
