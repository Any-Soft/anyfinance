# CI screenshots (iPhone Duo 27.2)

The `iOS` workflow captures screenshots **after** the unit tests, on the **same simulator** the destination picker chose
(its UDID is parsed from the `destination` output; no second device is booted or created). The step lives in
`scripts/ci-screenshots.sh` and is uploaded as the `screenshots` artifact (`if: !cancelled()`, `continue-on-error`), so
a screenshot problem never fails the job and a test failure still uploads whatever was captured. The artifacts API is
403 for this repo's `GITHUB_TOKEN`; the job also embeds a gzip+base64 of the PNGs in the log between
`-----BEGIN SCREENSHOTS TAR.GZ-----` and `-----END SCREENSHOTS TAR.GZ-----`.

## Demo mode (no real data, ever)

A **Debug-only** launch-argument mode (`ios/AnyFinance/App/DemoMode.swift`, compiled out under `#if DEBUG`; a release
build cannot enter it):

| Argument | Effect |
|---|---|
| `-DemoMode` | In-memory SwiftData, offline HTTP, in-memory secret store. No Keychain, no network, no sync. Shows the built-in fictional data (Harbor Bank, Summit Credit, "Blue Bottle Coffee", "Netflix", ...). Plaid shows as "Configured" with obviously fake placeholder strings and a mock **3 of 20** Items used. |
| `-ForcedSizeClass compact\|regular` | Overrides the shell's horizontal size class **and** the SwiftUI environment value children read (compact = native paging with a system bottom toolbar, regular = sidebar and content layout). Debug/demo only. |
| `-DemoScreen <name>` | `dashboard`, `transactions`, `transaction-detail`, `accounts`, `accounts-net-worth`, `tags`, `recurring`, `settings`. `transaction-detail` selects a transaction (regular: list and detail side by side; compact: the pushed detail). `accounts-net-worth` selects Everyday Checking so the regular three columns show the overview (net worth + accounts) and an account detail together. `tags` selects Dining. (CI captures the existing names below; `tags` is for local runs.) |
| `-DemoOlderTransaction` | Adds one transaction on the first of the month before last. Used only by the comparison-month UI test, so an earlier month is available on every date. |

Run locally: `xcrun simctl launch <udid> ai.anysoft.anyfinance -DemoMode -ForcedSizeClass regular -DemoScreen transaction-detail`
then `xcrun simctl io <udid> screenshot --display=1 out.png`.

## Files

- `outer-dashboard`, `outer-transactions`, `outer-accounts` — compact chrome (centered title, pill tabs, search, floating buttons) on the outer display (1398×2034).
- `inner-dashboard`, `inner-transactions-list`, `inner-transaction-detail`, `inner-accounts-net-worth` — regular chrome (dark sidebar, then canvas or list | detail columns). Prefer a genuine capture of the inner display (2007×2853) after unfolding; otherwise a labeled fallback (see below).
- `settings-connect` — SimpleFIN + Plaid settings, credentials "Configured", 3 of 20 used.
- `CAPTURE-METHOD.txt` — `INNER_SOURCE=genuine-inner-display` or `fallback-forced-regular-on-outer`.
- `simctl-fold-probe.txt`, `hinge.log`, per-shot logs.

## Unfolding the Duo (prefer genuine inner frames)

`simctl` and `simctl ui` have **no** fold / posture / hinge command. `internal` / `external` are rejected; the two
integrated displays must be chosen by numeric id (`--display=1` LCD 1398×2034 outer, `--display=3` LCD-1 2007×2853
inner). Capturing the inner framebuffer while the device is still folded produces a **valid but solid-black PNG**.
`Simulator.app` is not installed on the `xcode-27` runner, so Device Hub's pose buttons cannot be clicked.

**Do not use `simctl io screenConfig … power` to fake a fold.** Powering a display on or off does not change pose,
and has been observed to crash SpringBoard (`SBMainDisplayConfigurationTransformer`).

The workflow unfolds with a **vendored, MIT-licensed copy** of [`hinge` v0.3.1](https://github.com/artemnovichkov/hinge)
(`scripts/vendor/hinge/`, commit `06cb720`). It posts the same private vendor-defined HID event Device Hub's hinge
slider sends (usage page `0xFF61`, usage `0x5B`) from a helper compiled for the iOS Simulator and spawned with
`simctl spawn`. That interface is undocumented and may break in a future Xcode. The two source files were reviewed:
they dispatch that event and read the angle back from CoreMotion; they make no network calls and touch no credentials.
This helper is CI-only and is never linked into the app.

After `hinge open` (180°) and a portrait orientation attempt, the script captures the inner display. If those PNGs are
non-blank, `CAPTURE-METHOD.txt` records `INNER_SOURCE=genuine-inner-display`.

## Fallback (clearly labeled)

If hinge cannot unfold, or the inner frames are still black, the script folds closed (so the outer display is active
again) and recaptures the four inner names with `-ForcedSizeClass regular` on the **outer** display. `AdaptiveShell`
injects that class into the SwiftUI environment so the Dashboard layout and the `NavigationSplitView` shell agree.

These frames show the right **layout** (dark sidebar + columns) at the outer display's 1398×2034 pixels. They are **not**
the physical inner panel, the crease, or inner-display system bars. Treat them as layout previews.
`CAPTURE-METHOD.txt` records `INNER_SOURCE=fallback-forced-regular-on-outer`.

## CI notes (12 Nov 2026, America/Los_Angeles)

Build and unit tests have been green on iPhone Duo 27.2 (`kind=duo`, existing runtime, 0 minutes, Xcode 27.2) since the
first M2 implementation run. Early screenshot attempts failed because stderr was discarded, then because
`internal`/`external` are invalid, then because a flush-left Python block broke the workflow YAML, then because a
`tar` glob ran in the repo cwd, then because inner `--display=3` shots were solid black (folded pose, no CLI fold).
`screenConfig power on` did not light the inner UI and is no longer called.

## Duo interaction regression tests

The separate `AnyFinanceDuoUITests` scheme tests page swipes, pull-down search, chart/range gesture isolation, and Settings Help with offline demo data. Run it on a **closed** iPhone Duo. The `AnyFinance` scheme continues to run unit tests without a fold-state requirement. The commands are in [`CONTRIBUTING.md`](../CONTRIBUTING.md).


## Settings redesign verification — November 15, 2026

Settings now separates Connections, Tools and About, with native disclosures closed by default and a short status visible on every heading. The old Data section is About → Storage & reset. Plaid and Splitwise have dedicated setup pages, leaving everyday controls in their dropdowns.

Verified on iPhone Duo / iOS 27.2 with offline demo data:

- Folded root: all six group headings fit, bone-white surfaces are consistent, and native Close sits in Duo's side control area.
- Tagging: rules link and green On toggle remain readable, with no icon/text overlap.
- Unfolding retains the expanded Tagging group; folding a pushed Plaid setup page retains that page and uses the native side Back control.
- Plaid setup labels, values and footnotes fit both widths.
- 561 unit tests passed, including provider-specific sync status and reset cleanup. Three selected UI tests passed: Settings groups/default visibility and disabled demo reset; Help presentation/dismissal; rule create/edit/delete through the collapsed Tagging group.
- The signed build installed and launched on the physical Duo. Live connections were not disconnected or cleared during validation.

The disclosure identifier belongs on the heading label. Applying it to the whole disclosure overrides identifiers on the nested navigation links, breaking automated navigation.


## Settings navigation update — November 15, 2026

This supersedes the disclosure layout above. Connections now appear as Plaid, Apple Wallet, SimpleFIN; Tools contains Rules and Splitwise; Other contains About. Each entry pushes a dedicated screen. Rules contains the actual rule list and AI controls. The refresh hint is gone, and all Settings screens use compact native row spacing with 44-point minimum targets.

Verified the folded and unfolded overview, Rules and Plaid screens visually. Unfolding retains the pushed Rules page. The selected UI tests pass for all five connection/tool destinations and their Back buttons, About → Storage, Help, and rule create/edit/delete. 561 unit tests pass, including transaction-only manual tag updates and ignored legacy merchant profiles. The signed build installed and launched on the physical Duo; validation did not clear live imports or disconnect providers.

## Flat Settings, AI scope, rules and notes — November 15, 2026

Settings now uses `SettingsSection` on a plain List. Header, content and footer rows share one gutter. This replaces the inset-grouped mask that clipped the first letters at rounded section edges and indented headings separately. Visually checked folded/unfolded Settings, Rules and the rule editor: full text, matching section edges, bone-white footers, native side controls, and preserved presentation across folds. Plaid separates Connections/Options and moves Disconnect into bank detail. Transaction Notes appears directly below Original description and fits both widths.

565 unit tests passed, including new-only AI eligibility, explicit bulk replacement, rule/account precedence, edits during inference, tag deletion, notes persistence and pending-to-posted Plaid preservation. Seven targeted UI flows passed for Settings navigation, Plaid bank detail, confirmed/cancelled AI retagging, card-only rules, rule CRUD/from-transaction creation, and note editing. After the flat-section correction, the four affected Settings/rule flows passed again. The final signed build installed and launched on the physical Duo. AI scope is verified with mocked inference; no bulk retagging or provider disconnection was performed on live data.

## Rule modes, priorities and saved filters — November 15, 2026

The rule editor now has Account/card, Title and Both choices, with Title match above its text field. Visually checked both screen widths and folded the open editor without losing its mode. Labels, sections and native controls fit without rounded clipping. Newest rules start first; native reorder handles set persistent priority. The drag UI test confirms list order changes and edits retain it. CRUD and AI confirmation checks pass with the reorder controls present.

Saved filters persist all criteria locally. Save/load/update/delete UI tests pass closed and open; the open test checks the shortcut above Dashboard and taps it to open filtered Transactions. Filter Apply/Cancel/Clear and tag/group selection checks pass. Native toolbar position tests and visual review confirm Filter at top-right, Settings above Search at the bottom, with unchanged page title spacing at both widths.

577 unit tests in 96 suites passed, including rule modes/validation, newest-first precedence for all three importers, persisted drag order, stale edits, preset round trips and cancelled drafts. Final signed build installed and launched on the physical Duo. Demo UI tests used only fictional data.


## Individual saved-filter shortcuts and page order — November 15, 2026

This supersedes the left-panel saved-filter shortcuts above. Each saved filter now has its own native button beside Filter on Dashboard and Transactions at both widths. Initial symbols fill when active, accessible labels include the full name and active state, and tapping keeps the current page. A native Menu with a primary action supports tap-to-apply and long-press-to-edit; a Button context menu does not bridge into this system toolbar. The saved-filter list inside the Filter sheet still handles rename/delete.

The page order is Dashboard → Transactions → Tags → Accounts. All 578 unit tests in 96 suites passed. Closed and open UI checks passed for cycling in both directions, two separate preset shortcuts, native side placement, active accessibility labels, filtering Dashboard and Transactions, and cancelling an edit without changing the current filter. The saved-filter save/load/update/delete flow also passed. The final signed build installed and launched on the physical Duo.

Reviewed the closed XCTest image and the actual unfolded Device Hub display: Filter, both preset initials and Clear fit in the native top/right group, with Settings above Search below. The unfolded XCTest image was black because it captured the inactive display, so visual review used Device Hub.


## Transfer tag display correction — November 15, 2026

The shared tag renderer previously returned a synthetic Transfer pill before reading assigned tags. This made rows and details disagree with the picker even when a rule saved the correct tags. Assigned tags now take precedence; untagged transfers retain the neutral fallback. Transaction kind, rule overwrite policy and spending math are unchanged.

The regression reproduced the old mismatch in transaction rows, Dashboard recent rows and detail while the picker was already correct. All 579 unit tests in 96 suites pass, including unchanged transfer exclusion from spending. The Duo UI flow passed: filter to Transfer to Savings, create and apply a Groceries rule, verify the picker selection, and return to a row showing Groceries. The signed build installed and launched on the physical Duo.


## Transfer amounts and editable type — November 15, 2026

This replaces the Transfer tag fallback above. Transfer amounts have a small monochrome opposing-arrow symbol on the text baseline; ordinary incoming amounts keep `+`. Untagged transactions show No tags, and assigned tags remain visible. Details include a compact Type menu for Regular, Income and Transfer.

583 unit tests in 97 suites passed, covering amount formatting and spoken direction, targeted type edits, unchanged tags/signs, spending recalculation, failure without publishing, SimpleFIN persistence, Wallet updates, and Plaid pending-to-posted migration and later sync. Duo UI checks passed for applying a tag rule to a transfer and changing between all three types without changing tag selection. Reviewed the folded screenshot: symbol fits beside the amount in the row and sheet, type choice fits below Account, and tags remain distinct. Final signed build installed and launched on the physical Duo.


## No placeholder tags — November 15, 2026

Untagged transaction rows now have no pill and no empty tag button. Details offer a plain Add tags action. The picker retains No tags for clearing a selection. All 583 unit tests pass, and the Duo UI check verifies that an untagged row has no tag control, its details allow adding tags, and a rule-assigned tag then appears on the row. The signed build installed and launched on the physical Duo.

### No tags transaction list — November 15

The No tags bucket now opens every untagged transaction across all history, including income and transfers. The folded Duo UI check opens the bucket, adds a tag through transaction details, verifies the row leaves the list, and returns to Tags. All 588 unit tests pass, including uncapped history, pending/manual-cleared transactions, and a bucket with no monthly spending. The signed build installed and launched on the physical Duo.

### Sheet dismissal and hidden accounts — November 23

Temporary diagnostic logging with 5,057 fictional transactions found five full section rebuilds after a swipe dismissal, totaling roughly 245 ms of main-thread model work on the first measured close. Removing the Transactions list's modal-selection binding eliminated all section rebuilds across two subsequent opens/closes. The diagnostic logging and expanded fixture were removed afterward. The final Duo UI test swipes the sheet down and reopens it twice successfully.

All 593 unit tests pass, including immediate and initially-loaded account hiding, exclusion across feature lists/totals, retained edits and rule application, syncing while hidden, and restoring history after unhide. The signed build installed and launched on the physical Duo. Hidden-account transactions stay saved but no longer appear in activity, search, tags or spending totals.

### Transaction deletion — November 23

Transaction details now has a native destructive trash action in Duo's side controls. Reviewed the folded confirmation popover: the message and Delete transaction button fit cleanly. The UI test dismisses the confirmation without deleting, then confirms deletion, verifies the row disappears, and verifies the originating page remains selected. Duo's native popover cancels by tapping outside when no Cancel button is shown.

All 600 unit tests in 98 suites pass, including persistent deletion, totals and local metadata cleanup, failure without dismissing the sheet, importer replay suppression for SimpleFIN/Wallet/Plaid, known Plaid pending-to-posted aliases, provider cleanup, and migration of an existing database. The signed build installed on the physical Duo. Tests used fictional data; bank accounts and remote Splitwise expenses are unaffected by local deletion.
