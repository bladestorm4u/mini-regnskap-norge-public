# Contributing to Mini Regnskap

Reproduce the problem in a disposable profile with invented data. Describe the expected result, the actual result, your macOS and tool versions, and the smallest steps needed to trigger it. For rounding or VAT issues, include a synthetic example with amounts in øre and the expected balanced entries.

Open a focused pull request from a topic branch. Include a test that fails before the fix, the checks you ran and any limitations. Use the [build and test guide](README.md#verify-a-change) as a starting point. For accounting changes, cover reversals, rejected input and previously saved records where applicable. Keep the Swift starter chart and the web guide consistent.

Do not upload ledgers, real identifiers, receipts, screenshots of live accounts, generated bundles, dependencies, personal configuration or credentials. Inspect the staged diff before submitting. If a change introduces third-party code or data, document its origin and redistribution rights. By contributing, you agree to provide your own changes under the project's MIT license.
