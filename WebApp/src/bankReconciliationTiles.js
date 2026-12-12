// Overview "Bank reconciliation" card — tile selector.
//
// Round 8B addendum (bankavstemming / skattetrekkskonto 2026): the
// card lists the company's CONFIGURED bank accounts and nothing
// else. A tile is one configured bank (stable bank id, bound to a
// ledger account through its account code) — never a chart-of-
// accounts template and never cash. The Swift snapshot builds the
// rows from Company.effectiveBankAccounts; this module only
// normalizes them for display and derives a truthful status:
//
//   - "reconciled": a fully reconciled statement exists
//     (reconciledOn is its end date, balance its closing balance).
//   - "pending":    statements exist for the bank's ledger account
//     but none is fully reconciled yet — reconciliation is due.
//   - "none":       no statement has ever been imported for this
//     bank, so claiming "Not reconciled" would be wrong; the card
//     shows "No reconciliation yet" instead.
//
// Banks the user explicitly hid from reconciliation in the company
// settings (hideFromReconciliation) are excluded by id. Two real
// banks are never merged: tiles keep bank identity even when two
// banks share a display name or the same ledger account code.
// A legacy skattetrekk bank that is still configured stays listed
// (the 2026 rule change removed the account REQUIREMENT, not the
// accounts); a 1950 chart template that was never configured as a
// bank produces no tile, and neither does account 2600.
//
// Round 9 (P1-B1/B2): three corrections on top of the addendum.
//   1. CAPABILITY: the snapshot now reports each bank's type and
//      whether it supports statement reconciliation at all
//      (supportsBankStatementReconciliation, decided in Swift from
//      the account TYPE — never inferred from a 192x GL code). A
//      payment service such as Vipps (1925) is configured data but
//      never a reconciliation bank, so it produces no tile.
//   2. STATUS TRUTH: a bank can be reconciled through January AND
//      have a February statement still pending. The Round 8B
//      selector reported only "reconciled" and hid the pending
//      statement. Status is now "pending" whenever an unreconciled
//      statement exists (hasPending), while the tile keeps
//      lastReconciledThrough so the card can show both facts:
//      "reconciled through <date> · new statement pending".
//   3. HIDE PERSISTENCE: hideFromReconciliation is now a persisted
//      field on the bank row itself (it round-trips through
//      saveCompany), so the selector honours the row flag directly;
//      the hiddenBankIDs argument remains for callers that pass an
//      explicit list.

export function bankReconciliationStatus(bank) {
  // Round 9 Architecture (§7): a bank sharing its GL account with
  // another reconciliation-capable bank can never reconcile
  // independently — the status says so outright instead of showing
  // a plain "not reconciled" that invites matching attempts the
  // Core will refuse.
  if (bank?.sharesGLCode === true) return "shared";
  if (bank?.hasPending) return "pending";
  if (bank?.reconciledOn ?? bank?.lastReconciledThrough) return "reconciled";
  if (bank?.hasStatement) return "pending";
  return "none";
}

// Round 9 (P1-B1): statement → bank attribution, mirroring
// BankReconciliation.belongs in Swift so the WebApp filters
// statements by the same rule the snapshot uses. A statement
// stamped with a bankAccountID belongs to exactly that bank.
// Round 9 Architecture (§7): the Round 9 sole-bank inference for
// legacy statements is REMOVED — Work's audit showed the same
// nil-ID statement rebinding A → neither → B as the configuration
// changed. A legacy statement now belongs to a bank only through
// its recorded assignment (assignedBankAccountID, emitted by the
// snapshot from the append-only assignment record); otherwise it
// is unattributed and belongs to no bank.
export function statementBelongsToBank(statement, bank, banks = []) {
  if (!statement || !bank) return false;
  const bankID = bank.id != null && bank.id !== "" ? String(bank.id) : null;
  if (bankID == null) return false;
  if (statement.bankAccountID) return String(statement.bankAccountID) === bankID;
  if (statement.assignedBankAccountID) return String(statement.assignedBankAccountID) === bankID;
  return false;
}

// Round 9 Architecture W9A (§9 UI): the statement's attribution
// state is decided by the Swift Core (BankReconciliation.attribution)
// and carried on the snapshot row as `attribution` — the WebApp
// consumes that value and never recomputes it. The four states are
// "stamped" (bank identity from import), "assigned" (a recorded
// reviewer assignment), "unattributed" (no identity; matching and
// completion blocked) and "conflicted" (the stamped bank is
// configured on a different ledger account than the statement;
// readable, never matchable, never silently re-stamped). Snapshots
// from before the bridge carried the field fall back to the
// recorded identity only (a stamp or an assignment); a conflict
// cannot be detected at this layer and is never guessed.
export function statementAttribution(statement) {
  if (!statement || typeof statement !== 'object') return 'unattributed';
  const value = statement.attribution;
  if (value === 'stamped' || value === 'assigned' || value === 'unattributed' || value === 'conflicted') return value;
  if (statement.bankAccountID) return 'stamped';
  if (statement.assignedBankAccountID) return 'assigned';
  return 'unattributed';
}

// Part B (bank & provider identity, owner requirement): the primary
// identity of a bank/provider account is its real-world identity —
// display name (or provider) plus the actual identifier (account
// number, merchant id, e-mail) — e.g. "DNB · 0000 00 00042 (1920)".
// The ledger (GL) code is secondary context in parentheses, never
// the primary label, and two accounts sharing one GL code stay
// distinguishable by name + identifier.
// Norwegian bank account numbers read best grouped 4-2-5 with dots
// ("1234.56.78901" — owner preference). Display-only: the stored value
// stays the bare digits. Anything that is not an 11-digit number
// (IBAN, e-mail, merchant ID, phone number) is returned unchanged.
export function formatBankAccountNumber(raw) {
  const digits = String(raw ?? "").replace(/\D+/g, "");
  if (digits.length === 11) return `${digits.slice(0, 4)}.${digits.slice(4, 6)}.${digits.slice(6)}`;
  return String(raw ?? "").trim();
}

const BANK_NUMBER_TYPES = new Set(["bank", "vanlig", "utenlandsk", "kassekreditt", "skattetrekk", "mva"]);

export function bankIdentityLabel(bank) {
  if (!bank || typeof bank !== "object") return "";
  const name = String(bank.name ?? "").trim() || String(bank.provider ?? "").trim();
  const rawNumber = String(bank.accountNumber ?? "").trim();
  const bankType = String(bank.type ?? "").trim().toLowerCase();
  const identifier = rawNumber
    ? (bankType === "" || BANK_NUMBER_TYPES.has(bankType) ? formatBankAccountNumber(rawNumber) : rawNumber)
    : String(bank.iban ?? "").trim();
  const code = String(bank.code ?? bank.accountCode ?? "").trim();
  const primary = [name, identifier].filter(Boolean).join(" · ") || code;
  if (!primary) return "";
  return code && primary !== code ? `${primary} (${code})` : primary;
}

export function buildBankReconciliationTiles(bankAccounts = [], hiddenBankIDs = []) {
  const hidden = new Set((hiddenBankIDs ?? []).map((id) => String(id)));
  const tiles = [];
  (bankAccounts ?? []).forEach((bank, index) => {
    if (!bank || typeof bank !== "object") return;
    const code = String(bank.code ?? bank.accountCode ?? "").trim();
    if (!code) return;
    const id = bank.id != null && bank.id !== "" ? String(bank.id) : null;
    if (id && hidden.has(id)) return;
    if (bank.hideFromReconciliation === true) return;
    // Capability is decided by the bank's type in the snapshot;
    // only an explicit false excludes (rows from an older snapshot
    // without the field keep the Round 8B behaviour).
    if (bank.supportsBankStatementReconciliation === false) return;
    const lastReconciledThrough = bank.lastReconciledThrough ?? bank.reconciledOn ?? null;
    tiles.push({
      // Stable per-bank key: the bank's own id when it has one, so
      // two banks on the same ledger account never collide.
      key: id ?? `${code}:${index}`,
      id,
      code,
      type: bank.type ?? null,
      name: String(bank.name ?? "").trim() || code,
      provider: String(bank.provider ?? ""),
      accountNumber: String(bank.accountNumber ?? ""),
      identity: bankIdentityLabel(bank),
      status: bankReconciliationStatus(bank),
      sharesGLCode: bank.sharesGLCode === true,
      reconciledOn: bank.reconciledOn ?? lastReconciledThrough,
      lastReconciledThrough,
      hasPending: bank.hasPending === true,
      pendingThrough: bank.pendingThrough ?? null,
      balance: bank.balance ?? null,
    });
  });
  return tiles;
}
