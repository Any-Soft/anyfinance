# AnyFinance iOS app

Native SwiftUI, local-only (no backend). Generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen);
`ios/project.yml` is the source of truth and `AnyFinance.xcodeproj` is gitignored.

## Build

```bash
brew install xcodegen
cd ios
xcodegen
open AnyFinance.xcodeproj
```

Run the **AnyFinance** scheme. Unit tests are in the `AnyFinanceTests` target (Swift Testing, fixture JSON in
`AnyFinanceTests/Fixtures/`, no network, no live credentials). CI: `.github/workflows/ios.yml`.

## iOS 27.2 and the iPhone Duo simulator

- **Xcode 27.2 / iOS 27.2 SDK** and a **27.2 deployment target** are required. Apps built with an older SDK sit in a
  letterboxed window on iPhone Duo's inner display; 27.1+ SDKs get the full display and vertical system bars
  (see `docs/iphone-duo-notes.md` §2).
- Prefer the **iPhone Duo** simulator in **Device Hub**: it has open / close / rotate / fold controls and Split View.
  Any iOS 27.2 simulator works too, but only Duo exercises the fold, vertical bars, and the compact ⇄ regular swap.
- The root view switches **only** on `horizontalSizeClass`: compact = native paging across the main pages with a system bottom toolbar; regular = a two-column sidebar and
  content layout. See the README's Layout section. Folding must keep selection; that state lives in `AppState`, above the switch.
- CI runs on GitHub's `xcode-27` runner image (arm64; Xcode 27.x, iOS 27.2 SDK). Not `macos-latest`: that is still
  the macOS 26 / Xcode 26 image and cannot build a 27.2 deployment target. It selects the newest stable Xcode 27.x
  (>= 27.2, no betas) and only ever uses a simulator that `xcodebuild -showdestinations` lists as eligible.
- Xcode 27.2 ships two iOS 27.2 simulator runtimes: the generic one (normal iPhones) and a **Duo-specific** one
  (`...SimRuntime.iOS-27-2-iPhone19-4`, iPhone Duo only). CI reads the iOS version from `simctl list runtimes -j`, and
  picks a destination in this order: (1) an existing iPhone Duo on iOS 27.2+; (2) a Duo-compatible runtime is
  installed but has no device, so `simctl create` one; (3) no Duo runtime, so `xcodebuild -downloadPlatform iOS`
  (~8 GB, timed and reported in the run summary), then create; (4) only if that fails, the newest eligible iPhone on
  **iOS 27.2+** with a warning that fold poses and vertical bars were **not** exercised. If there is no eligible
  iOS 27.2+ simulator at all, the job fails with a clear error instead of passing an ineligible destination.

## How it behaves

**First launch (nothing connected):** the app shows built-in **demo data**, and *Settings → Data → Source* says
"Demo data (not connected)". No network calls are made.

**Connect** (*Settings → SimpleFIN → Connect SimpleFIN*): paste a setup token. The app Base64-decodes it to an `https://` claim
URL, `POST`s it, saves the returned access URL **only in the Keychain**, then immediately syncs and switches to your
synced data. The token field is cleared after every attempt. If SimpleFIN answers **403**, the token was already
claimed or is invalid and **may be compromised**: disable it in your SimpleFIN Bridge account and create a new one.

**Sync** runs on launch, on pull-to-refresh (Transactions, Accounts), from the toolbar / *Sync now*, and optionally in
the background (`BGAppRefreshTask`, id `ai.anysoft.anyfinance.refresh`, no sooner than every 6 hours). Every sync is one
`GET /accounts?start-date=&end-date=&pending=1` call. First sync fetches 90 days; later syncs start 3 days before the
last success. Guards, none of which touch the network: not connected; synced too recently (launch 15 min, manual 60 s,
background 3 h); daily cap spent (below). When a sync is deferred, Settings says so and why.

**Disconnect and remove imports** (*Settings → SimpleFIN*) deletes the Keychain item and the SimpleFIN accounts,
transactions, balance history and their local tag and Splitwise assignments. Other providers, tags, groups and rules stay.
Disconnecting does not revoke the token at SimpleFIN; do that in your SimpleFIN Bridge account. *Settings → About →
Storage & reset* clears imports from every provider while keeping connections, tags and rules.

## Data and identity

SwiftData models (`Data/Persistence/`): `InstitutionRecord`, `AccountRecord`, `BalanceSnapshotRecord`,
`TransactionRecord`, `CategoryRecord`, `RuleRecord`, `SyncStateRecord`. Only `FinanceDataStore` (a `@ModelActor`)
touches a `ModelContext`; the rest of the app uses the value types in `Models/`.

| Entity | Dedupe key |
|---|---|
| Account | SimpleFIN account `id` |
| Transaction | **(account id, transaction id)**, because transaction ids are unique only within an account |
| Institution | v1 `org.id` ?? `org.domain` ?? `sfin-url`; v2 `conn_id` |

Re-syncing updates balances, account names, amounts, descriptions, dates and pending flags in place; it never inserts a
duplicate. A user-edited merchant or category is never overwritten. Pending rows inside the fetch window that the server
stopped reporting are removed (they posted under a new id), but only when the response had no server errors.
One `BalanceSnapshotRecord` per account is written per successful sync (feeds the net-worth chart).
Categories and rules are local (seeded once from the default set); they never come from SimpleFIN.

## Rate limit

SimpleFIN allows ~24 requests a day. `RequestRateLimiter` counts `/accounts` calls over a **rolling 24 hours** (not a
calendar day, so it is safe under either interpretation), persisted as timestamps in a JSON file in Application Support
(never the Keychain, nothing sensitive). Only real HTTP calls count; local validation failures and errors that clearly
never left the device (offline, DNS) don't. A call reserves its slot before it starts, so overlapping calls can't
exceed the cap; a call that doesn't count gives the slot back.

## Security

- Access URL: Keychain only, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, `kSecAttrSynchronizable = false`.
  Never in `UserDefaults`, SwiftData, files, logs, or git. `SimpleFINAccessURL` redacts itself in `print`/`dump`.
- HTTPS only (token claim URL, access URL, and redirects); credentials go in an `Authorization` header, never in a URL.
- Server error strings are sanitized (control/bidi characters stripped, links and `user:pass@` replaced) before display.

## Layout

```
AnyFinance/
  App/        AnyFinanceApp (@main), AppEnvironment (composition root), AppState (per-scene UI state)
  Design/     Tokens (AFColor, TagColor, AFFont, AFSpace, SymbolGuide), Components (AmountText, CategoryChip, …)
  Models/     Account, Transaction, Category, BalanceSeries, typed IDs
  Data/       FinanceRepository, MockFinanceRepository (demo), FinanceStore, Persistence/ (SwiftData)
  Services/   SimpleFIN/ (claim, client, parser, rate limiter, Keychain, sync), SyncService, ConnectionController, BackgroundRefresh
  Design/     Tokens (AFColor, AFFont, AFSpace, AFRadius, AFLayout, TagColor) and Components (TagPill, Card, TransactionRow, ...)
  Features/   Dashboard, Transactions, Tags, Recurring, Accounts (each with a view model), Search, Settings, Shell, Shared
  App/        AnyFinanceApp, AppEnvironment, AppState, FeatureModels, DemoMode
  Info.plist  BGTaskSchedulerPermittedIdentifiers + UIBackgroundModes=fetch (merged with generated keys)
AnyFinanceTests/ (+ Fixtures/)
```

## Plaid (milestone 2)

`Services/Plaid/`: `PlaidClient` (HTTPS via `HTTPPerforming`, credentials in `PLAID-CLIENT-ID` / `PLAID-SECRET` headers, never logged),
`PlaidService` (link token, exchange, disconnect, `/transactions/sync` with a per-Item cursor, refresh, balances; no investments,
liabilities or recurring: scope cut), `PlaidSecretStore` (Keychain + in-memory fake), `PlaidTrialLedger` (append-only set of Production
`item_id`s; never decremented), `PlaidController` (UI state), `PlaidLinkPresenting` (the **only** LinkKit seam; tests use a fake).
`CompositeSyncService` runs SimpleFIN and Plaid for launch / pull-to-refresh / background.

- Plaid accounts use the app key `plaid:<account_id>` (`providerAccountId` holds the raw id; `provider` = `plaid`). Plaid
  transactions are keyed (account key, `transaction_id`). **Plaid amounts are negated** on store.
- The sync loop accumulates pages in memory and saves transactions + cursor in ONE save. On
  `TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION` it restarts from the cursor the update started at (max 3 attempts).
- Pending → posted: the posted row inherits merchant / category / review / notes from the pending row named by
  `pending_transaction_id`, then the pending row is deleted.
- Provider conflicts: `AccountOwnership` = owned / superseded / undecided; only `owned` accounts appear in lists and net worth.
- LinkKit 7 via SPM `plaid-link-ios-spm` (`project.yml`). `LinkKitPresenter` is the only file that imports it (`#if canImport(LinkKit)`).
- Tests: `Plaid*Tests.swift` + `Fixtures/plaid_*.json` (fake ids and tokens only), fake HTTP, in-memory SwiftData and secret store.
- Demo mode for screenshots: `docs/screenshots.md`.

## Status and caveats

- The app builds with Xcode 27.2 for the simulator and for devices, and LinkKit's session API is verified against the
  installed LinkKit 7 interface. LinkKit resumes OAuth by itself; the app has no separate Universal-Link resume call.
- Plaid OAuth banks and Apple Wallet need opt-in entitlements that are not checked in (README, "Signing for your own
  device").
- Not verified against live SimpleFIN data: `version=2` support (the client parses v2 but doesn't request it by
  default) and the bridge's maximum date range.
- CI screenshots: `docs/screenshots.md`.
