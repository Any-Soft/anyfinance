# AnyFinance Design Spec — iPhone Duo (iOS-first)

**Product:** AnyFinance, a local-only personal finance app  
**Platform:** SwiftUI, iOS-first, designed for iPhone Duo  
**Visual system:** Bone-white surfaces and neutral ink, with system dark appearance. Accent color is reserved for category and tag chips.
**Status:** v1 design specification  
**Researched:** November 12, 2026 (America/Los_Angeles)

This document specifies navigation, every main screen, folded vs. unfolded behavior, interaction patterns, and the monochrome visual system. The layout is adaptive (iPhone, iPad and foldable), the UI is monochrome, and color is reserved for tags.

Items marked **[UNVERIFIED]** are not confirmed from official Apple documentation. Do not treat them as hard constraints.

> **Current navigation (Dec 17, 2026).** Dashboard, Transactions, Tags, Recurring and Accounts share the pager. Settings opens as a sheet. Recurring tracks expenses from local history. See §5 for navigation and layout.

---

## 1. Purpose and principles

1. **One app, two size classes.** Folded (outer display) is compact-width, like an iPhone. Unfolded (inner display) is regular-width, like an iPad: a sidebar plus a content column. Do not design a unique layout for every hinge pose.
2. **Same hierarchy, more of it when there is room.** Functionality and selection state stay the same when the device folds or unfolds. The inner display may show an extra level of hierarchy (list and detail together). Mail is Apple’s reference pattern.
3. **System bars stay system bars.** On iPhone Duo, iOS 27 moves the Dock, tab bars, toolbars, status cluster, and Dynamic Island to the side to preserve vertical space. Use standard `TabView`, `NavigationStack`, `NavigationSplitView`, and toolbars so this happens automatically. Build with the **iOS 27.1 SDK or later** so bars go vertical and the app fills the display.
4. **Warm neutral surfaces.** Light surfaces are bone white; type, charts, amounts, and status use neutral ink. The only color in the UI is the small category/tag palette on chips (and the matching color dot that identifies a category in a list). Budgets are black-and-white too: the only color on a budget is its tag's own color, and “on track / over” must not use green / yellow / red (or any other status color).
5. **Recent activity comes first.** The dashboard shows the latest transactions, including pending activity. There is no transaction-review workflow.

---

## 2. Sources

### iPhone Duo and HIG

- Apple: [iPhone Duo](https://www.apple.com/iphone-duo/), [Newsroom, September 9, 2026](https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/)
- Apple Developer: [Get ready for iPhone Duo](https://developer.apple.com/iphone-duo/), [Prepare / three steps](https://developer.apple.com/iphone-duo/prepare/)
- Tech Talks: *Design for iPhone Duo* (111466), *Prepare your app for iPhone Duo* (111461), *Strike a pose with adaptive layouts* (111463)
- Human Interface Guidelines, “Designing for iPhone Duo” (added September 9, 2026; v27). Linked from Apple’s iPhone Duo developer page. Text was also read via a third-party HIG mirror; treat wording as **[UNVERIFIED] until checked against the official HIG page in Apple’s documentation.**

### Point sizes and safe-area numbers

Third-party simulator writeup (not Apple): [Randall Torres, Oct 22, 2026](https://randyventures.com/blog/iphone-duo-screen-sizes-and-layout-notes-for-developers/). All numeric point/pixel/inset values from that post are **[UNVERIFIED]**.

---

## 3. AnyFinance layout principles

AnyFinance has its own visual and structural rules. Every screen in this spec follows them.

- **Monochrome UI.** Bone-white surfaces, neutral ink and system dark-mode equivalents (§9). Status, direction and emphasis use arrows, weight and words, not hue.
- **Color belongs to tags.** The eight-hue tag palette (pill and matching dot) carries almost all the color in the app. The few other accents are documented in §9: the Dashboard spending difference, tag comparison bars and the AI switch's native On state.
- **One adaptive layout.** The same screens serve iPhone, iPad and the foldable iPhone Duo. Compact width pages through the main destinations; regular width adds a sidebar beside the same content, which a native leading toolbar button (Hide Sidebar / Show Sidebar) can tuck away; the choice is saved and survives folding. Size classes drive the switch, never device names or hinge poses (§5).
- **Flat and dense.** Two columns at most, a flat dashboard, compact transaction rows and no review workflow.
- **Narrow scope.** Accounts, transactions, tags, rules, recurring and budgets (budgets approved December 31, 2026; see “Budgets”). No cash flow, investments, liabilities or goals.

---

## 4. iPhone Duo constraints

### Official (Apple)

- Foldable iPhone: **5.4-inch outer** Super Retina XDR display when closed; **7.6-inch inner** Super Retina XDR display when open. Closed size is described as similar to a passport; the outer display is about 90% of the screen area of iPhone 18 Pro; the inner is 50% larger than iPhone 18 Pro Max.
- **Both displays share the same aspect ratio**, so content scales proportionally when folding or unfolding.
- iOS 27: Lock Screen controls, **Home Screen Dock**, app navigation, and toolbars move **to the side** to maximize vertical content space. When open, two Home Screen pages appear, with Today View on the left. The status cluster is a circular, flexible system in the corner. The **Dynamic Island is vertical on the side** of both displays.
- Poses include: closed (outer), fully open (inner), partially folded like a book, set down like a laptop, standing on its edges, and flipped (content moves to the appropriate display). Split View multitasking is supported on the inner display. Apple Pencil (USB-C) is supported later.
- **Size classes, not poses or idioms.** Compact width on the outer display; regular width on the inner display. Do not invent a layout per pose. Do not key layout off `userInterfaceIdiom`, `UIScreen.main`, interface orientation, or hardcoded device sizes. On the inner display the app should feel like a natural extension of its iPad layout. An iPhone app can now be regular width.
- **Split views** expand on the inner display and collapse to a single pane on the outer display, like compact vs. regular on other iPhones. In a book pose, system split views adjust column widths and margins around the fold. Prefer an even number of columns in grids so content divides cleanly.
- **Reserved regions:** outer camera (always; expands into Dynamic Island); inner camera (only when the camera is active, otherwise hidden); **folding / division region** (active only when partially folded; content should move away from the center curve). Use `ReservedRegion` / `reservedRegions(kind: .division)` for custom views. Sheets, alerts, and menus are moved by the system.
- **Arrangement views** (`ArrangementView` / `UIArrangementViewController`) can split or overlay a primary and secondary view based on size and reserved regions. Keep navigation containers *outside* arrangement views.
- **Vertical controls:** on the outer display, and on the inner display in landscape, toolbars, tab bars, and navigation sit on the **side**. Exception: the inner display in portrait has enough height for standard horizontal bars. In Split View multitasking, each app’s controls sit on its **outer** edge (the left app’s bars are on the left). Controls stay on the same hardware side in RTL. Prefer symbols over text-only toolbar buttons (text keeps a horizontal bar). Give every non-text item both a title and a symbol. Use the system overflow menu. Default compression: keep the tab bar in navigation-heavy screens; keep the toolbar in task-heavy screens.
- State must survive a fold: it is one scene that moves between displays. Functionality must not be limited to one pose.
- Target **iOS 27.1 SDK or later** so the app fills the display and vertical bars appear under the status cluster. iOS 26 SDK apps sit in a centered window with empty margins when open.

### [UNVERIFIED] measurements (simulator only, not Apple)

Reported from Xcode 27.1 simulator (October 2026), may differ on hardware:

| | Outer (closed, portrait) | Inner (open, landscape) |
|---|---|---|
| Size classes | compact width, regular height | regular width, regular height |
| Points | 466 × 678 | 951 × 669 |
| Pixels | 1398 × 2034 @3x | 2853 × 2007 @3x |
| Safe area (T/L/B/R) | 0 / 0 / 34 / 84 pt | 0 / 0 / 34 / 84 pt |
| Content area | ~382 × 644 pt | ~867 × 635 pt |
| Corner radius | ~59 pt | ~59 pt |

Practical takeaways if these hold: there may be **no top status-bar inset** (time lives in the trailing column); an **~84 pt trailing column** is reserved for system controls; layouts must read each edge’s safe area independently (asymmetric). Debounce layout during the short unfold resize animation. **Do not hardcode these numbers.** Use safe-area insets, layout margins, and `onGeometryChange`.

---

## 5. Navigation structure

### Destinations

| ID | Label | SF Symbol | Role |
|---|---|---|---|
| `dashboard` | Dashboard | `square.grid.2x2` | Monthly spending, recent transactions, top tags. |
| `transactions` | Transactions | `list.bullet.rectangle` | All activity, search and pending filter. |
| `tags` | Tags | `tag` | Every tag (category) with this month's spend; tag detail. |
| `recurring` | Recurring | `repeat` | Monthly schedule, history and suggested payments. |
| `accounts` | Accounts | `building.columns` | Accounts by type with aligned balances. |
| `settings` | Settings | `gearshape` | Connections, data and local Help; toolbar sheet. |

Recurring sits between Tags and Accounts. The same monthly summary and date-ordered payments appear at both widths. The calendar starts collapsed at compact width and expanded at regular width. Upcoming rows open a payment sheet, and paid rows open their original transactions.

Accounts opens directly into its grouped list, without a net-worth hero. A tag has an emoji, a name and a hue. Tags can be organized into collapsible groups; there is no rebalancing. A tag or a group can carry a monthly budget (data layer only so far; see “Budgets”).

### Compact width (folded / outer display): native paging

- A horizontal `ScrollView` with native `.paging` holds Dashboard, Transactions, Tags, Recurring and Accounts. Pages follow horizontal finger movement and settle or cancel with native paging physics. The viewport reaches the bottom edge without a hidden page-control inset. There is no tab rail or floating action button.
- Paging loops in both directions, including Tags ↔ Dashboard, in compact and regular layouts. The compact title strip continues through the same loop; regular sidebar selection fades between the first and last rows at that boundary. The closed outer display supports portrait only; the unfolded inner display remains freely resizable and rotatable.
- The pager has a fixed 16-point alpha fade immediately beyond its trailing content edge, within the system-provided trailing safe area. It is part of the rendering mask, not a panel that appears during a swipe. Resting amounts stay fully opaque, page geometry is unchanged, and Reduce Transparency disables the extension.
- One `NavigationStack` surrounds the native pager. Its visible route derives from the selected transaction, account or tag in `AppState`, preserving detail through folding and page changes.
- One fixed 17 pt headline strip sits above the pager, outside its scrolling views. The active page leads at the left (Dashboard, Transactions, Tags, Recurring or Accounts); following names remain in the same continuous view and fade toward the trailing edge. Measured page movement drives slight parallax, disabled for Reduce Motion. The strip never minimizes on vertical scroll. Resting labels have a content inset, but clipping happens at the viewport edge so outgoing titles slide fully offscreen. Search, the transaction filter and Settings share a native bottom toolbar group; Duo places this at the bottom of the side bar, with Settings last. Help lives inside Settings. There is no manual-entry button.
- Search opens from the magnifying-glass action into a global results sheet. There is no search field above the page content. Pull-to-refresh uses the existing sync controller on Dashboard and each list, including Tags and Settings.
- Settings is a sheet above the adaptive shell, preserving the underlying page and surviving folds. The same Settings action is available in the regular content toolbar.
- Standard safe areas and equal content gutters provide spacing around Duo's system controls. Charts keep their inspection gestures; details use native back navigation.

### Regular width (unfolded / inner display, and iPad): sidebar and content columns

Transactions:

```
┌─────────────┬──────────────────────────────────────────┐
│ Dashboard   │ Transactions                             │
│ Transactions│ Full-width list                          │
│ Accounts    │                                          │
│ Tags        │ Tap a row → detail replaces this list    │
│ MY ACCOUNTS │ Native Back → return to list             │
│ …           │                                          │
│             │                 Floating Search/Settings │
└─────────────┴──────────────────────────────────────────┘
```

- **Appearance-adaptive sidebar** (bone white in light mode and neutral black in dark mode): the AnyFinance heading and five destinations, **MY ACCOUNTS** grouped by type with collapsible groups (dot, name, balance), with no footer section. Settings and Search live in the content toolbar. Keep its measured width unchanged.
- Transactions has **two columns**: sidebar | list, with transaction detail presented in a bottom sheet on tap. Dashboard is sidebar | canvas. Accounts and Tags also use sidebar | list, pushing detail on tap.
- Search opens from a native `.bottomBar` magnifying-glass action in the content navigation stack. No sidebar search field.
- Every regular destination uses the same measured sidebar/content shell and shared navigation stack.
- Tapping an account in MY ACCOUNTS opens it in Accounts. Tapping a transaction on Dashboard presents a bottom sheet; dismissing it returns to Dashboard.
- A connected keyboard gets menu-bar commands and shortcuts for the same navigation (README, "Keyboard shortcuts"; `docs/architecture.md`, "Keyboard commands"). They add no visible UI.

### Fold, book pose, and Split View

- Folding collapses the split view to the currently focused pane (list *or* detail). Unfolding restores both and the previous selection. Scene phase stays active; do not reset navigation or scroll state.
- In a partially folded book pose, keep interactive controls out of the division region. Let `NavigationSplitView` sit on either side of the fold (list left, detail right) so the crease becomes a natural divider. Do not place a single full-width chart across the crease; split it or inset it.
- When AnyFinance shares the inner display with another app, use the compact or intermediate layout, not a cramped three-column sidebar. Hide the sidebar if width is insufficient; fall back to the compact tab structure.

---

## 6. Screen specifications

Shared chrome on every screen: title, timeframe or filter controls in the toolbar, sync status (last successful SimpleFIN sync, as relative time). Hero amounts use tabular lining figures (see §9).

### 6.1 Dashboard

**Layout reference update (Nov 13):** compact title row, prominent spending total and a compact difference directly below it, then a tall graph spanning the available content width. Graph height follows measured section width (0.9×, clamped to 240–360 pt; 300 pt before measurement). These are design proportions, not device dimensions. Scrubbing updates the existing headline without moving the graph. Recent transactions follows below.

**Purpose.** See spending at a glance and the newest account activity.

**Flat sections** use one set of equal content gutters inside the system safe areas. No rounded card containers,
shadows, outlines or extra inner padding. Thin dividers separate sections.

1. **Monthly spending.** One month-to-date amount above a directional arrow, dollar difference and percentage, then a neutral Today/date label.
   No additional monthly heading or comparison sentence. The current month uses a solid line. Tap the dashed
   month's name and caret to select an earlier month across Dashboard, Tags and tag details. The legend contains
   no amounts. Hold for 0.5 seconds to inspect. Moving before the hold completes
   scrolls vertically or pages horizontally. After the hold, dragging moves a narrow band, crosshair and both points
   continuously along the line segments, updating the same total and difference with native rolling digits and
   the selected date. Reduce Motion uses immediate updates. Scrubbing past today shows the comparison amount
   and date alone, including any extra days in a longer comparison month. A shorter month carries forward
   its last actual date and total. Releasing restores today, with no separate
   readout, reset button or reserved footer space. VoiceOver also identifies interpolated values and supports
   day-by-day adjustment. Pending regular outflows count; income and transfers do not.
2. **Recent transactions.** The newest eight transactions, including pending activity, grouped by
   caps date headers. Shared merchant/tag/amount rows, without review checkboxes. View all opens Transactions
   with the All filter; tapping a row opens its detail.
3. **Top tags.** This month's spending ranking, with a Tags / Groups toggle when groups exist and a View all link.
   Multi-tag totals overlap and are not a breakdown of monthly spending.

**Compact.** One column with compact, equal content gutters. A native pager moves between screens interactively;
Settings is a toolbar action. Chart inspection retains its own gesture and detail navigation keeps its back gesture.

**Regular.** Spending spans the canvas. Recent activity and top tags share a row only above the measured
1,000 pt breakpoint; otherwise sections stack. Chart inspection supports VoiceOver adjustment by day.

### 6.2 Transactions

**Purpose.** Search, filter, review, recategorize, split, and export activity.

**List row.** The same one-line merchant, tag pill, and trailing amount as Recent transactions. Regular widths add a dimmed account beside the merchant; compact widths omit it. Pending amounts are muted. Accessibility text sizes stack the content. Rows have a 28-point minimum (44 at accessibility text sizes) with no additional vertical list insets. Horizontal bars use equal side gutters: 20 points at regular width, 16 at compact. Side-bar layouts keep a 16-point leading gutter and use the native trailing inset. Compact caps date labels group the rows without native section-header minimum heights.

**Toolbar.** Native Filter menu on both layouts. Manual entry is outside scope.

**Filters.** All and Pending, plus live search over merchant, original description, tag and account. An active filter appears as a monochrome capsule above the list. (More filters later.)

**Detail.** The date leads the first row. Pending aligns above the amount at the trailing edge. Long merchant names wrap while the amount stays on the first baseline. Matching account and type chips appear underneath. Open the account or change type by tapping its chip. If the chips do not fit, stack them without clipping the account name or last digits. Tags sit below and open the same picker as row tags. Any applied rule and Splitwise status follow. Show the original bank description when it adds information, then the editable note. Keep Close, Delete transaction, Create rule and Splitwise in the native toolbar.

**Compact.** Tapping a row opens a sheet above the current page. There is no manual-entry action.

**Regular.** Sidebar | transaction list. Tapping a row opens its detail in a bottom sheet; there is no third column.

### 6.3 Accounts

**Purpose.** A clear list of connected accounts and their balances. No net-worth hero, net-worth chart, or timeframe controls.

**Body — accounts by type.** Flat, full-width groups with combined balances. Each row aligns the account name and institution on the left with balance and optional credit utilization on the right. At accessibility text sizes the balance stacks below. Hidden accounts remain in a separate section so they can be restored.

**Account detail.** Account balance, institution/type, update time, available balance and credit information when supplied, and recent transactions. Account settings remain in the native toolbar.

**Compact.** Grouped account list; tapping an account pushes detail. **Regular.** The sidebar sits beside the grouped account list. My Accounts groups start collapsed and keep their state when folding. Opening an account from either location pushes the same detail.

### 6.4 Tags

**Purpose.** See spending by tag. Budget amounts and “left to spend” are in scope since December 31, 2026, but this screen does not show them yet; that design starts in Paper (see “Budgets”).

**List.** A flat total and compact current/previous-month trend, then tags under collapsible group headings. Headings show a chevron and group spending, with an adjacent options menu for editing. Expanded rows show the tag's amount and a thin comparison bar on a shared scale. Groups start expanded and preserve their state through navigation and folding. Ungrouped tags use the same disclosure behavior. Group creation/reordering remains in the toolbar, without a duplicate controls section at the bottom.

Totals come from transactions counted once. Individual tags can overlap; their bars compare amounts rather than imply additive percentages of a whole.

**Detail.** The tag pill, amount and compact month-comparison trend, then transactions under date headers. Tapping a transaction opens it in Transactions. Both charts use the same half-second hold and continuous inspection as Dashboard, with one selection haptic when the hold is recognized.

**Compact.** Tags is a page in the native pager; detail is a push. **Regular.** Sidebar | tags list | tag detail.

### 6.5 Tag pills (used everywhere)

One component, `TagPill`: rounded, tinted background, the tag's **emoji**, then the **uppercase bold** label in the **tag color**. It never truncates or wraps (a row changes arrangement instead). Assigned tags always display, including on transfers. Untagged transactions show no tag pill. Transaction details offer a plain Add tags action; the picker retains No tags as the clear-selection choice. Transfers show a small monochrome opposing-arrow symbol beside the amount, rather than a tag-style pill. Transaction type remains separate from tag assignments and spending eligibility.

### 6.6 Settings

Compact, separator-free native lists with bone-white surfaces and 44-point controls:

- **Connections** — Plaid, Apple Wallet, SimpleFIN, in that order, each opening its own page. Plaid separates bank connections from options; bank status, reconnect and disconnect live on the bank’s detail page.
- **Tools** — Rules and Splitwise. Rules use a card/account, a title condition, or both; no custom name is required. The native AI toggle applies only to new imports. Retag all with AI has an explicit destructive warning and always skips rule matches.
- **Other** — About, including Help, privacy and Storage & reset.

The rule editor starts with a native **Match by** segmented control: **Account/card**, **Title**, **Both**. Only the chosen conditions appear. Account/card requires one or more accounts and matches any transaction on them; Title requires text and matches across all accounts; Both requires text and accounts, with both conditions satisfied. Title matches the merchant or original description using Contains or Exactly matches; the title text field sits below this selector. Existing rules infer their mode; transaction-created rules prefill Both. Inactive draft fields are retained while switching but never enter the preview or saved rule. At accessibility text sizes, the control becomes a native menu to keep full labels readable. Tags and the dated preview follow the conditions. The top matching rule wins. New rules start at the top, newest first; native drag handles change priority. Edits keep their position, and manual tags remain protected. Reordering does not immediately retag historical transactions.

### Saved filters

Filters can be named and saved from the Filter sheet. Each saved filter has its own native toolbar button beside Filter on Dashboard and Transactions, at both widths. Its symbol uses the name’s first Latin letter or digit (bookmark fallback), fills when selected, and retains the full name as the accessible title. Tapping applies shared criteria while staying on the current page. Long-press opens Edit filter. The left navigation panel stays focused on Dashboard, Transactions, Tags and Accounts; there is no aggregate Saved filters toolbar button.

The Saved filters list inside the Filter sheet remains available for choosing, renaming and deleting presets. Loading into the editor is a draft: Cancel changes nothing; Apply uses it without overwriting it. Update saved filter replaces that preset; Save as new filter creates another. Deleting a preset leaves current criteria and transactions intact. All criteria persist locally across relaunches; removed tag/group/account IDs remain restrictive.

**Compact.** Settings opens as a sheet with a flat, separator-free list and standard pushes. Close returns to the same page.

**Regular.** Settings opens from the content toolbar as the same sheet, with a navigation stack for its subpages.

---

## 7. Folded vs. unfolded, by screen

| Screen | Compact (outer, 5.4") | Regular (inner, 7.6") |
|---|---|---|
| Shell | Native pager, fixed title strip, bottom Search/Settings actions | Bone-white sidebar (destinations, MY ACCOUNTS) + content; floating Search/Settings |
| Dashboard | Flat, single-column sections | Full-width spending, recent transactions and top tags |
| Transactions | List → push detail | Sidebar \| list \| detail (list always visible) |
| Accounts | Flat grouped account list → push | Sidebar \| overview \| account detail |
| Tags | List → push detail | Sidebar \| tags list \| tag detail |
| Settings | Toolbar sheet | Toolbar sheet |
| Book pose | n/a (outer display) | List and detail sit on either side of the fold; no full-width control on the crease |
| App Split View | n/a | Fall back toward compact if the column is narrow |

---

## 8. Interaction patterns

### 8.1 Transaction navigation

Open a transaction from its current destination without changing pages. A transaction bottom sheet preserves the originating page and nested account/tag details across folding. Dismissal returns to the caller. No review queue, review state, badge, checkbox, or review filter exists.

The sheet's native toolbar includes Delete transaction (trash). A destructive confirmation explains that removal is local to AnyFinance, stays removed on sync, and leaves the bank account and any Splitwise expense unchanged. Cancel keeps the sheet open. Successful deletion closes it to its originating page and updates totals; a failed save keeps the transaction visible with an error.

### 8.2 Row interactions

Tap the merchant or amount to open the transaction. Tap its tag (including +N) to edit tags directly without opening detail. Transaction tag controls fill the 28-point row height, growing to at least 44 at accessibility text sizes. Picker choices use 28-point rows and tag lists use 32-point label rows; both grow to at least 44 points at accessibility text sizes. Merchant text uses the former compact minimum (14.5 points at the default text size), scales with Dynamic Type, and never shrinks according to name length.

The No tags bucket on Tags (and Top tags on Dashboard) opens a live, date-grouped list of every untagged transaction in visible accounts, including older history, pending items, income and transfers. Its displayed spend remains the current month's eligible spending. The list has no recent-row cap or inherited dashboard filter; adding tags removes the transaction from it. Opening details and going Back preserve the originating page.

### 8.3 Tag picker

A detented sheet with a flat, alphabetical flow of tag pills, selected outlines, No tags, Close and Done. No search, groups, separate selected section, or inline tag creation. Done saves the full set on only that transaction. New tags are created in Tags management.

### 8.4 Rules

The implemented rule engine supports case- and diacritic-insensitive exact/contains matching against merchant and original description. Sync applies the first matching stored rule, while protecting manual tags. Manual tagging never affects other transactions.

Settings → Rules lists rules in execution order. Tap a row to edit; create from the native New rule toolbar action;
delete from the editor or a row's swipe/context action, with confirmation. The editor has an account/card selection, optional exact/contains title or description match, and target tags. At least an account or a title is required. Rules have no custom name. Preview lists up to three eligible matches and their total count.
An explicit, initially-off toggle applies the saved rule to existing matches now. This respects earlier rules and manual
tag sets, including a user's explicit No tags choice. Automatic assignments may be replaced. Edits retain priority, and
deleting a rule leaves existing assignments intact. Writes must succeed before the sheet dismisses. Manual precedence
reordering and a post-tagging rule prompt are not implemented.

### 8.5 Bulk edit

Not implemented. Do not introduce review controls or checkboxes.

### 8.6 Other

- **Split** a transaction from detail; child rows remain linked.
- **Export** on regular-width Transactions exports the current filter; Settings can export all.
- **Pull to refresh** requests a SimpleFIN sync, subject to the daily request budget; if a sync already ran recently, show “Up to date” rather than hitting the API.
- Haptics: light impact on review, success on rule created. None on ordinary scrolling.

---

## 9. Visual system (warm neutral)

Light-mode canvas, list, sheet and sidebar surfaces share bone white (`#F9F6EE`). Typography, charts, icons and status use neutral ink. Accent color is limited to the category/tag chip palette in §9.5.

### 9.1 Surface and ink tokens

Use semantic names, not raw hex, in code. Hex below is the default reference.

**Light**

| Token | Hex | Use |
|---|---|---|
| `bg.canvas` | `#F9F6EE` | Bone-white screen background |
| `bg.grouped` | `#F9F6EE` | Matching list background |
| `bg.elevated` | `#F9F6EE` | Matching sheets and sidebar surfaces |
| `bg.inset` | `#EAE6DC` | Warm neutral well and selection fill |
| `bg.inverse` | `#000000` | Filled primary buttons, hero marks |
| `ink.primary` | `#000000` | Titles, amounts, selected |
| `ink.secondary` | `#3C3C43` at 60% | Subtitles, axis labels, dates |
| `ink.tertiary` | `#3C3C43` at 30% | Placeholders, disabled |
| `ink.inverse` | `#FFFFFF` | Text on inverse fills |
| `line.subtle` | `#3C3C43` at 12% | Hairline separators |
| `line.strong` | `#3C3C43` at 24% | Chart axes, outlined bars |
| `fill.chart` | `#000000` at 88% | Primary series |
| `fill.chartMuted` | `#000000` at 28% | Comparison, secondary series, debt |
| `fill.pace` | `#000000` at 70% | Meter fill (credit utilization) |
| `fill.paceTrack` | `#000000` at 10% | Meter track |

**Dark**

| Token | Hex | Use |
|---|---|---|
| `bg.canvas` | `#000000` | Screen background |
| `bg.grouped` | `#000000` | Grouped background |
| `bg.elevated` | `#1C1C1E` | Cards, sidebar |
| `bg.inset` | `#2C2C2E` | Wells, search |
| `bg.inverse` | `#FFFFFF` | Filled primary buttons |
| `ink.primary` | `#FFFFFF` | Titles, amounts |
| `ink.secondary` | `#EBEBF5` at 60% | Subtitles |
| `ink.tertiary` | `#EBEBF5` at 30% | Placeholders |
| `ink.inverse` | `#000000` | Text on inverse fills |
| `line.subtle` | `#545458` at 65% | Separators |
| `line.strong` | `#EBEBF5` at 28% | Axes |
| `fill.chart` | `#FFFFFF` at 92% | Primary series |
| `fill.chartMuted` | `#FFFFFF` at 32% | Secondary series |
| `fill.pace` | `#FFFFFF` at 80% | Meter fill (credit utilization) |
| `fill.paceTrack` | `#FFFFFF` at 14% | Track |

Follow the system appearance by default (Settings can force light or dark). Dashboard sections are flat, separated by spacing and subtle dividers, without enclosing card backgrounds or shadows.

The Dashboard spending-difference arrow, dollar amount and percentage use green `spendingBelow` when lower
and orange `spendingChange` when higher. Equal spending, the total and the date remain neutral, and
the arrow and VoiceOver description communicate direction independently of color.

**Do not use** navy backgrounds, blue selection tints, or green/red transaction amounts. Selected sidebar row: `bg.inset` fill plus `ink.primary` type, not a colored highlight. Positive and negative amounts are distinguished by an optional leading `+` / `−` (Settings, default on for inflows) and by position, not by color.

### 9.2 Typography

All type is **SF Pro**. Use SF Pro Display for sizes 22 pt and up; SF Pro Text below that. Money and axis figures use **tabular lining figures** (`.monospacedDigit()`).

| Style | Face | Size / weight / leading | Use |
|---|---|---|---|
| `heroAmount` | Display | 34 pt, regular, 41 | Free-to-spend, net worth, cash-flow totals |
| `title1` | Display | 28 pt, semibold, 34 | Rare screen titles if not in the nav bar |
| `title2` | Display | 22 pt, semibold, 28 | Card titles’ numeric highlights (“$1,006 left”) |
| `headline` | Text | 17 pt, semibold, 22 | Row primary (merchant, account name) |
| `body` | Text | 17 pt, regular, 22 | Notes, settings, explanations |
| `callout` | Text | 16 pt, regular, 21 | Secondary labels |
| `subhead` | Text | 15 pt, semibold, 20 | Section headers (“To Review”, “This month”) |
| `footnote` | Text | 13 pt, regular, 18 | Dates, sync time, comparison captions |
| `caption` | Text | 12 pt, medium, 16 | Chip labels, timeframe chips, chart labels |
| `amount` | Text | 17 pt, medium, 22, tabular | List amounts |
| `amountSmall` | Text | 13 pt, medium, 18, tabular | Sidebar balances, movers |

Letter spacing: default. Do not tighten hero amounts below system defaults. Dynamic Type is required; test from AX1 through AX3. Hero amounts may scale down one step on the compact outer display if a wrapped amount would collide with the chart, but must not truncate mid-digit.

### 9.3 Spacing and shape

- 8 pt grid. Default horizontal margin: **16 pt** from the layout margin, not from the raw screen edge (safe area + margin already account for the side bars).
- Dashboard sections have no nested padding or card containers. Use equal 16 pt content gutters inside system safe areas, with separators between sections.
- General list rows use a 44 pt minimum with 4 pt vertical insets. Dense transaction rows use 28 pt with no extra row inset or inter-row gap. Chip height: 20 pt; chip horizontal padding: 6 pt; capsule shape.
- Dashboard and chart summaries are flat. Rounded controls use shared radius tokens; never hardcode a device display radius.
- Timeframe chips: 28 pt high, capsule, `bg.inset`, selected = `bg.inverse` + `ink.inverse`.
- Charts: 1.5–2 pt stroke for the primary series; 1 pt dotted for comparison or ideal pace; no gradient fills except a 12% fade under a net-worth area chart in the same ink color.

### 9.4 SF Symbols

Use outlined symbols at Regular width in toolbars and the tab bar; filled variants for the selected tab and for completed states (reviewed = `checkmark.circle.fill`). Point size follows the bar (typically 17–22 pt). Always provide a title alongside a symbol for toolbar items.

Additional symbols: `magnifyingglass`, `arrow.clockwise`, `plus`, `square.and.arrow.down` (export), `line.3.horizontal.decrease.circle` (filter), `checkmark` / `checkmark.circle`, `tag`, `arrow.triangle.branch` (split), `ellipsis`, `exclamationmark.circle` (connection needs attention), `lock.fill` (Face ID), `circle` (unreviewed).

### 9.5 Category and tag chip palette

The only chromatic color in the product. Used on tag pills and the 8 pt dot that identifies a category in a list. Not used for net-worth change, utilization, or buttons.

Eight hues plus a neutral. Each token has a **fill** (chip background at ~22% opacity, or a solid dot) and a **ink** (label and border) tuned for contrast on both light and dark canvases. Users pick a color when creating a category or tag; the same palette is used for both.

| Name | Light ink | Dark ink | Intended use hint |
|---|---|---|---|
| `tag.blue` | `#0B57D0` | `#7CABF7` | Default / general |
| `tag.teal` | `#0F7B7B` | `#5EEAD4` | Utilities, housing |
| `tag.green` | `#1B7F3B` | `#5FCF7A` | Groceries, income tags |
| `tag.gold` | `#8A5A00` | `#F5C84C` | Shopping, personal |
| `tag.orange` | `#C93400` | `#FF8A4C` | Transport, car |
| `tag.pink` | `#C0176A` | `#FF7AB6` | Dining, entertainment |
| `tag.purple` | `#6B3FA0` | `#C9A4FF` | Subscriptions, health |
| `tag.gray` | `#5C5C5C` | `#C7C7CC` | Other, uncategorized |

Pill anatomy (`TagPill`): rounded capsule, background a ~22% tint of the hue, the tag's emoji, then an uppercase **bold** label in the **hue** (`caption` bold). Under Increase Contrast the tint becomes a neutral well with a hairline. Do not set the entire pill background to the full-saturation hue.

If a user needs more than eight, reuse the palette; do not invent a ninth hue in v1. Settings → Accessibility may offer a “shape + color” mode (dot, square, diamond, stripe) for color-vision deficiencies; shapes are **additive**, they do not replace the hue.

---

## 10. Accessibility and motion

- Dynamic Type, VoiceOver labels on all amounts (“1,006 dollars spent in November, 88 dollars more than last month so far”), VoiceOver actions for transaction details and tag editing.
- Reduce Motion: skip the unfold layout crossfade; snap to the target size class. Charts draw without interpolation.
- Increase Contrast: use `line.strong` and solid chip dots (no 22% tints).
- Use 44 pt touch targets for standard controls. The requested dense transaction rows use 28 pt, growing at accessibility text sizes. Side-bar items are a system concern; in-content buttons must still clear the trailing reserved column.
- Amounts never rely on color alone: always include `+`/`−`, words ("more", "less"), or an arrow symbol.
- Face ID / Optic ID gating must not trap the review queue mid-gesture; cancel swipes if the app backgrounds for auth.

---

## 11. Open questions and unverified items

1. **Exact Duo point sizes, pixel dimensions, and the 84 pt trailing inset** — third-party simulator measurements only. Re-measure on the iPhone Duo simulator / hardware and rely on safe-area APIs, not constants.
2. **Official HIG wording** was read in part via a third-party v27 mirror. Confirm against Apple’s “Designing for iPhone Duo” HIG page before implementation reviews.
3. **Swipe actions** in §8.2 are a proposal.
4. **Investments, liabilities and cash flow** are out of scope (Nov 12, 2026); revisit only through an explicit scope decision. **Budgets** were brought into scope by such a decision on December 31, 2026 (see “Budgets”).
5. **Goals** are omitted. Revisit if savings goals are wanted in v1.
6. **“iPhone Duo” inner portrait** may keep horizontal bars (Apple HIG). Test; do not assume the tab bar is always vertical on the inner display.
7. **SimpleFIN request budget (~24/day)** affects how often “Sync now” is offered, not the layout, but the last-sync caption on Accounts should be honest when a sync is deferred.

---

## 12. Layout summary

The information architecture is AnyFinance's own: a sidebar and content column at regular width, native paging at compact width, a full-width Transactions list with a detail sheet, grouped Accounts, and tag lists with comparison bars. There are no cash-flow, investment or goal sections. Budgets are in scope but have no screen yet.

---

*End of spec. Implementation should follow size classes, system bars, and the monochrome tokens first; visual polish second. When in doubt, keep the two-column information architecture and the monochrome tokens.*


### November 13 spacing and interaction refinement

The fixed compact page-title strip retains a 44-point tap area without extra vertical padding. The root navigation bar is hidden so an empty title does not reserve another row; pushed details restore their native navigation bar. Compact tag actions share the native bottom toolbar with Search and Settings. List content starts with zero top content margin, and section headings align with the 16-point row gutters; native safe areas remain intact. Tag charts use the shared monthly-spending model and system chart component. The AI switch's native green on state is an intentional control-state exception to the neutral chrome.

### Spending exclusions and transaction density

Each tag has an **Include in spending totals** switch, on by default. Turning it off excludes the entire transaction from spending totals, both months of comparison charts, top tags, and group totals, even when the transaction also carries included tags. The setting applies immediately to historical data without removing transactions, changing tag assignments, or altering account balances. Excluded tags stay visible with an “Excluded” label; their detail keeps the transaction list. Existing stored tags remain included.

The Transactions list uses `afTransactionList`, `afTransactionRow`, and `afTransactionDateRow`. `TransactionRow` owns a 28-point standard minimum (44 at accessibility text sizes); its list adds no vertical row insets or row spacing. Date headings are compact noninteractive rows with header accessibility traits and 8/4-point top/bottom insets. Layouts with horizontal bars use equal gutters on both sides: 20 points at regular width, 16 at compact. Layouts with vertical side bars use a 16-point leading gutter and the native trailing inset. Do not layer `afPlainRow` onto transaction rows: it adds another vertical inset. Accessibility text sizes may grow vertically.

### November 13 simplification

No third columns remain. Tags lists have no separators, compact row insets, and thin group spending bars on an independent group scale. All pills use an 11-point semibold caption, 20-point minimum visual height, and 6-point horizontal padding, while controls retain normal touch targets. The system reserves Duo's side-control area; content adds no further trailing gutter inside it. Compact layouts with horizontal bars use a 16-point trailing gutter.

Compact transaction rows use one 28-point height across Recent transactions, Transactions, and tag/account histories, without extra row gaps. Merchant and tag typography stay unchanged; accessibility text sizes retain the larger stacked layout.

Transaction detail uses a native medium/large bottom sheet at either width. Tag selection opens expanded with compact outlined selections and no separate circles or learning footer; larger collections remain scrollable. Consecutive transaction rows have exactly 8 points between their 20-point tag pills at the default text size.

Tag and group lists share 32-point label rows, reduced to 8-point horizontal content gaps, with 4-point comparison bars. Group top spacing is 4 points. The picker uses 28-point choices with 4-point flow gaps, and tag flows in details also use 4-point gaps. Accessibility text sizes retain larger controls. Tag rows do not expose swipe actions: tap opens detail; long-press offers Edit tag and Delete tag.

The compact pager uses a fixed 16-point rendering mask beyond the trailing content edge. It does not animate in or out or fade resting amounts. With Duo's vertical side bars, compact rows, charts and group headings share zero extra trailing inset, retaining the system safe area and the 16-point leading gutter; with horizontal bars they share a matching 16-point trailing gutter.

Dashboard keeps the “Top tags” heading and both mode-button widths fixed. The ranking area measures both modes and holds its height, so switching to fewer groups at the bottom does not clamp the list offset or move the controls. Only the chosen ranking is interactive or exposed to accessibility.

### November 13: fixed navigation, edge fades and filters

Navigation titles remain pinned during scrolling and detail navigation. With vertical native bars, the opened content column uses a fixed 44-point heading and no reserved native title row; horizontal bars retain native inline titles with never-minimize behavior. The expanded content column uses the same native horizontal pager as the compact layout; the sidebar highlight moves continuously between measured row bounds with fractional page progress, and sidebar taps animate paging. Reduce Motion uses discrete selection. AnyFinance scrolls with the sidebar destinations, with an 8-point gap below the name. When the expanded display has horizontal bars, the sidebar brand shares the top band with the page title. Content aligns to the title with 20-point gutters on both sides. Vertical bars retain the 16-point leading gutter and native trailing inset.

Both horizontal pager edges fade smoothly. The leading fade occupies the existing gutter and the trailing fade extends at most 16 points into the system safe area. A 16-point top mask softens content as it scrolls beneath the fixed compact heading; resting content remains opaque. Native regular titles use a soft scroll-edge effect. These effects do not add layout padding or animated panels and honor Reduce Transparency.

Dashboard and Transactions expose Filter in the native side controls. The shared filter sheet supports merchant/bank-description text, minimum/maximum absolute amounts, pending/posted status, transaction type, multiple tags, tag groups and accounts, no tags/ungrouped tags, and inclusive start/end dates. Fields combine with AND; selections within a field use OR. Apply commits, Cancel discards, Reset clears the draft, and active filters can be edited or cleared from either screen. A Clear filters symbol appears beside Filter only when active; there is no inline summary row to shift content. All dashboard calculations use matching transactions, including both comparison months. Amounts are matched in the transaction's own currency without conversion. Group header actions on Tags use a long press instead of an ellipsis button.

Side toolbar actions transition with a short native animation as the destination changes. Their presentation state is separate from interactive page progress, so swiping remains directly controlled by the finger. Reduce Motion disables the control transition.

### Toolbar ordering — November 15, 2026

On Duo, Filter and the conditional Clear filters action use the native top-trailing toolbar. Settings then Search occupy the native bottom toolbar, placing Search lowest in the side control region. Compact keeps its fixed title strip and removes only the extra native top inset when bars are vertical. At compact horizontal-bar widths it keeps the existing bottom-toolbar fallback. Action changes still use the existing animated toolbar destination.


### Editable transaction type — November 15, 2026

Transaction details have a compact Type menu for Regular, Income and Transfer. The choice saves before updating the display, leaves tags and the signed amount intact, and persists through bank syncs. Transfers display a small text-sized `arrow.left.arrow.right` beside their magnitude in rows, details and rule previews; ordinary inflows retain the `+` sign. VoiceOver announces transferred in/out. Type controls spending eligibility independently of tag exclusions.

---

## Budgets (scope change, December 31, 2026)

The owner approved budgets on December 31, 2026. The scope is now accounts, transactions, tags, recurring expense tracking and budgets. Investments, cash flow, liabilities and goals remain out of scope.

**What a budget is.** A monthly limit for one tag, for one tag group, or for all spending (one optional overall budget). There is one budget per tag, per group and overall. Each is compared with a calendar month's spending to give spent, remaining (“left to spend”) and percent used. Rollover of an unused or overspent amount is modeled as an off-by-default setting and is not applied; alerts, widgets and App Intents for budgets are later work.

**What counts.** Budgets use the same rules as the Dashboard and Tags totals. Regular outflows count, pending included. Income, transfers and refunds (regular credits) do not, so a refund does not give budget back. A transaction carrying a tag that is excluded from spending counts toward no budget. Hidden accounts are left out. A transaction with several tags counts in full under each tag, once per group and once overall, so tag and group budgets overlap and are never summed; the overall budget is measured from transactions. Deleting a tag or a group deletes its budget.

**Visual rule (binding for the future budget UI).** Budgets are black-and-white. The only color on a budget is the tag's own color: its `TagPill` and the matching dot or bar. On track, near the limit and over the limit are shown with words, weight, neutral fills and position, never with red, green, yellow or orange status colors. A group or overall budget has no tag color and is fully neutral.

**Status.** No budget screen exists yet and no snapshot changes. Any budget UI follows the Paper-first workflow below before SwiftUI is written.

---

## Paper Source of Truth & Paper-First UI Workflow

The canonical, editable visual reference for every AnyFinance screen lives in Paper:

- **File:** `https://app.paper.design/file/01MB6ZWRYM19HBKRXC1NQ0E72C`
- **Pages:**
  - `iPhone` — Regular iPhone (402×874 pt, horizontal bars)
  - `iPhone Duo — Folded` — Outer display (466×678 pt, portrait-only, native vertical side bars)
  - `iPhone Duo — Unfolded` — Inner display, portrait (669×951 pt) and landscape (951×669 pt) side by side
  - `iPad` — iPad Pro 13-inch, portrait (1032×1376 pt) and landscape (1376×1032 pt) side by side
  - `Design System` — Color tokens, 8-hue tag palette, and device matrix

**Required workflow for every UI change:**
1. Design the change in Paper across regular iPhone, iPhone Duo (folded, unfolded portrait, unfolded landscape), and iPad (portrait and landscape).
2. Review the Paper design with a different model from the one that will implement it, and resolve all findings in Paper.
3. Build the change in SwiftUI.
4. Verify the build with simulator screenshots across the full device matrix plus the snapshot tests to confirm it matches Paper before merging.
5. Keep Paper updated whenever the UI changes so it stays the source of truth.
