# AnyFinance — guide for coding agents

AnyFinance is an open-source, local-only personal finance app (GNU AGPL-3.0). It is iOS-first, native SwiftUI, designed for **iPhone Duo** (Apple’s 2026 foldable). It is powered by the user’s own **SimpleFIN Bridge** subscription (read-only) and, from milestone 2, **Plaid** (Trial plan, on-device). There is **no backend and no Supabase**. Everything runs on the device.

Read these before writing code:

- `docs/architecture.md` — **modules, design-system rules, view model vs view, adaptive navigation, data flow. Follow it.**
- `docs/design-spec.md` — screens, navigation (as built: Dashboard / Transactions / Tags / Recurring / Accounts), monochrome visual system, tag-pill palette.
- `docs/plaid-notes.md` — **official Plaid documentation research (November 12, 2026)** with source URLs. Follow those APIs. The no-backend vs official-secret-on-server tradeoff is documented there and is deliberate.
- `docs/splitwise.md` — **official Splitwise API research (November 13, 2026)**: personal API key (Bearer), `create_expense` / `delete_expense` shapes, error formats, leftover-cent rule. Follow it. Milestone 5 lives in `ios/AnyFinance/Services/Splitwise/`; the key is Keychain-only, the Splitwise marker is monochrome (never brand green).
- `docs/financekit.md` — FinanceKit (Apple Wallet) integration, the opt-in entitlement, privacy boundaries, and deletion behavior. Wallet uses the managed entitlement array `["financial-data"]`, which is **not** in the checked-in entitlements file, and stays on-device; never pass its transactions to Splitwise or other remote integrations.
- `docs/iphone-duo-notes.md` — **official Apple documentation research (November 12, 2026)** with source URLs. iPhone Duo post-dates most model knowledge. Follow those APIs and rules. Mark anything unverified. Do **not** hardcode point sizes or safe-area constants.
- Design principles: a monochrome UI, color reserved for tags, and one adaptive layout for iPhone, iPad and the foldable iPhone Duo (`docs/design-spec.md` §3).

---

## Scope (Nov 12, 2026) and architecture rules

The product scope is deliberately narrow: accounts, transactions, tags, recurring expense tracking and budgets. No investments. (Budgets were approved by the owner on December 31, 2026; see "Budgets" below.)

- **Destinations: Dashboard, Transactions, Tags, Recurring, Accounts, Settings.** Settings contains connections, data and Help. **Do not add or claim** Cash Flow, Investments or Liabilities. Budgets, budget amounts and "left to spend" are in scope (December 31, 2026), but no budget screen exists yet: do not add or claim a Budgets destination or budget UI outside a budget UI change that follows the Paper-first workflow. Recurring is computed locally from posted expenses. No Plaid investments/liabilities/recurring endpoints.
- **Don't put logic in views.** Filtering, grouping, "spent vs last month", "% change", date-section headers, top-tag totals live in `@Observable @MainActor` view models (`Features/*/…ViewModel.swift`, pure helpers in `Features/Shared`). A view renders ready-made values. The flow is repository -> `FinanceStore` -> view model -> view. Add a unit test for every new piece of view-model logic (hermetic, `ios/AnyFinanceTests/ViewModelTests.swift`).
- **One design system** (`Design/Tokens`, `Design/Components`). Entry points: `AFColor` / `AFFont` / `AFSpace` / `AFRadius` / `AFLayout`; `TagPill`, `TransactionRow`, `AccountRow`, `Card`, `LineChartCard`, `RangePicker`, `SearchField`. Compact navigation and search use system components. Reuse them; do not build a parallel one, and no raw hex or point sizes in features. Tags always render as `TagPill` (emoji + UPPERCASE bold label in the tag color).
- **One adaptive navigation layer.** `AppState` + the view models are created once in `RootView`, above the compact/regular switch. Both shells (`CompactShell`, `RegularShell`) show the same screens; only chrome differs. Add a screen to both.
- Previews and `-DemoMode` use the same `MockData` / `MockFinanceRepository` (`PreviewData`).

---

## Architecture (local-only)

- **No server, no `supabase/` directory, no Edge Functions, no Deno, no cloud project.** Do not add them.
- The iOS app itself claims the SimpleFIN setup token, stores the access URL, syncs accounts, and persists data.
- **SimpleFIN claim flow** (official protocol):
  1. The user pastes a setup token (Base64). A public reusable demo token is `aHR0cHM6Ly9icmlkZ2Uuc2ltcGxlZmluLm9yZy9zaW1wbGVmaW4vY2xhaW0vZGVtbw==`.
  2. Base64-decode it to a claim URL (it will look like `https://bridge.simplefin.org/simplefin/claim/...`).
  3. `POST` to that claim URL (empty body). **200:** response body is the **access URL**, a URL that already contains HTTP Basic credentials (`https://user:pass@host/...`). **403:** token missing or already claimed.
  4. Store the access URL **only** in the iOS Keychain (see Security).
  5. Fetch data with `URLSession`: `GET {accessUrl}/accounts?start-date=&end-date=&pending=1` (and `version=2` if appropriate). The URL’s user/password are the Basic auth credentials. `start-date` / `end-date` are Unix epoch seconds; `pending=1` includes pending transactions (off by default). Optional `balances-only=1`, `account=`.
- **Persistence:** SwiftData models for institutions (if present in the payload), accounts, balance snapshots, transactions, categories, and rules. **Dedupe and stable identity by SimpleFIN ids** (account id and transaction id are stable per the protocol). Upsert on sync; do not create duplicates.
- **Sync triggers:** app launch, pull-to-refresh, and an optional `BGAppRefreshTask`. Respect SimpleFIN’s **~24 requests per day** cap: track the request count (and timestamps) locally, surface a clear “sync deferred” / last-sync state, and do not hammer the API. Prefer a small number of `/accounts` calls (one per sync) over chatty patterns.
- **Sync work:** parse the `/accounts` JSON, upsert accounts and transactions (deduped by SimpleFIN id), write a balance snapshot per account per successful sync, skip unchanged records when possible.
- Network code and Keychain access live in the app (or a small local Swift package / target). **Never** log the access URL, the password, or the raw setup token.

### Security (non-negotiable)

- The SimpleFIN **access URL contains credentials**. Store it **only** in the iOS Keychain.
- Keychain item accessibility: **`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`**.
- **Do not** sync the item to iCloud (`kSecAttrSynchronizable` must be false / absent).
- **Do not** store the access URL in `UserDefaults`, `@AppStorage`, SwiftData, files, logs, analytics, or git.
- **Do not** commit tokens, access URLs, `.env` files, or Keychain dumps.
- The setup token is one-time (except the official demo token). After a successful claim, do not keep the setup token.

---

## iOS product rules

- **Bundle ID:** `ai.anysoft.anyfinance`. Self-builders change it for device builds (README, "Signing for your own device"); do not commit a personal bundle ID or team.
- **Deployment target:** **iOS 27.2**. **SDK:** iOS 27.2 / Xcode 27.2 (full-screen Duo layout and vertical bars arrived with the 27.1 SDK). This is required for full-screen Duo layout, vertical system bars, and `ReservedRegion`. See `docs/iphone-duo-notes.md`.
- **Project generation:** XcodeGen `ios/project.yml`. Do not check in a generated `.xcodeproj` if XcodeGen is the source of truth; CI runs `xcodegen` then `xcodebuild`.
- **Adaptive shell** (size classes, not device name, not hinge angle, not idiom, not orientation):
  - `horizontalSizeClass == .compact`: native horizontal `ScrollView` paging for Dashboard, Transactions, Tags, Recurring and Accounts, inside one shared `NavigationStack`. Pages follow the finger with native settling/cancellation. One fixed, left-aligned title strip with fading neighboring names and slight parallax (disabled for Reduce Motion). Settings and Search use a native bottom toolbar group, with Search last; Filter and Clear filters use the native top-trailing toolbar on vertical bars; Duo places them at the bottom of the side bar. Search opens a sheet; vertical pulls refresh. Settings opens a sheet above the adaptive shell. No custom tab rail, custom floating buttons, manual entry, or separate Help button. Charts retain inspection and range controls keep horizontal drags local.
  - `horizontalSizeClass == .regular` (inner display, typical unfolded): an **appearance-adaptive bone-white sidebar** (Dashboard / Transactions / Tags / Recurring / Accounts, collapsible **MY ACCOUNTS** groups, Settings). Dashboard uses sidebar | canvas. Transactions uses **sidebar | list**; selecting a transaction opens a native bottom sheet above the current page. Accounts and Tags also use sidebar | list with detail pushed on tap. Sidebar width stays the same. Search is a native `.bottomBar` action in the content navigation stack, never an embedded sidebar field. State is in `AppState`, so folding and unfolding preserve selection.
- Use **system** `NavigationStack`, `NavigationSplitView`, and `.toolbar` so iOS 27.1 can put bars vertically on the side. Give every toolbar item **both a title and an SF Symbol**. Do not build a custom side rail. Compact uses native horizontal paging inside NavigationStack with Settings in a toolbar sheet; let iOS place toolbar actions on Duo.
- **Do not** use `UIScreen.main`, `userInterfaceIdiom`, or interface orientation for layout. Size from the view / `GeometryReader` / `onGeometryChange`. Handle **asymmetric** safe-area insets **per edge**.
- **Paging loops** through Dashboard / Transactions / Tags / Recurring / Accounts in either direction at both widths. `PageCycle` reorders stable page IDs only after the native scroll settles; keep each page's identity and state. Compact neighboring titles loop too. The iPhone supported-orientation setting is portrait-only for the outer display; the Duo inner display ignores that restriction and iPad keeps all orientations. Do not add device or hinge checks.
- **Reserved regions:** prefer system containers. For custom charts, keep content off an **active** `.division` (fold is active only when partially open). Prefer even column counts. `ArrangementView` is for two related panes; never put navigation containers inside it, or it inside a `ScrollView`/`NavigationSplitView`.
- **`onHingeChange` / `UIHingeInteraction`:** optional effects only, never layout or chrome.
- **Visual system:** **bone-white light surfaces** (`#F9F6EE`) with neutral ink and system dark-mode equivalents. Color is used on the 8-hue tag-pill palette (and matching dot) and the Dashboard's spending difference (green below the selected month, orange above it, neutral at equality), tag comparison bars, and the AI toggle's native green On state. Other up/down and status indicators use neutral arrows, weight and words. Light and dark mode, tokens, and typography follow the design spec.
- Screens: **Dashboard**, **Transactions**, **Accounts**, **Tags** (mock data first, then a SwiftData-backed repository). **Settings** with a **Connect SimpleFIN** flow that takes the setup token and runs the claim on-device. Models: `Account`, `Transaction` (several tags), `Category` (a tag, with an emoji; in zero or one `TagGroup`) plus snapshots and rules as needed for sync.

---

## Tests and CI

- Swift unit tests (XCTest or Swift Testing) for:
  - Setup-token Base64 decode → claim URL (including invalid input).
  - Parsing of fixture `/accounts` JSON (accounts, transactions, pending, balances).
  - Upsert / **dedupe by SimpleFIN id** (re-syncing the same fixture must not duplicate rows; updates to amount or name must apply).
  - Rate-limit bookkeeping (24 requests/day).
- Put fixture JSON in the test target (no real credentials). You may use a **redacted** / official-shaped sample; never a live access URL.
- CI (`.github/workflows/`):
  - **iOS workflow:** `runs-on: xcode-27` (not `macos-latest`, which is still macOS 26 / Xcode 26 and cannot build a 27.2 target), select the newest stable Xcode >= 27.2, install XcodeGen, `xcodegen` in `ios/`, `xcodebuild` for the iOS Simulator with `CODE_SIGNING_ALLOWED=NO`. Destination: only iOS 27.2+ simulators; **prefer iPhone Duo**; if none is eligible, fall back to the newest iOS 27.2+ iPhone simulator and echo a clear warning (fold poses and vertical bars not exercised); if there is no eligible 27.2+ iPhone simulator, fail (see Duo notes §2).
  - **Unit-test workflow (or the same workflow):** run the Swift tests on a **macOS** destination (or iOS Simulator) so claim/sync parsing is exercised in CI. There is **no Deno workflow**.

### Snapshot tests

`ios/AnyFinanceTests/Snapshots/` holds the image suite (swift-snapshot-testing, a dependency of `AnyFinanceTests` only; never add it to the app target). It runs with the unit tests in the **AnyFinance** scheme.

- **Standing rule (the matrix):** every snapshot scenario is captured on a normal iPhone, on iPad in portrait and landscape, and on iPhone Duo in every pose: folded outer display (portrait, its only orientation), unfolded inner display portrait, and unfolded inner display landscape. There is no image cap. A scenario skips a canvas only when it cannot exist there (the hidden sidebar has no compact version).
- **Canvases** (`SnapshotCanvas` in `SnapshotSupport.swift`; points). All are rendered inside the folded Duo simulator's test host by a fixed-size, fixed-origin `SnapshotWindow`, with explicit size classes:

  | Canvas (name token) | Size | Width | Bars | Safe-area adjustment (`additionalSafeAreaInsets`) | Window origin |
  | --- | --- | --- | --- | --- | --- |
  | Normal iPhone (`IPhone`) | 466×678 | compact | horizontal, forced | none (top 82, bottom 34; a real iPhone has top 62) | 0, 0 |
  | iPad portrait (`IPadPortrait`) | 1032×1376 | regular | horizontal, forced | top −50 → top 32 (as on a real iPad); bottom unadjusted, 34 from the folded Duo host (a real iPad has 20) | x = 0, y = screen height − 1376 |
  | iPad landscape (`IPadLandscape`) | 1376×1032 | regular | horizontal, forced | top −50 → top 32 (as on a real iPad); bottom unadjusted, 34 from the folded Duo host (a real iPad has 20) | x = 0, y = screen height − 1032 |
  | Duo folded, outer portrait (`DuoFolded`) | 466×678 | compact | native vertical side bars | none (top 0, bottom 34, trailing 84) | 0, 0 |
  | Duo unfolded, inner portrait (`DuoUnfoldedPortrait`) | 669×951 | regular | horizontal, forced | none (top 82, bottom 34, as on the device) | x = 0, y = screen height − 951 |
  | Duo unfolded, inner landscape (`DuoUnfoldedLandscape`) | 951×669 | regular | native vertical side bars | none | x = screen width − 951, y = 0 |

  - The folded host's insets are top 82, bottom 34 with horizontal bars. The iPad adjustment (top −50 only) gives the iPad canvases top 32, as on a real iPad; their bottom stays at the folded Duo host's 34 instead of the iPad's 20, because a negative bottom adjustment has no effect there (the inset stays 34). A capture fails if the hosted view does not end up with top 32, bottom 34. The iPhone canvas is deliberately **not** adjusted (it would need top −20), so the two iPhone baselines that predate the matrix stay pixel-identical; changing that means re-recording every iPhone image.
  - **Window shifts:** iOS anchors floating bars to the **screen's** edges (the folded Duo host: 466×678), not the window's, so a canvas larger than the screen is moved until the edge that carries its bars meets the screen's (`SnapshotCanvas.windowOrigin(screenSize:)`). A canvas that fits the screen (iPhone, Duo folded) stays at 0, 0, so those baselines are unaffected.
    - **Up, for every canvas taller than the screen** (iPad portrait, iPad landscape, Duo unfolded portrait): y = `screen height − canvas height`, so the window's bottom edge meets the screen's. At y = 0 the floating bottom toolbar (Settings and Search) is drawn at the screen's bottom edge (y = 678), partway up the image; shifted, it sits at the canvas bottom, as in a real iPad or unfolded-portrait capture. The safe-area insets do not change (iPad stays top 32, bottom 34).
    - **Left, for Duo unfolded landscape only:** x = `screen width − canvas width`. Duo anchors native vertical side bars to the screen's trailing edge (x = 466 when folded), so on a 951-point canvas they would land mid-image, over the content. The result matches a real unfolded-landscape capture, except that the upper side-bar buttons sit about 50 points lower (they follow the folded outer display's status cluster). Never move them with safe-area changes: that breaks the content layout.
- **Scenarios** (`SnapshotScenario`): Dashboard light, Dashboard dark, Transactions (sidebar shown), Tags, the Add to Splitwise sheet with Recent people first, the transaction sheet and the Filters sheet (both presented as real sheets over Transactions, so their bars are the sheet's own horizontal ones) and Settings → Plaid before setup (row icons in neutral ink), each on all 6 canvases; Transactions with the sidebar hidden on the 4 regular-width canvases. **52 images** (8 × 6 + 1 × 4); `matrixCoversEveryScenarioOnEveryCanvas` pins the count. Tests are parameterized over the canvases (`@Test(arguments:)`, serialized): a new canvas is one `SnapshotCanvas` case, a new scenario is one `SnapshotScenario` case plus one test, and its baselines for **every** applicable canvas are recorded with it.
- **Names:** `snapshot.<scenario><Canvas><Appearance>.png`, with scenario `dashboard`, `transactions`, `transactionsSidebarHidden`, `tags`, `splitwiseSheetRecentPeople`, `transactionDetailSheet`, `filterSheet` or `plaidSettings`, the canvas token from the table, and `Light` or `Dark`: for example `dashboardIPadLandscapeDark`, `transactionsSidebarHiddenDuoUnfoldedPortraitLight`. Seven baselines that predate the matrix keep their old names so the files stay untouched (`SnapshotScenario.legacyNames`): there `Compact` means Duo folded and `CompactHorizontalBars` means the normal iPhone (`dashboardCompactLight`, `dashboardCompactDark`, `dashboardCompactHorizontalBarsLight`, `transactionsCompactLight`, `transactionsCompactHorizontalBarsLight`, `tagsCompactLight`) and `splitwiseSheetRecentPeopleLight` is Duo folded. New images always use the scheme.
- **Deterministic by construction:** demo data only (`AppEnvironment.demo(now:calendar:)`, in memory, offline, no Keychain), one pinned clock (**Tuesday, December 15, 2026, 10:00 America/Los_Angeles**, Gregorian, `en_US`) passed to `MockData` and every view model through `RootView(appState:now:calendar:locale:)`, the fixed canvases above with explicit size classes, text size and color scheme, at 2x. A new view that shows a date must take it from its view model, never from `Date()`, `Calendar.current` or an unparameterized `.formatted()`. Amounts use the simulator's region, so the suite requires English (United States).
- **Baselines:** `ios/AnyFinanceTests/Snapshots/__Snapshots__/AppSnapshotTests/*.png`, checked in. They are tied to the simulator and OS they were recorded on: **iPhone Duo, iOS 27.2**, freshly booted and **folded** (closed, portrait: the simulator's default pose). Duo places toolbars differently when unfolded or rotated, and that changes these images, so fold it first (`scripts/vendor/hinge/hinge close`) if it was unfolded. Do not compare or record on another device, OS or pose.
- **Run:** `xcodebuild test -project AnyFinance.xcodeproj -scheme AnyFinance -destination 'platform=iOS Simulator,name=iPhone Duo,OS=27.2' CODE_SIGNING_ALLOWED=NO`. A missing or different baseline fails the test; nothing is recorded silently.
- **Re-record** after an intended UI change: set `ANYFINANCE_RECORD_SNAPSHOTS=1` for the test run. With `xcodebuild`, prefix it: `TEST_RUNNER_ANYFINANCE_RECORD_SNAPSHOTS=1 xcodebuild test …` (xcodebuild forwards `TEST_RUNNER_<NAME>` to the test runner as `<NAME>`). The recording run reports each snapshot as a failure by design; run again without the variable to confirm it passes. Open every changed PNG and review it before committing; never re-record to make an unexplained difference go away.

---

## Conventions

- Swift, SwiftUI, SwiftData. Clear module boundaries: design system, models, SimpleFIN client, Keychain store, sync service, repository, views.
- Prefer small, testable types for claim, parsing, and dedupe (pure functions / actors) so tests do not need a live UI or a real Keychain.
- Commit messages: concise, imperative. Never commit secrets, `.DS_Store`, or generated `xcuserdata`.
- If you are unsure about a Duo API or dimension, read `docs/iphone-duo-notes.md` and mark `[UNVERIFIED]` rather than inventing it.


---

## Milestone 2 — Plaid (on-device, Trial)

Read `docs/plaid-notes.md` before writing Plaid code. Highlights:

- **No backend.** The user enters their own Plaid `client_id` and `secret` in Settings. Store them **only** in the Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, not iCloud-synced). Same for each Item's `access_token` (keyed by `item_id`). Never in the repo, UserDefaults, logs, or debug dumps. This contradicts Plaid's official "secret stays on a server" rule; the tradeoff is documented in the notes.
- Call Plaid HTTPS APIs with `URLSession` via the existing `HTTPPerforming` door (tests inject a fake; CI never hits the network). Hosts: `https://sandbox.plaid.com` and `https://production.plaid.com`. TLS 1.2, no certificate pinning.
- **LinkKit 7** via SPM **`https://github.com/plaid/plaid-link-ios-spm`** (not the 1 GB main repo), product `LinkKit`. Isolate behind a protocol so unit tests do not import or present Link. Session-based SwiftUI API: `Plaid.createPlaidLinkSession` + `LinkTokenConfiguration`.
- Flow: `/link/token/create` (include `redirect_uri`, `products: [transactions]` only; no optional products) → Link → `public_token` → `/item/public_token/exchange` → Keychain `access_token`. Update mode: `/link/token/create` with the existing `access_token` (no `products`) for `ITEM_LOGIN_REQUIRED`; the access token does not change.
- **`/transactions/sync`** with a **cursor persisted per Item**. Handle `added` / `modified` / `removed`, pagination + `TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION` (restart the loop from the first-page cursor). **Negate Plaid amounts** (Plaid positive = money out; our model is SimpleFIN: positive = money in). Map `personal_finance_category` to existing categories. Pending→posted must not double-count; preserve user edits.
- Pull-to-refresh: `/transactions/refresh` then `/transactions/sync` (long timeout, 30s+ possible). No webhooks — poll on launch / refresh / BGAppRefresh.
- Ingest `/accounts/balance/get` (balances + a snapshot per account) into SwiftData. **Scope cut (Nov 12, 2026): no investments, liabilities or Plaid recurring endpoints.** Brokerage accounts are ordinary accounts with a balance. `/item/remove` on disconnect (does **not** free a Trial slot).
- **Trial:** The app assumes 20 Production connections (the allocation observed on a Trial-plan Dashboard on November 15, 2026); removal does not free a lifetime slot; Sandbox does not count. Show an Items-used counter and **confirm before** linking a new Production Item. Block at 20. The Dashboard count is authoritative; public docs may describe a different allocation.
- **One provider per account** (`simplefin` | `plaid`). If a new Plaid account matches an existing SimpleFIN account (institution + mask/name), let the user pick which provider owns it; never double-count in net worth.
- **OAuth:** The default redirect is `https://anysoft.ai/anyfinance/plaid/oauth`, which only returns to the maintainers' signed build. Universal Links need the Associated Domains entitlement (`applinks:<domain>`), which is **not** in the checked-in entitlements file; self-builders host their own `apple-app-site-association` and add it (`docs/plaid-notes.md` §9). Custom URL schemes are not allowed. LinkKit handles OAuth return automatically; retain the same session until completion. Host Link above the Settings sheet.
- **Design:** bone-white light surfaces, neutral ink, and system dark-mode equivalents. Keep CI on `xcode-27`, iPhone Duo iOS 27.2, deployment target 27.2.
- Tests: fixture JSON, fake HTTP, in-memory SwiftData, fake Keychain. Never hit the network.

## Milestone 3 — on-device AI categorization

Read `docs/ai-categorization.md` (official Apple Foundation Models research for iOS 27.2, plus an Implementation section) before touching this. Highlights: `SystemLanguageModel.default` only (no Private Cloud Compute, no network, never `.contentTagging`); `LanguageModelError`, not the deprecated `GenerationError`; runtime `DynamicGenerationSchema` so the model can only pick the user's tags; `TransactionCategorizer` is the seam (tests use a mock, demo / "AI off" use `UnavailableCategorizer`); `MerchantNameNormalizer` groups AI requests (display names stay `MerchantNameCleaner`); `CategorizationPipeline` automatically tags only new imports without a matching rule (including new provider-tagged rows), when enabled. There is no automatic historical backfill. Settings → Rules → Retag all with AI requires explicit destructive confirmation and may replace manual tags, but always skips current rule matches. Both modes use only existing tags and recheck rules, tag IDs and transaction revisions before writes. AI tags (one to three) use `.suggestion`; invalid/empty results leave current tags intact. Manual edits affect exactly the selected transaction. Never learn or apply implicit merchant profiles: repeated tagging must use explicit rules. Legacy memory records/provenance remain only for schema compatibility; automatic `.memory` writes are rejected. Milestone 4 (account settings, multiple tags, tag groups) is summarized in `docs/architecture.md`; say "tag", not "category", in user-visible text.

### M2 implementation notes

- Code: `ios/AnyFinance/Services/Plaid/` (client, service, secret store, trial ledger, Link seam, controller), `Data/Persistence/Plaid*.swift`. Transactions + balances only (no recurring, investments or liabilities).
  `LinkKitPresenter` is the only type that imports LinkKit (`#if canImport(LinkKit)`); its session API is verified against the installed LinkKit 7.4 public interface and signed build.
- Plaid account keys are `plaid:<account_id>`; the provider's own id is `providerAccountId`. Only `owned` accounts show and count.
- `AnyFinance.entitlements` is checked in **empty** so automatic signing works for any developer team. FinanceKit (`com.apple.developer.financekit` = `["financial-data"]`) and Associated Domains (`applinks:<domain>`) are opt-in local edits documented in the README, `docs/financekit.md` and `docs/plaid-notes.md`; never commit them. Without them Wallet reports unavailable and Plaid OAuth banks cannot return to the app. CI builds without code signing.
- Demo mode (`-DemoMode`, `-ForcedSizeClass`, `-DemoScreen dashboard|transactions|transaction-detail|accounts|accounts-net-worth|tags|settings`, Debug builds only) exists for CI screenshots: `docs/screenshots.md`. It must stay fake-data-only and go through `MockData`.

### November 13 presentation updates

Accounts has no net-worth hero/chart/timeframe controls; use a flat grouped list with account/institution text and aligned balances. Tags has compact month trends (overview and per-tag detail), independent spend bars, and collapsible group headings whose state lives in AppState. The dashed month label opens a shared comparison picker on Dashboard, Tags and tag detail. A half-second hold triggers one selection haptic. Scrubbing past today shows only the historical point, amount and date. Quick swipes still scroll or page. Minimize padding below page titles while retaining 44-point tap areas. Settings → Rules supports create/edit/delete, exact/contains matching, target tags, matching-transaction previews, and optional immediate application. Manual tag sets (including No tags) are protected. Edits retain priority; deletion retains existing assignments. Transaction lists share Recent transactions' inline layout, with stacked content at accessibility text sizes.

### Navigation and transaction simplification

All regular destinations use two columns with the same sidebar width. Show AnyFinance at the sidebar top inside safe-area-respecting padding. `AppState.navigationPath` is shared by both shells for account/tag details. `selectedTransactionID` opens a bottom sheet above the current page; dismissing it returns there. Do not switch to Transactions when opening from Dashboard, a tag, an account or search. Direct tag taps in rows and detail open the flat multi-select picker (no search/groups/Change button). No review state, dots, counts, checkbox, confirmation action, or review filter remains. Merchant text has one Dynamic Type-scaled base size (14.5 pt), without minimumScaleFactor. Tags have smaller visual pills. Transaction rows use a 28-point minimum with no extra row gaps; accessibility text sizes keep the larger stacked layout. The tag picker has compact choices and opens at the large detent so all normal-sized tag choices are visible; long lists and accessibility sizes remain scrollable. Transactions and Tags use the compact list/row styles; no extra afPlainRow vertical insets. Tags have no separators and include group comparison bars. Compact layouts with horizontal bars (a normal iPhone) use a 16-point trailing gutter matching the leading one; layouts with Duo's vertical side bars add no trailing gutter, because the side bar's control region supplies it.

Tag and group list labels use 32-point rows (44 at accessibility text sizes), with 4-point comparison bars and reduced group spacing. Tag flows use 4-point gaps. Tag rows have no swipe actions; edit/delete is available from the long-press menu or detail editor.

Transaction sheets align Pending above the trailing amount. Long merchants wrap on the left while the amount stays on the first baseline. Place the account chip below the merchant and the type picker below the amount, followed by directly editable tags. Use spacing to group details without dividers. Put notes below the original description, omitting the description if blank or identical to the merchant. Keep Delete transaction, Create rule and Splitwise in the native toolbar. Dashboard Tags/Groups preserves its heading, control widths and ranking-area height to prevent scroll jumps. The pager has a fixed 16-point fade just beyond the trailing content edge, within the native safe area, with no animated overlay. Keep the Dashboard chart aligned with the summary’s leading gutter so its first day stays outside the neighboring page’s fade.

Navigation titles must not minimize: set `toolbarMinimizationBehavior(.never, for: .navigationBar)` on regular roots and pushed details. Both widths use `PrimaryPager` for the four main destinations; the expanded sidebar remains in place and its AnyFinance brand scrolls with its content. With horizontal bars at regular width, align the scrolling brand to the page title using the measured top inset and use 20-point content gutters. Compact and vertical-bar layouts keep the 16-point leading gutter and native trailing inset. Pager masks soften both horizontal edges and the top of vertically scrolled content without changing layout or washing out resting headlines. Tag-group actions use a long-press context menu, with no ellipsis button.

Dashboard and Transactions share `AppState.transactionFilter`. The native Filter action opens an explicit Apply/Cancel draft for name, inclusive absolute amount range, posting status, type, tags, groups, accounts and inclusive dates. Conditions intersect; choices within tags/groups/accounts are OR. Filter all dashboard sections, including both chart months, with the same predicate; Recent transactions → View all preserves the selection. Invalid text/ranges cannot apply. Reset edits the draft; Clear filters clears the shared selection.

Native page toolbar actions use a separate destination state with a 0.25-second smooth animation, disabled for Reduce Motion. Keep the pager selection transaction interactive; do not wrap swipe-driven page selection in an animation just to animate toolbar changes. The shell owns tag management actions at both widths.

Opened layouts with vertical native bars use `afPinnedPageTitle`: a fixed 44-point heading above content, with no reserved native title row. Horizontal-bar layouts retain native inline titles. The same modifier on account/tag details prevents title jumps. Settings and Search share the native bottom toolbar at both widths; the left sidebar has no Settings/sync footer. Clear filters appears immediately beside Filter only while the shared filter is active; do not add a filter summary above content. The sidebar selection background interpolates measured row anchors from the pager’s fractional scroll position, and sidebar taps animate paging. Reduce Motion uses discrete selection.

Account details use a flat plain list with shared content gutters. The account name appears once in the pinned/navigation title. Opened content headings share the sidebar brand’s 16-point top inset within the existing compact header height. Avoid zero-inset hero content in an inset-grouped section: its rounded mask clips the leading text and update line.

Transaction detail has a native Create rule toolbar action. It opens the existing rule editor above the transaction sheet, prefilled with an exact merchant match (bank description if the merchant is empty). All current tags are preselected; rules assign the complete chosen set. The shared expanded tag picker supports selecting multiple tags. Cancel/Save returns to the same transaction and originating page. The existing preview and optional Apply to existing transactions behavior remain shared with Settings → Rules.

Rules persist ordered tag sets while retaining the original single-tag storage column for older stores. Rule applications record the rule ID and title on every tag assignment. Transaction details show Applied rule and open its editor when it still exists; deleted rules retain their saved title, and legacy assignments without attribution show a generic label. Manual edits clear attribution. Deleting one target tag keeps a rule’s remaining targets; deleting its last tag removes the rule.

### SimpleFIN removal and account-scoped rules

SimpleFIN disconnect removes its saved access and imported accounts, transactions, balance snapshots and local transaction metadata, including hidden duplicates. Other providers and user-created tags/groups/rules/merchant memory stay. Reject stale SimpleFIN responses with the data-store sync generation. Reload visible data and provider conflicts immediately. Legacy disconnected imports can be removed with the same action.

Rules may select one or more accounts/cards; no selection means all accounts. Merchant/description and account conditions intersect, while selected accounts are OR. Existing saved rules migrate with an empty account list. Create rule from a transaction prefills its account and complete tag set. Preview, historical application and all three provider imports use the same account-aware RuleEngine. Keep unavailable account IDs after disconnect so a restricted rule cannot silently broaden.

Settings is a navigation overview with compact native rows: Connections = Plaid, Apple Wallet, SimpleFIN (in that order); Tools = Rules, Splitwise; Other = About. Every row pushes its own screen in the existing Settings navigation stack. Rules opens the editable rule list directly, with AI controls below. About holds Help, Privacy policy and Storage & reset. No dropdowns or pull-to-refresh hint text. Use compact `afSettingsRow` / `afSettingsList` spacing while retaining native tap targets and Duo toolbar placement.

### Settings, rules and notes — November 15

Use `SettingsSection` with `afSettingsList`/`afSettingsRow` for flat, separator-free settings; retain 44-point controls. Headers and footers are content rows sharing the same gutter. Do not use inset-grouped sections here: their rounded masks clip edge-aligned text and their native header inset misaligns headings. Plaid has distinct Connections and Options sections; each bank opens its status page, where Disconnect is a plain destructive row. Rules have no editable names: choose an account/card, title/description condition, or both, then tags. Empty title is valid only with at least one account, never an unrestricted match-everything rule. Previews include dates; rules preserve manual tags. Transaction notes sit below Original description and save explicitly through view model → store → repository; sync preserves notes.

Rules start newest first. Native drag handles persist an explicit priority; the top matching rule wins, manual tags stay protected, and edits keep priority. RuleDraft exposes Account/card, Title or Both; Title match precedes the text field. Saved filters live locally in SavedFilterStore, each have a native shortcut beside Filter at both widths, and remain manageable through the Filter sheet. Do not add a single aggregate Saved filters toolbar button or duplicate the shortcuts in the left navigation panel. Loading into the editor is a draft; Save & apply is explicit. Settings precedes Search in the native bottom toolbar (Search lowest on Duo); Filter/Clear filters use topBarTrailing on Duo. Keep the compact pinned heading without reserving an extra empty native title row.


Transaction type and tags are separate. Type is editable in transaction details through the store/repository; manual choices survive sync via `TransactionRecord.kindIsUserSet`, including Plaid pending replacement. A type edit never changes the amount or tags. Transfers use a small inline opposing-arrow symbol beside their amount, with transferred-in/out accessibility labels; never render Transfer as a tag pill. Untagged rows show no tag pill or empty tag button. Details offer a plain Add tags action; the picker retains No tags for clearing the selection.

No tags in Tags or Dashboard opens `DetailRoute.untaggedTransactions` above the current page. Its list includes every transaction with an empty tag set, all dates/types, with no recent-row cap or dashboard filter. Keep the bucket available even when only income, transfers or older transactions are untagged. Tag edits update the list immediately.

Hidden accounts retain their imported history in `FinanceStore.allTransactions`. Use `store.transactions` for displayed lists, account activity, search, tags and spending; it excludes hidden accounts immediately and after reload. Storage counts, tag-deletion counts and rule application use all stored history. Rule previews keep hidden rows out of the visible examples and disclose their count when applicable. Hiding never deletes data or stops sync; unhiding restores the saved transactions.

Do not bind TransactionsListView to selectedTransactionID. Transactions open in a modal, so the list needs no selection highlight. Observing the modal selection in the list rebuilds all date sections and rows during dismissal; keep that dependency at the sheet presenter.

Transaction sheets have a native destructive Delete transaction action with confirmation. Deletion persists before the UI removes the row or closes its sheet; failure keeps both intact. Delete transaction records, notes, tags and local Splitwise links, without calling the bank or deleting a remote expense. TransactionDeletionRecord retains only composite bank/account identities to suppress reimport; all three importers consult it. Plaid pending/posted IDs carry the deletion forward. Never guess identity from merchant/amount. Provider data removal and full reset remove the corresponding deletion markers; Wallet account revocation removes its markers too.

### Paper audit fixes: sheets, form icons, bottom-bar clearance

Every sheet's `NavigationStack` takes `.afSheetHorizontalBars()` (`Design/Components/SheetBars.swift`), so sheets keep horizontal top and bottom bars on Duo while the app underneath keeps its vertical side bars; add it to any new sheet. `afSettingsList` and `afGroupedList` apply `AFMonochromeIconLabelStyle`: `Label` icons in rows are `ink.primary` (`ink.tertiary` when disabled), including destructive rows, whose title keeps the role's color; do not tint row icons. The Dashboard reserves space after its last section from measured insets (`AFLayout.bottomBarClearance`, fed by `pageBottomBarRegion` from `PrimaryPager`), so the content can rest above the horizontal floating bottom bar; nothing is added next to vertical side bars and no bar height is hardcoded.

### Keyboard commands

Menu-bar commands and hardware-keyboard shortcuts live in `ios/AnyFinance/Keyboard/` (`docs/architecture.md`, "Keyboard commands"; mapping in the README). Keep the decisions in the pure `KeyboardCommand.swift` (command, key, resolver, effect) with tests in `KeyboardCommandTests.swift`; the `Commands` and the focused-scene modifier only render and apply them through `AppState`. Never give a command a shortcut the system menus use (`KeyboardShortcutSpec.systemReserved`: Command-F, Command-comma and the rest), because iPadOS disables the app's duplicate. Control-Command-S stays on the root sidebar toolbar button only, never also a menu command. While a sheet or alert is presented, every command except Sync Now is disabled; do not dismiss sheets from a shortcut. Commands add no visible UI, so snapshots do not change.

## Budgets (approved December 31, 2026)

Budgets are in scope: a monthly limit per tag, per tag group, and an optional overall monthly limit, with spent, remaining ("left to spend") and percent used. Investments, cash flow and liabilities stay out of scope. Part 1 (AF-B23) is the data layer only; there is no budget UI, alert, widget or App Intent yet.

- **Model.** `Budget` (`Models/Budget.swift`): `BudgetTarget` is `.overall`, `.tag(CategoryID)` or `.group(TagGroupID)`, with one budget per target; `amount` is a positive monthly limit and applies to every calendar month. Like the spending totals, budgets are currency-agnostic. `Budget.validate` is the single validation policy (positive bounded amount, existing tag or group, no second budget on a target); `FinanceStore` and `FinanceDataStore` both run it.
- **Rollover is modeled, not implemented.** `Budget.rollsOver` defaults to false and nothing reads it: every month starts from the full limit. Do not apply rollover, alerts, widgets or budget App Intents without their own backlog item.
- **Persistence.** `BudgetRecord` is registered in `AppSchema.models`. It is an additive model whose attributes all have defaults, so existing stores open unchanged with no budgets; there is one container and one `FinanceDataStore` actor, so no other context needs a change. Writes go `FinanceStore.saveBudget` / `deleteBudget` → repository → `FinanceDataStore+Budgets`, persisting before publishing. The demo `MockFinanceRepository` stores no budgets (protocol defaults).
- **Deletion and reset.** Deleting a tag deletes its budget; deleting a group deletes the group's budget and keeps its tags' budgets. Budgets are the user's own data, like tags, groups and rules: provider disconnects, SimpleFIN removal and Storage & reset (clear imported data) keep them.
- **Calculator.** `BudgetCalculator` (`Features/Shared/BudgetCalculator.swift`) is pure and takes the month, calendar and data as parameters. It reuses `SpendingMath`, so a budget always agrees with the Dashboard and Tags totals: only regular outflows count; income, transfers and regular credits (refunds) count for nothing, so a refund does not give budget back; a transaction with a tag excluded from spending counts toward no budget, the overall one included; pending counts; hidden accounts are left out (pass `store.transactions`). A transaction counts in full under each of its tags (there are no split amounts), once per group and once overall, so budgets overlap and are never added together. A month is the calendar month `[start, end)` in the supplied calendar's time zone. A budget whose tag or group no longer exists is omitted.
- **Design rule for the future budget UI.** Black-and-white, like the rest of the app: the only color on a budget is its tag's own color (the `TagPill` and matching dot or bar). Never use red, green, yellow or orange status colors for on track, near the limit or over; say it with words, weight and neutral fills. The Dashboard spending-difference green/orange stays where it is and is not a budget status color.
- Tests: `BudgetCalculatorTests.swift` (pure) and `BudgetPersistenceTests.swift` (in-memory SwiftData, migration from a store created without `BudgetRecord`).

## Paper-first UI workflow

Any UI change — new screen, sheet, layout tweak, navigation change, or visual polish — follows this order without exception:

1. **Design in Paper first.** Update the shared AnyFinance Paper file before writing SwiftUI code:
   - Paper file: `https://app.paper.design/file/01MB6ZWRYM19HBKRXC1NQ0E72C`
   - Pages: `iPhone` (402×874), `iPhone Duo — Folded` (466×678), `iPhone Duo — Unfolded` (669×951 portrait & 951×669 landscape), `iPad` (1032×1376 portrait & 1376×1032 landscape), and `Design System`.
   - Every affected screen or sheet must be designed across **all** applicable device variants: regular iPhone, iPhone Duo folded (portrait), iPhone Duo unfolded (portrait and landscape), and iPad (portrait and landscape).
2. **Cross-model design review.** Have the Paper design reviewed by a **different model** from the one that will build the SwiftUI change (for example, if Claude Code builds the change, Codex or another OpenAI model reviews the Paper screenshots and artboards; if an OpenAI model builds it, Claude reviews). Resolve every review finding in Paper before coding.
3. **Build in SwiftUI.** Implement the approved Paper design, keeping the warm bone-white black-and-white visual system (color only on tags and the spending delta).
4. **Verify against Paper before merging.** Capture simulator screenshots across the full 6-variant device matrix (iPhone, iPhone Duo folded, iPhone Duo unfolded portrait & landscape, iPad portrait & landscape) and run the snapshot test suite (`AppSnapshotTests`). Confirm every built screen matches its Paper artboard before merging.
5. **Keep Paper as the source of truth.** Whenever any UI changes, update the AnyFinance Paper file in the same change cycle so Paper never drifts behind `main`.
