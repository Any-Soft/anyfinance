# AnyFinance architecture

Native SwiftUI, local-only (no backend), iOS 27.2, built with XcodeGen (`ios/project.yml`). The primary pages are Dashboard, Transactions, Tags, Recurring and Accounts. Settings opens in a sheet.

## Layers

```
Models/          value types: Account, Transaction, Category (a "tag"), BalanceSeries, typed IDs
Data/            FinanceRepository (protocol) -> MockFinanceRepository (demo) | SwiftDataFinanceRepository (synced)
                 FinanceStore (@Observable, the one app-wide read model) ; Persistence/ (SwiftData, FinanceDataStore actor)
Services/        SimpleFIN/ (claim, client, parser, rate limiter, Keychain) ; Plaid/ ; Wallet/ ; SyncService ; ConnectionController
Design/          Tokens/ (AFColor, AFFont, AFSpace, AFRadius, AFLayout, TagColor, AFSymbol) ; Components/
Features/        Dashboard  Transactions  Tags  Recurring  Accounts  Search  Settings  Shell  Shared
Keyboard/        KeyboardCommand (pure: commands, key mapping, resolver, effects) ; KeyboardCommands (menus, focused scene)
App/             AnyFinanceApp, AppEnvironment (composition root), AppState, FeatureModels, DemoMode
```

Dependencies point down: views -> view models -> store/models. `Design/` knows tokens and plain display models, never
the store. `Features/Shared` holds the pure logic several features share.

## Data flow

```
 repository  ->  FinanceStore  ->  ViewModel  ->  View
 (Mock or        (@Observable:      (@Observable   (renders what it is
  SwiftData)      accounts,          @MainActor;    given; no logic)
                  transactions,      reads store
                  categories,        + AppState)
                  net-worth history)
```

- `FinanceStore` loads through a repository and is swapped between demo data and synced data by `ConnectionController`.
  It lives above everything (owned by the App), so a fold never reloads it.
- A **view model** takes `FinanceStore` and `AppState` (plus injectable `now`, `calendar`, `locale`) and exposes
  ready-to-render values: sections with caps headers, row models, "spent vs last month", "% change", top tags,
  account groups. Because they read `@Observable` state inside a view's `body`, SwiftUI tracks them automatically.
- **Views** read a view model from the environment and draw. They do not filter, group, sum, format dates or compute
  percentages. If a `body` needs an `if` on data, the view model should have produced the answer.

### View models

| View model | Owns |
|---|---|
| `DashboardViewModel` | monthly spending against a selected earlier month, recent transactions by date section, top tags, section-link navigation |
| `TransactionsViewModel` | filtered + searched list grouped by caps date, `TransactionDetailModel` |
| `AccountsViewModel` | groups by type, balances, net worth, collapse state, `AccountDetailModel` |
| `TagsViewModel` | `TagsOverview` (every tag and group with this month's and the comparison month's spend), `TagDetailModel` |
| `SearchViewModel` | global search results (accounts, transactions) |

Shared pure logic (all unit-tested, no UI): `DateSectionTitle` (`TODAY` / `YESTERDAY` / `THU` / `FEBRUARY 26`),
`TransactionSectioner`, `SpendingMath` + `MonthlySpending`, `NetWorthSummary`, `CategorySpend`, and the row-model
builders in `RowModels.swift`. `ActivityTotals` keeps regular outflows and positive Income deposits separate.
`AppState.spendingMetric` defaults to Net and survives folding. Net spending subtracts income from spending.
A negative value represents a surplus, shown with a plus sign except in the two totals above the Tags list chart,
which are unsigned for every metric (`TagMonthTotal.displayAmount`). Rankings and bar lengths use the absolute amount.
The month-to-date interval includes today and excludes midnight tomorrow. Pending transactions count.
Regular credits, transfers, hidden accounts and transactions with an excluded tag contribute to neither total.

All view models and `AppState` are created once in `RootView`, above the compact/regular switch
(`FeatureModels`), and injected into the environment.

## On-device categorization (milestone 3)

Manual tag edits affect exactly the selected transaction. Explicit rules run during import or when the user chooses historical application. On-device AI fills remaining untagged rows when enabled. Provider and manual assignments stay protected. Merchant normalization groups AI requests; it does not learn from manual choices. Legacy merchant profiles and `.memory` provenance remain readable for compatibility, but the pipeline never reads the profiles and persistence rejects automatic memory writes.

```
 sync → explicit rules → optional AI suggestions → reload
 manual tag edit → FinanceStore → repository → selected transaction only
```

- `Services/Categorization/`: `TransactionCategorizer` (protocol), `FoundationModelsCategorizer` (the only FoundationModels
  import), `MerchantNameNormalizer`, `CategorizationPipeline`, `CategorizationController` (`@Observable`, Settings progress),
  `CategorizationPreferences`. `Models/CategorySource.swift` holds `CategorySource` and `CategoryPolicy`.
- Persistence: `MerchantMemoryRecord`, `TransactionRecord.categorySourceRaw` (defaulted, lightweight migration);
  `FinanceDataStore` stays the only writer and re-checks `CategoryPolicy` on every automatic write.
- UI: AI tags are applied directly with source metadata retained internally. Every transaction tag opens the same flat multi-select sheet. There is no review state, queue, badge, confirmation control, or review filter.
- Background refresh runs a bounded, fail-soft AI step when enabled. Demo and previews never call the model.

## Apple Wallet / FinanceKit

`WalletClient` isolates Apple's framework behind Sendable DTOs; `FinanceKitClient` implements it on eligible physical devices. `WalletService` is the third `CompositeSyncService` provider. `WalletController` owns the explicit consent flow, connection status, source conflicts, and disconnect controls in Settings. A Wallet-only connection selects the synced repository even when empty.

`FinanceDataStore+Wallet` commits history tokens and data together, preserves user edits, handles removed transactions/accounts, and namespaces provider keys with `wallet:`. `WalletStateRecord` uses a session ID to reject stale writes after disconnect or erase. Permission is rechecked before and after a sync; revoked access purges Wallet imports when detected. Full disconnect also restores another provider that Wallet had superseded.

Wallet data stays on-device: Splitwise actions are gated before presentation, and manual Wallet tagging does not create merchant-memory profiles. Local rules and Foundation Models tagging still work. Simulator builds report this connection unavailable. See `docs/financekit.md` for approval, signing, privacy, and validation details.

## Account settings, multiple tags, tag groups (milestone 4)

- **Account overrides.** `AccountRecord` keeps `providerName` (always refreshed by sync) next to `name` (follows the provider until `nameIsUserSet`), `typeIsUserSet`, and `isHidden`. Sync never overwrites a user value; `FinanceDataStore+Accounts` and `FinanceStore` do the writes (memory first, then disk, like `setTags`). `AccountType` gained `checking` and `savings`, which share the Depository section (`AccountType.section`; `AccountGroup` groups by section). Changing type across the liability boundary re-signs the balance and that account's history (`AccountSign`); a provider's unsigned figure for a user-typed liability stays "owed". Hidden accounts leave net worth, the net-worth history and the default lists, and are listed under **Hidden** on the Accounts screen. Settings is a sheet (`AccountSettingsView`) opened from the account detail toolbar and a context menu on the Accounts rows and the sidebar.
- **Multiple tags.** A transaction's tags are join rows (`TransactionTagRecord`: transaction key, tag id, source, order). The domain `Transaction` has `tags: [TaggedAssignment]` (+ `tagsAreUserSet`, `primaryTagID`, `tagSource`). The legacy `TransactionRecord.categoryID` is copied into a join row once (`backfillTagAssignments`) and cleared. Rows show up to two `TagPill`s then a neutral "+N" (`TagCluster`, `TagPillLayout`), giving pills up (one + "+N", then "+N") before anything wraps. The detail lists all of them (`TagFlow`). The picker (`TagPickerSheet`) is a concise flat multi-select sheet with no groups or search; creation stays in Tags management.
- **Tag groups.** `TagGroupRecord` (id, name, order) and `CategoryRecord.groupID` (zero or one group). Deleting a group ungroups its tags. The Tags screen lists tags under collapsible group headings (`AppState.collapsedTagGroups`); groups are edited with alerts and `ManageGroupsSheet` (reorder / delete), tags with `TagEditorSheet`. Existing tags start ungrouped; only demo data is grouped.
- **Honest totals.** A transaction counts in full under each of its tags (`SpendingMath.byTag`) and once per group (`byGroup`), so tag and group rows overlap and are never summed; the true total is `SpendingMath.total` over transactions. The Dashboard "Top tags" card toggles tags / groups (`TopSpendMode`, kept in `AppState`).
- **Spending exclusions.** `Category.includesInSpending` defaults to true; `CategoryRecord.includesInSpending` is optional so legacy nil values remain included. Tag drafts persist the switch through `saveTag`. `SpendingMath` computes the excluded tag IDs once per calculation, and any matching tag zeroes the transaction's contribution across totals, rankings, groups, and both chart months. Transactions, assignment sources and account balances stay intact.

## Splitwise (milestone 5)

Settings → Splitwise → Optional API connection accepts a personal API key and shows connected-user and disconnect controls. The key lives only in the
Keychain (`KeychainSplitwiseStore`, same attributes as Plaid's). `SplitwiseController` (`@Observable @MainActor`, created
in `AppEnvironment`, injected like Plaid) owns connect/disconnect and builds a `SplitwiseClient` (over `HTTPPerforming`)
from the key at the moment of use. Pure split math is in `SplitwiseSplit.swift` (integer cents, tested); the form is
`SplitwiseSheetModel` (validation lives there, not in the view); `TransactionsViewModel` decides what the detail offers
(add, "Add again" after a confirmation, remove). A transaction's link to its expense is a local SwiftData record
(`SplitwiseLinkRecord`, written only by `FinanceDataStore`, read through `FinanceStore.splitwiseLinks`); rows show a tiny
monochrome marker. Demo mode uses `FakeSplitwiseClient` and one API-linked and one manually marked transaction. Contract: `docs/splitwise.md`.

**No-API mode (milestone 6).** Splitwise's API effectively needs Pro, so "Add to Splitwise" has two paths chosen by
`SplitwiseAddMode.select` (pure, `Services/Splitwise/SplitwiseAddMode.swift`; `SplitwiseController.addMode`): the API
sheet when a working key is saved, else `SplitwiseManualSheet` / `SplitwiseManualSheetModel` (copy the details, open the
Splitwise app; the pasteboard and opener sit behind `SplitwiseHandoff`, `UIKitSplitwiseHandoff` is the only UIKit
code). Pure helpers: `SplitwiseAppLink` (open target) and `SplitwiseShareText` (the copied text). A by-hand link is a
`SplitwiseLinkRecord` with `isManual = true` (no expense id); the API delete is never called for it. Details and sources:
`docs/splitwise.md`, "No-API mode (copy & open)".

## Adaptive navigation: one layer, two chromes

`AppState` (per scene) holds the destination, the selected transaction / account / tag, the transaction filter and
search text, the net-worth range, collapsed sidebar groups, and sheet flags. Both shells bind to it, so folding or
unfolding swaps only the chrome and keeps selection.

`AdaptiveShell` switches on `horizontalSizeClass` and nothing else (no device name, idiom, orientation or hinge; in
Debug demo mode `-ForcedSizeClass` injects the class into the environment).

- **Compact** (`CompactShell`): one `NavigationStack` owns a horizontal `ScrollView` with `.paging` for Dashboard,
  Transactions, Tags, Recurring and Accounts. Paging follows the finger and uses the system's settling and cancellation.
  `AppState.navigationPath` stores account/tag details; `selectedTransactionID` presents a transaction sheet above that stack. Dismissing the sheet restores its caller, including a nested account or tag detail.
  A single `PageTitleStrip` sits outside the pager and navigation scrolling: it stays fixed during vertical
  scrolling and never collapses. The active name aligns left; neighboring names form one continuous strip,
  fading toward the trailing edge. Native scroll geometry drives slower title motion; Reduce Motion disables it.
  Pages fill the measured canvas to the bottom edge. This avoids the hidden 34-point page-control inset and
  vertically centered clipping observed with a page-style `TabView` on Duo; no device dimensions are hard-coded.
  Search, the transaction filter and Settings use a native `.bottomBar` group. Duo places it at the bottom of
  the side bar, with Settings last. Search opens global results in a sheet; no search field occupies page space.
  Settings also opens a sheet above the adaptive switch, retaining the underlying page through folding. Help
  lives inside Settings. A Settings destination chosen in the inner sidebar remains visible when folded.
  `.refreshable` uses the sync controller. Charts keep their own gestures; `HorizontalControlGesture` protects
  range controls while allowing vertical scrolling. Manual entry is not offered.
- **Regular** (`RegularShell`): one stable two-column shell on every screen: sidebar | content. The sidebar begins with a safe-area-respecting AnyFinance heading, destinations and MY ACCOUNTS groups. Groups start collapsed and keep their state in `AppState`. Settings lives on the content side. `AFLayout.sidebarWidth` preserves its measured width. A leading toolbar toggle (`SidebarToggleToolbar`, root and pushed details, Control-Command-S) hides the sidebar and divider so content takes the full width; `AppState.isSidebarHidden` is saved in `UserDefaults` (memory-only in demo), is never read at compact width, and so returns after a fold or relaunch. A shared content `NavigationStack` pushes account and tag details; transactions open a bottom sheet above the shell; there is no third column. The stack and modal selection are shared with compact, so details and their origin survive folding. Sidebar destination taps return to that destination's root. Search stays in the content stack's native `.bottomBar`.
- Both shells show the **same** screens: `DashboardView`, `TransactionsListView` / `TransactionDetailView`,
  `AccountsOverviewView` / `AccountDetailView`, `TagsListView` / `TagDetailView`, `RecurringView` and `SettingsView`. The shell, not the screen, adds
  titles and toolbars.
- `PrimaryPager` cycles Dashboard → Transactions → Tags → Recurring → Accounts → Dashboard in either direction.
  After scrolling settles, `PageCycle` reorders the same five page IDs around the selection and
  re-anchors the selected ID without animation. Stable view identities preserve local scroll state. No duplicate page views
  or gesture-release navigation are used. The title strip repeats its visual neighbors across the loop,
  with only one accessible button per destination. The sidebar highlight crossfades at the loop boundary.
- The generated iPhone orientation list contains portrait only. This keeps the closed Duo display upright;
  the inner display still resizes and rotates normally (Apple's Duo guidance says it ignores that list).
  iPad retains all orientations. Layout continues to use size classes rather than device orientation.
- Use system `NavigationStack`, `NavigationSplitView` and `.toolbar` (every item has a title *and* an SF Symbol).
  Size from the view (`onGeometryChange`) and the size class; handle safe-area insets per edge.

## Keyboard commands (`Keyboard/`)

Hardware-keyboard shortcuts and the iPad menu bar use the same `AppState` API as taps, so both shells, a fold and the
hidden sidebar follow them. Nothing is drawn until a keyboard or the menu bar is used.

- `KeyboardCommand.swift` is pure (no SwiftUI). `KeyboardCommand` lists the commands with their titles, symbols and
  `KeyboardShortcutSpec`. `KeyboardCommandResolver.effect(for:in:)` takes a command and a `KeyboardCommandState`
  (destination, pushed-detail depth, whether a sheet is up) and returns a `KeyboardCommandEffect`, or nil when the
  command is disabled. `KeyboardCommandEffect.apply(to:)` changes `AppState`. Tests: `KeyboardCommandTests.swift`.
- `KeyboardCommands.swift` renders them: `.commands { KeyboardCommands() }` on the `WindowGroup` adds a **Go** menu,
  Sync Now in the View menu and AnyFinance Settings below the system's Settings item. `RootView` attaches
  `keyboardCommandScene`, which publishes the scene's state and handler with `focusedSceneValue`. Commands therefore
  act on the focused window, and all are disabled when no scene is focused. The handler resolves again against live
  state before applying.
- **Mapping:** ⌘1 to ⌘5 open the pages; ⌥⌘→ / ⌥⌘← page forward and back through the `PageCycle` loop; ⌘[ pops one
  detail; ⇧⌘F Search; ⌘L Filter Transactions (Dashboard and Transactions, root only, where the Filter button is);
  ⌘R Sync Now (`SyncController.requestSync()`, the manual request `.refreshable` makes); ⌥⌘, Settings.
- **System keys are off limits.** iPadOS keeps its own menu item and disables an app command with the same shortcut,
  so no command may use a key in `KeyboardShortcutSpec.systemReserved` (⌘F Find, ⌘, the Settings app, ⌘W, ⌘N, text
  alignment's ⌘{ and ⌘}, and so on). A test enforces it, and that no two commands share a shortcut.
- **Control-Command-S stays on the toolbar button** (`SidebarToggleToolbar`, root only), which exists only at regular
  width. It is not a menu command: one shortcut registered twice could toggle twice.
- **Sheets are modal.** While `AppState.isPresenting` or `RecurringViewModel.isPresenting` is true, every command
  except Sync Now is disabled. A sheet may hold a draft (rule, filter, note, Splitwise split) or a Plaid Link session,
  and unlike an App Intent route a key press should not discard it. It also means a command can never present a
  second root sheet. Sync Now never navigates, so it stays available.
- A page change from the keyboard is a sidebar tap: `select` plus an empty `navigationPath`, inside the sidebar's
  0.25-second smooth animation, or none with Reduce Motion.

## Design system (`Design/`)

- **Tokens**: `AFColor` (bone-white light surfaces, neutral ink, lines, matching sidebar surfaces, chart colors),
  `AFFont` (type scale), `AFSpace` (spacing and fixed sizes), `AFRadius` (radii), `AFLayout` (column and card
  widths), `TagColor` (the 8 hues), `AFSymbol`.
- **Rules**: the product uses bone-white surfaces and neutral ink in light mode, with dark-mode equivalents. Accent color appears **only** on tag pills (`TagPill`) and the category dot.
  Over/under, up/down and status are never red/green: use weight, arrows and words. No raw hex or point sizes in
  features; no safe-area or Duo constants anywhere.
- **Components** (each has previews that use `PreviewData`, i.e. the same `MockData` as demo mode):
  `TagPill`, `SectionHeader` / `CapsHeader`, `TransactionRow`, `AccountRow`, `AccountChip`, `Card` (title + optional
  link like "View all ↗"), `LineChartCard` (on `MonoAreaChart`), `RangePicker`, `PillTabSelector`,
  `SearchField`, `FloatingCircleButton` / `FloatingCircleMenu`, `AmountText`, `EmptyStateView`.
- Components take small display models (`TransactionRowModel`, `AccountRowModel`, `TagPillModel`) that the view
  models build, so components hold no domain logic.
- Dashboard sections are flat, with equal content gutters inside the system safe areas, separators between sections,
  and no nested card fill, border, shadow or padding. The shared `Card` is now an unboxed content section,
  so chart summaries elsewhere also use the available width.
- The monthly chart leads with the selected total and a compact comparison through today or the inspected day.
  The ellipsis beside the months shows all three month-to-date totals and switches the charts and breakdowns.
  The dashed label opens a native month picker. Dashboard and both
  tag charts share `AppState.spendingComparisonMonth`, which defaults to the previous calendar month.
  The picker uses the oldest visible account activity even when a single tag or filter has a shorter history.
  The difference is green for lower spending or higher income, orange for the reverse and neutral at equality.
  A larger surplus has an upward arrow. The percentage is omitted across zero or with a zero baseline. `ChartHoldGesture`
  bridges a native `UILongPressGestureRecognizer` through `UIGestureRecognizerRepresentable`: inspection starts after
  0.5 seconds, while quick movements yield to the native vertical scroll and horizontal pager. The continuous recognizer
  reports a location even for a stationary hold and clears on release/cancellation. Scrubbing updates the same headline using native numeric transitions;
  Reduce Motion disables the animation. `SpendingChartSelection` interpolates the displayed daily line segments
  across the full span of both months. Past today only the historical amount, date and point appear. Releasing returns to today
  without a separate readout or reset-button row. The shared `MonthlySpendingCardModel.make` creates dated `SpendingChartDay` values for Dashboard and Tags;
  future current-month totals are nil and a shorter previous month carries its last total and actual date forward.
  Chart state lives in `AppState`; VoiceOver reads the same values and identifies interpolated selections.
  Store-derived chart data is computed outside the view observing per-frame selection changes. A selection haptic fires only when the half-second hold begins. Accounts displays a flat grouped list without a net-worth hero or range controls.
- Recent transactions replaces the review queue: the newest eight transactions, including pending
  activity, grouped by date. No checkboxes. View all opens the all-transactions filter; rows open their detail.
- Canvases narrower than 1,000 pt stack the three dashboard sections. Wider canvases place recent activity and
  top tags side by side below spending. Headers wrap their links when needed, and rows preserve tag/amount legibility.
- Compact layout uses system safe areas without extra floating-button bottom margins.

## Demo mode and previews

`-DemoMode` (Debug only) runs on in-memory data from `MockFinanceRepository` / `MockData` (fictional Harbor Bank,
Summit Credit, Blue Bottle, ...) with an offline HTTP client and in-memory secret stores. Previews use the same
`MockData` through `PreviewData`. `-ForcedSizeClass` and `-DemoScreen` (`dashboard`, `transactions`,
`transaction-detail`, `accounts`, `accounts-net-worth`, `tags`, `settings`) route CI screenshots
(`docs/screenshots.md`).

**Demo-only**: `DemoMode`, `AppEnvironment.demo()`, the seeded fake Plaid state, `PreviewData`.
**Not demo-only**: `MockData` also supplies the default categories seeded into SwiftData, and the mock repository
backs the app before anything is connected.

## Testing

Swift Testing, hermetic: fixtures, fake HTTP, in-memory SwiftData, fake Keychain; never the network.
View-model logic (grouping, caps headers, monthly spend vs last month, % change, top tags, account groups, layout
choice) is in `ios/AnyFinanceTests/ViewModelTests.swift` with a fixed calendar, locale and "now".

## Adding a feature

1. Put pure logic in `Features/Shared` or the feature's view model and unit-test it.
2. Draw it with design-system components; add a component only if two screens need it, with a preview.
3. Add the screen to **both** shells (compact push / regular column); do not fork the screen.
4. New persisted data goes through `FinanceDataStore` and the repository, never into a view.


### Tags charts and control states

`TagsViewModel.trend` counts transactions once; each tag detail filters transactions before building the same monthly model.
`TagsViewModel.overview` totals both months in a fixed number of passes, using `trend.comparisonMonth`; views read it once per update.
`TagSpendingSummary` renders compact month comparisons and `TagSpendRow` renders both months' amounts over a pair of month bars (`SpendingBars`) on a scale covering both months.
Disclosure state lives in `AppState` so navigation/folding cannot reset groups. The AI switch uses a native green tint and
explicit On/Off text. The compact heading keeps its 44-point touch area without extra vertical padding. Root pages
hide the empty navigation bar and avoid applying its top inset again beneath that heading; pushed details restore
native navigation chrome. The compact shell orders tag actions before Search and Settings in the bottom toolbar.

### Rule system status

`RuleEngine` matches merchant or original description using exact/contains, ignoring case and diacritics. The first
matching stored rule wins; SimpleFIN and Plaid sync apply rules while respecting manual tags. Manual choices do not create implicit merchant rules. Settings → Rules uses `RulesView`, `RuleEditorSheet`, and
`RuleDraft` to create, edit, and delete rules. `FinanceStore` loads rules through `FinanceRepository`; writes are awaited
before observable state changes, and failures keep the editor open. `FinanceDataStore+Rules` persists the rule and its
optional historical application atomically. `RuleRecord` retains identity, legacy name and
creation date. New rules take priority; native drag order is persisted in the optional RuleRecord.priority field. Edits retain their priority; deletion does not remove historical tags. Preview and application share the
same first-match and manual-tag protection policy. Deleting a target tag removes it from the rule; a rule is removed only when its last target tag is deleted.

Transaction lists use the same inline row composition as Dashboard's Recent transactions, with a 44-point minimum
touch area and no extra row separators/insets on Transactions. Accessibility text sizes use stacked content.

Transaction sheets use medium and large detents (large at accessibility text sizes) and native Close, Delete transaction, Create rule and Splitwise controls. Their tag picker presents from inside the sheet; direct row tag editing presents above the adaptive shell. Search defers transaction-sheet presentation until its onDismiss callback, avoiding competing root sheets. Tag picking opens at the large detent, with compact outlined selections, no selection circles or footer, and scrolling when needed.

The Transactions list does not observe `selectedTransactionID`; only the sheet presenter needs it. This prevents full list section/row rebuilding during interactive dismissal. The originating page and scroll position remain intact.

`FinanceStore.allTransactions` retains all imported owned-account history, including hidden accounts. The public display source, `transactions`, excludes hidden account IDs. Dashboard, Tags, Search and transaction/account lists all consume this source, so hiding also removes spending and activity immediately and after a reload. Internal edits, rule applications, storage counts and tag-deletion counts retain the complete source. Rule previews disclose hidden matches without listing their transactions. Sync continues while hidden, and unhiding restores the history without fetching it again.

Transaction deletion goes through TransactionsViewModel → FinanceStore → repository → FinanceDataStore. The store removes the transaction and its local tag/Splitwise metadata atomically with a `TransactionDeletionRecord`. This new model stores only composite transaction identity, account identity and provider; it is an additive schema change. SimpleFIN, Plaid and Wallet skip deleted identities before creating rows or scheduling AI work. Plaid links a posted ID to a deleted pending ID using `pending_transaction_id`, and deleting a posted row also remembers that alias. Unknown identity changes are not matched by merchant/amount. Bank balances and remote Splitwise expenses are untouched. The UI publishes removal and dismisses only after the save succeeds. Removing provider data, revoking Wallet accounts and resetting imports also removes deletion markers in the same scope.

### Multi-tag rules and attribution

Rules carry an ordered set of tag IDs; the old single-tag column remains the fallback for pre-upgrade records. SimpleFIN sync, Plaid sync, and explicit historical application use the entire set. Each rule-assigned tag stores an optional rule ID/title. This provenance survives reload and rule deletion, and is cleared by manual/provider/memory/AI replacements. Detail uses recorded provenance rather than guessing from the rule that currently matches. The rule editor and transaction editor share an expanded multi-select tag sheet.

### SimpleFIN disconnect and rule account conditions (November 15)

SimpleFIN disconnect now removes only its imports and saved access. The data store deletes SimpleFIN transaction tag assignments, local Splitwise links and snapshots, restores matched surviving provider accounts, and clears SimpleFIN sync status. An actor-owned generation rejects in-flight responses after removal, including when the same credential is reconnected. Other providers retain their data, tokens and cursors; tags, groups, rules and merchant memory remain. Settings exposes removal for legacy disconnected imports too and reloads data and provider conflict state immediately.

`CategorizationRule` and `RuleRecord` store optional account keys (empty = all accounts); the default preserves existing rules during lightweight migration. The compact account/card selector supports multiple choices. Transaction-created drafts preselect their source account. Rule matching combines merchant/description with account membership across SimpleFIN, Plaid, Wallet, preview and historical application. Removed accounts remain selected as unavailable, preventing accidental expansion to all accounts.

Settings is a navigation overview with Plaid, Apple Wallet and SimpleFIN under Connections, in that order; Rules and Splitwise under Tools; and About under Other. Compact rows show icons, status and attention indicators, then push dedicated screens in the existing navigation stack. There are no disclosure groups or refresh hint. `afSettingsRow` lets List include insets inside its 44-point minimum target instead of padding a 44-point frame. `SettingsPage` shares the dedicated screen treatment. Rules shows saved rules and AI controls together; Plaid retains a separate technical setup screen, with OAuth redirect on its own page. Splitwise opens its connection controls directly. About contains Help, Privacy policy, Storage & reset and version information.

The former Data group is now About → Storage & reset. Clearing imports is a confirmed maintenance action across all providers: it removes imported records, edits, history and local Splitwise links while keeping connections, tags, groups, rules and merchant memory. Provider-specific disconnect/removal remains in each connection's controls. Reset errors are separate from SimpleFIN connection errors. SimpleFIN status comes from its own persisted sync state rather than the composite provider status, so a successful Wallet sync cannot claim SimpleFIN has synced.

### Settings density, tagging scope and transaction notes — November 15, 2026

Settings uses compact, separator-free rows with native navigation and per-bank Plaid detail pages. `SettingsSection` renders headers and footers as flat content rows on the same gutter, inside a plain List; it avoids inset-grouped rounded clipping and native header indentation. Rule conditions are account/card, title, or both; a blank title plus no accounts is invalid. Names are retained only for old storage compatibility, not exposed in the editor. Account-only rules work in previews, back-application and all three importers.

`RuleDraft.MatchBy` makes Account/card, Title and Both explicit in the editor. Mode is inferred from stored conditions, without a schema change. Account/card requires selected accounts; Title requires text; Both requires both and uses AND. Hidden criteria stay in the unsaved draft for switching back, but `rule` filters them before validation, preview and saving. The account selector no longer uses an empty selection to imply all accounts; choose Title mode for that scope. Transaction drafts start in Both (Account/card only if no title exists).

AI eligibility is stored as optional `TransactionRecord.aiTaggingPending` (legacy nil/new true). Automatic runs claim only new imports; explicit bulk retag requires a warning/confirmation, can replace manual sets, and skips all current rule matches. Reads and writes check rules, account ownership and catalog IDs; a snapshot plus `tagRevision` protects edits made during inference. Pending-to-posted Plaid moves carry eligibility, notes and AI tags; provider refreshes preserve AI tags. There is no launch backfill or merchant-memory tagging. See `ai-categorization.md` for the authoritative current behavior and tests.

`TransactionNotesEditor` renders directly below Original description. Save is async through TransactionsViewModel → FinanceStore → FinanceRepository → FinanceDataStore; publish after successful persistence, retain drafts on errors, normalize empty notes to nil. Notes are not sent to providers or the model.

### Saved filters — November 15, 2026

`SavedFilterStore` is app-wide and injected by AppEnvironment, using local UserDefaults in live mode and memory in demo/previews. `SavedTransactionFilter` stores a stable UUID, name and the entire Codable `TransactionFilter`; invalid/empty criteria and duplicate names are rejected. Decode failures preserve the original data and block writes. Updates retain identity/order. Preset IDs never replace account/tag/group IDs, including unavailable ones.

`AppState.applySavedFilter` applies shared criteria, records the selected preset and resets graph inspection. Native toolbar shortcuts beside Filter keep the current page and share criteria between Dashboard and Transactions. Direct criteria changes clear preset identity. `TransactionFilterSheet` keeps loading/editing local until Apply or Save & apply; updating a preset is explicit. `SavedFiltersView` exposes saved choices at either width, and `SavedFilterRow` handles rename/delete in that list. `SavedFilterShortcutButtons` renders one labelled native action per preset beside Filter in both shells, with an initial symbol and an Edit filter context action. The existing animated primary-destination highlight is unchanged.

Rule precedence uses `RuleEngine.ordered`: unranked/new rules first (newest creation date, then stable ID), followed by explicit priorities. A drag ranks the complete current rule list atomically; stale/duplicate/missing IDs are rejected. The optional SwiftData priority preserves old stores. Reordering alone changes future matching and previews, not historical tags. Saving an existing rule preserves its current stored priority even if its editor draft predates a drag. RulesView keeps a temporary display order while persistence completes and restores the previous order on failure. SimpleFIN, Plaid and Wallet share this precedence.


### Transaction date overrides

Tapping the date in the transaction sheet opens `TransactionDateEditor`, which edits a `TransactionDateDraft` and saves through `TransactionsViewModel` → `FinanceStore` → repository → data store, publishing only after the save succeeds. `TransactionRecord.dateOverride` holds the chosen day as `yyyy-MM-dd` (`CalendarDay`); nil uses the bank's date, and the optional attribute migrates lightly. `TransactionRecord.postedDate` remains the bank's date, so provider refreshes and pending pruning work as before. Plaid carries the override through pending-to-posted replacement.

The chosen day becomes `Transaction.postedDate` at noon, so grouping, totals, filters, recurring matching and the sheet all use it. `FinanceStore.calendar` is fixed for the session and is the default for every view model; the store resolves overrides in its time zone on each load and edit, so a reload after the device changes time zone keeps the chosen day. The filter and manual Splitwise date pickers and the Recurring payment and calendar day labels use the same calendar.

`Transaction.dateOverride` stays set, with the bank's date in `Transaction.bankDate`, until the user clears it. If a sync moves the bank's date onto the chosen day, the editor still shows the original date and offers Reset to Original. Reset saves nil, so it restores the bank's latest date even if a sync changed it while the editor was open. A day picked in the calendar is always an explicit choice, even when it is the bank's own day; only Reset to Original clears the override.

Date edits are never sent to SimpleFIN, Plaid or Wallet, and never change an existing Splitwise expense. When the user starts Add to Splitwise, the new expense is prefilled with the chosen date, in both the API and the copy and open paths.

### Transaction type overrides — November 15, 2026

`TransactionTypePicker` writes through `TransactionsViewModel` → `FinanceStore` → repository → data store. Saves complete before the observable transaction kind changes. A missing record fails without publishing. `TransactionRecord.kindIsUserSet` defaults to false for lightweight migration. Type edits invalidate outstanding AI tag revisions and preserve tags, notes and amounts. `AmountKind(transactionKind:)` separates transfer amount presentation from tag pills.

### Transaction type rules

`RuleRecord.kindRaw` is optional. Existing rules keep their tag actions. A type-only rule stores an empty tag list and an empty legacy tag ID. Deleting the last tag on a combined rule leaves the type action active. The first matching rule wins across both actions. `RuleEngine.applicableActions` filters out manually edited fields for the preview, historical write and live store. Rule edits and any requested historical changes are saved together.

Plaid, SimpleFIN and Wallet apply the winning type to new transactions. A later provider refresh preserves local type choices, including types assigned by a rule. Plaid carries these through pending-to-posted replacement. The transaction stores the rule ID and title for its type separately from tag assignments, so the sheet can identify both sources. Editing the type manually clears only its rule attribution. Deleting a rule preserves historical assignments.

## Recurring expenses

`RecurringViewModel` lives with the other feature models above the size-class switch. It groups visible, posted spending by account, currency and normalized merchant. `PaymentSchedule` checks the three most recent payments for a weekly, biweekly, monthly, quarterly or yearly pattern. Only confirmed or manually created schedules contribute to forecasts. No recurring provider endpoint is used.

`RecurringMonth` reconciles real charges with expected dates across month boundaries. Posted amounts count once, on the actual posting date. Forecasts are confined to the current and future months. Schedules do not create transactions. Preferences hold a hash of the group key and the cadence and anchor, or a dismissal, in local defaults. Demo choices are separate and in memory.

## App Intents (Siri, Spotlight, Shortcuts)

`AppIntents/` holds four intents and `AnyFinanceShortcuts` (`AppShortcutsProvider`): Spending This Month, Upcoming Recurring Expenses, Open Page (`IntentDestination`, an `AppEnum` of the five pages) and Search Transactions. There is no extension target, entitlement or App Group; the intents run in the app process.

- **Data.** `AnyFinanceApp.init` creates one `AppIntentServices` over the app's `FinanceStore` and `ConnectionController` and registers it with `AppDependencyManager`, so an intent launched in the background, with no scene, reads the same store as the screens. `loadedStore()` awaits `ConnectionController.bootstrap()`, which now runs once and makes every caller wait for the same run; it picks demo or synced data and never syncs. Recurring answers use the scene's `RecurringViewModel` once `RootView` has attached it, else a fresh one over the saved schedules, so live and in-memory demo preferences stay separate.
- **Wording.** `IntentSummaries.swift` is pure: `SpendingSummary` (over `MonthlySpending`, so the exclusions match the Dashboard), `UpcomingRecurring` (forecasts from `RecurringSeries.payments` for this month and next, across accounts and currencies) and `TransactionSearchSummary` (`TransactionsViewModel.matches`). Clock, calendar and locale are parameters. When the store shows demo data, every answer starts with `IntentText.demoNotice`. Titles and phrases never contain amounts, merchants or account names.
- **Navigation.** Open Page and Search Transactions set `openAppWhenRun` and hand an `AppIntentRoute` to `AppIntentRouter`. `RootView` takes it only after its own launch routing (`DemoMode.route`, the debug start page), so a cold start and a running app behave the same and the intent's route wins. `prepare` closes every sheet (`AppState.dismissPresentations`) and selects the page root through `AppState.select`; `present` then opens global search, after `sheetHandoff` if a sheet had to close. The search sheet takes its starting text once (`AppState.consumeSearchText`), so the query never keeps filtering the Transactions list underneath.
- **Tests.** `AppIntentsTests.swift` covers the summaries, routing, the shared bootstrap and the provider.
