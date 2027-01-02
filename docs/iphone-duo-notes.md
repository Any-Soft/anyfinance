# iPhone Duo developer notes

Researched November 12, 2026 (America/Los_Angeles) from official Apple documentation, Tech Talk transcripts, the Human Interface Guidelines, and Apple’s public product specs. These notes exist because iPhone Duo (announced September 9, 2026) post-dates most model knowledge. **Implementation must follow these official APIs and rules, not guessed dimensions or pose-specific layouts.**

Anything not confirmed in an official Apple source is marked **[UNVERIFIED]**. Do not treat unverified numbers as constraints. Do not hardcode point sizes, safe-area insets, or device-name checks.

---

## 1. What iPhone Duo is (hardware)

Official sources: [Apple Newsroom, September 9, 2026](https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/), [iPhone Duo Technical Specifications](https://www.apple.com/iphone-duo/specs/), [apple.com/iphone-duo](https://www.apple.com/iphone-duo/).

- First foldable iPhone. Closed, people use a compact **outer** display; opened, a large **inner** folding display. A center hinge supports closed, fully open, book-like partial fold, laptop/tent on a table, standing on edges, and flipped use.
- **Outer display:** 5.4-inch (diagonal) Super Retina XDR all-screen OLED. Official resolution **1398 × 2034 pixels at 460 ppi**. Actual advertised diagonal when measured as a rectangle is 5.36 inches (viewable area is less because of rounded corners).
- **Inner display:** 7.6-inch (diagonal) Super Retina XDR all-screen OLED **folding** display, nano-texture finish. Official resolution **1878 × 2670 pixels at 430 ppi**. Actual advertised diagonal 7.58 inches (viewable area less).
- **Both displays share the same aspect ratio**, so content scales proportionally when folding or unfolding (Newsroom).
- The outer display is described as about 90% of the screen area of iPhone 18 Pro, in a closed size similar to a passport. The inner is the largest display ever on iPhone.
- **Physical size (specs):**
  - Open: 6.48 in (164.6 mm) wide × 4.64 in (117.8 mm) high × 0.21 in (5.2 mm) deep.
  - Closed: 3.31 in (84.1 mm) wide × 4.64 in (117.8 mm) high × 0.44 in (11.3 mm) deep.
  - Weight: 8.96 oz (254 g).
- Both displays: Dynamic Island, Always-On, ProMotion up to 120 Hz, True Tone, P3, Haptic Touch. **Apple Pencil (USB-C) is supported.**
- **Cameras:** each display has a front-facing camera. The **outer camera is always visible**, vertically aligned with side controls, and expands into the Dynamic Island. The **inner camera is hidden behind the display until the camera is active**.
- Two colors (Star White, Night Sky). A20 Pro. Pre-orders October 16, 2026; availability October 23, 2026. Runs **iOS 27**.

### Official pixels versus point sizes

Apple publishes **pixels and ppi**, not SwiftUI/UIKit **points**, and not a scale factor.

- Outer 1398 × 2034 is divisible by 3 (466 × 678). A third-party Xcode 27.1 simulator writeup reported those exact point sizes for the outer display in portrait. That arithmetic is consistent with official pixels **if** the outer display is @3x, but Apple has not published the scale or the point size. Treat **466 × 678 pt as [UNVERIFIED]**.
- Inner official pixels are **1878 × 2670 at 430 ppi**. That **does not** match a third-party simulator writeup that claimed 2853 × 2007 px / 951 × 669 pt @3x for the inner display. Prefer Apple’s published pixels. The inner scale factor and point size are **[UNVERIFIED]**. 1878 and 2670 divided by 3 give 626 × 890; divided by 2 give 939 × 1335. Do not assume either. The open device body is wider than it is tall (164.6 × 117.8 mm), so the natural fully-open posture is a landscape-shaped canvas; which of 1878 or 2670 is the width in that posture is not explicitly labeled in the specs table (Apple writes “1878-by-2670-pixel resolution”).
- **Never hardcode these numbers.** Size from the view, window, `GeometryReader`, or `onGeometryChange`. Re-read size on every change; a fold can resize the app mid-session.

---

## 2. SDK, Xcode, simulator, and deployment target

Official sources: [Prepare — Three steps](https://developer.apple.com/iphone-duo/prepare/), [Get ready for iPhone Duo](https://developer.apple.com/iphone-duo/), [Preparing your app for iPhone Duo](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo), Tech Talk [111461 — Prepare your app for iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111461/).

How much of the display the app uses depends on the **SDK it was built with**, not only the deployment target:

| Built with | Behavior on iPhone Duo (Apple’s wording) |
|---|---|
| **iOS 26 SDK or earlier** | Runs, but will not adapt to all layouts. Open: the app sits in the **center of the inner display with empty space** around the window. Closed: content sits **to the left of the status bar and camera**. |
| **iOS 27 SDK** | Resizes to fill **most** of the inner display, but still **avoids the status bar on the right edge**. |
| **iOS 27.1 SDK or later** | **Optimized.** The app extends to the **full display**. Toolbars and tab bars appear **vertically below the status bar**. This is the experience AnyFinance must ship. Before shipping, confirm content adapts to bars becoming vertical. |

Additional official facts:

- Download **Xcode 27.2** (iOS 27.2 SDK; the iOS 27.1 SDK was the first with full-screen Duo layout) for the **iPhone Duo simulator**.
- In Xcode, choose the **iPhone Duo** simulator and run it in **Device Hub**. On-screen controls let you **open, close, rotate, or fold** the device. Device Hub is also how you preview Split View multitasking (drag via the home indicator). Docs: [Device Hub](https://developer.apple.com/documentation/xcode/device-hub).
- Other test tools Apple lists: the **iOS resizable simulator** in Device Hub, and **iPhone Mirroring on macOS 27** (resize the window to extreme sizes). The iPhone Duo simulator is “the best way to test the full native experience.”
- Xcode 27.1 includes an **App Resizability** skill (formerly the app-modernization skill from WWDC26 “Modernize your UIKit app”). Prompt: “get my app ready for iPhone Duo.” Export with `xcrun agent skills export`.
- `ReservedRegion` is **new in iOS 27.1** (Tech Talk 111461).
- `UIRequiresFullScreen` is still honored, but the app **still resizes** when someone opens or closes iPhone Duo.
- The inner display **does not honor your supported interface orientations**; the app will scale, including in Split View. The outer display’s interface orientation behaves like any other iPhone. Apple encourages landscape support on Duo (people may set it down like a tent).
- **Concentricity** APIs from iOS 26 (`ConcentricRectangle` in SwiftUI, `UICornerConfiguration` in UIKit) are updated for Duo’s screen corners. Use them instead of hardcoded corner radii.

### What AnyFinance should set

- **Build SDK:** iOS 27.2 (Xcode 27.2). Full-screen layout, vertical bars, and `ReservedRegion` arrived with the iOS 27.1 SDK; we now build with 27.2.
- **Deployment target:** **iOS 27.2**. This is a new Duo-first app; we use APIs introduced in 27.1 (`ReservedRegion`, vertical-bar environment values, `ArrangementView` as documented for Duo) and target 27.2. Do not lower the target or silently ship an iOS 26-SDK binary, or the app will sit in a letterboxed window on the inner display.
- **CI runner:** `runs-on: xcode-27`, GitHub’s Xcode 27 image (GA 15 Oct 2026, https://github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available/). `macos-latest` is still macOS 26 / Xcode 26 / iOS 26.5 SDK and cannot build this target. CI selects the newest stable Xcode >= 27.2.
- **CI simulator destination:** only iOS 27.2+ simulators that `xcodebuild -showdestinations` lists as eligible; prefer iPhone Duo. iOS 27.2 has a **Duo-specific** simulator runtime (`com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4`) distinct from the generic iOS 27.2 runtime; both report version 27.2, and a Duo can only be created on the former. CI order: existing Duo on 27.2+; else `simctl create` on an installed Duo-compatible runtime; else `xcodebuild -downloadPlatform iOS`, then create; only if that fails, fall back to the newest eligible iOS 27.2+ iPhone simulator (set `CODE_SIGNING_ALLOWED=NO`) and **say so in the workflow warning and PR**; the fallback will not exercise fold poses or vertical bars. If no eligible 27.2+ iPhone simulator exists, CI fails.

---

## 3. Size classes — official, use these, not idioms or poses

Official sources: HIG [Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) (new page, September 9, 2026); Tech Talk 111461; [Prepare — Three steps](https://developer.apple.com/iphone-duo/prepare/).

**HIG (verbatim principle):** “Supporting the device’s various poses doesn’t mean designing a custom layout for each one: instead, use size classes so your app adapts naturally as it changes size. **A compact width layout for the outer display and a regular width layout for the inner display** give you the fundamentals for every pose. Don’t reinvent your app when it resizes; allow the existing layout to expand based on the available space instead.”

**Tech Talk 111461 (verbatim combinations):**

- **Outer display**, like other iPhone models:
  - Portrait: **regular vertical, compact horizontal**.
  - Landscape: **compact vertical and compact horizontal**.
- **Inner display:** **regular horizontal and regular vertical**. The additional space is why you can show sidebars.

Related official rules from the Prepare page and 111461:

- An iPhone app can now have **any combination of size classes** (Duo plus resizable iPhone Mirroring).
- **Do not choose a layout by idiom.** Search for and avoid `userInterfaceIdiom == .phone` / `.pad`. On the inner display, the app should look like a natural extension of its iPad layout. Code that treats “regular width” as “iPad only” will now run that layout on iPhone.
- **Do not use orientation for layout:** avoid `UIDevice.current.orientation`, `statusBarOrientation`, and `interfaceOrientation` (including `windowScene.effectiveGeometry.interfaceOrientation`). To know if the app is wider than it is tall, compare width and height of the space you have (`view.bounds`, `GeometryReader`).
- **Do not use `UIScreen.main`.** It is ambiguous on a two-display device and “will be deprecated in a future release.” Size from the view or window; in SwiftUI use `GeometryReader` or `onGeometryChange`. Get scale from `traitCollection.displayScale` or `@Environment(\.displayScale)`. Create windows with `UIWindow(windowScene:)`. Access a screen dynamically via `view.window?.windowScene?.screen`.
- Do not compare against a list of known iPhone sizes (`bounds.height == 844`, etc.). Those will not match Duo.
- In SwiftUI, read `@Environment(\.horizontalSizeClass)` and `@Environment(\.verticalSizeClass)`. In UIKit, use automatic trait tracking on `horizontalSizeClass` / `verticalSizeClass`.

**AnyFinance implication:** switch the chrome on `horizontalSizeClass`: compact → native horizontal paging inside `NavigationStack`; regular → sidebar / `NavigationSplitView` (the same two-column layout AnyFinance uses on iPad). That maps to folded outer vs. unfolded inner in the usual postures. In Split View multitasking on the inner display, width can shrink and the compact chrome should return. Do **not** key off a device name, hinge angle, or “am I on the outer display?” check for this switch.

**[UNVERIFIED] / contradicted:** a Developer Forums post claimed “Size class alone reports `.regular` width on both displays.” That conflicts with Apple’s Tech Talk 111461 (outer portrait is compact width). Follow the Tech Talk, and verify on the iPhone Duo simulator. Inner-display **portrait** vs **landscape** size classes are stated as regular/regular for the inner display generally; if a particular pose differs, trust the environment values at runtime, not a table.

---

## 4. Continuity between the inner and outer displays

Official sources: HIG Designing for iPhone Duo; Prepare page; Tech Talk 111461; Tech Talk [111464 — Leverage multiple displays and scenes](https://developer.apple.com/videos/play/tech-talks/111464/); Apple’s iPhone Duo Group Lab highlights on the [Developer Forums](https://developer.apple.com/iphone-duo/) (linked from the official Get Ready page).

- Unfold: the app **expands to fill the inner display**. Fold: the app **returns to the outer display**. This is a **resize and trait-collection change**, not app termination and not (in the usual case) a scene disconnect. The process stays alive.
- **HIG:** “Create a consistent experience across displays. Keep functionality and the state of elements the same between displays. Maintain your app’s information hierarchy, but show an additional level of hierarchy on the larger inner display if it makes sense. Mail, for example, shows either a list of emails (primary) or an email (secondary) when the device is closed. When it’s open, it shows both side by side.”
- **HIG:** “Maintain the same functionality across device poses.” Do not hide features on one display. Controls may overflow; they must still be reachable (overflow menu).
- Group Lab (official Q&A, linked from developer.apple.com/iphone-duo): the system generally **preserves text input, scroll position, and video playback** automatically through a hinge-angle / fold transition, including cases like a `LazyVGrid` column-count change. Apps typically do not need to manually manage `scrollPosition` for this. For state that must survive an actual scene disconnect, implement `stateRestorationActivity(for:)` / `NSUserActivity`.
- **AnyFinance:** folding should collapse `NavigationSplitView` to the focused pane; unfolding should restore both columns and the selection. Do not reset scroll, review-queue, or filter state. Do not tear down SwiftData or Keychain work on fold.

### Multiple scenes and accessories (usually not needed for milestone 1)

From Tech Talk 111464:

- iPhone Duo is the **first iPhone to support multiple instances** of an app’s UI (same idea as iPad multi-window). New windows can be created on the **inner display only**, not the outer. Use `UIWindowSceneActivation` actions, which hide themselves when new windows are unavailable. Handle errors when requesting scenes.
- **Scene accessories** can show supplementary content on the other display (for example a camera teleprompter on the outer display while the app is full screen on the inner). Availability is dynamic. This is for camera/companion UI, not for AnyFinance’s money chrome.
- `UserDefaults` / `@AppStorage` are **app-wide**, not per-window.

---

## 5. Vertical bars, side controls, and safe areas

Official sources: HIG “Vertical controls”; Tech Talk [111462 — Raise the bar with iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111462/); [Preparing your app](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo); 111461.

### When bars go vertical

- On the **outer display** (closed), toolbars, tab bars, and navigation controls **move to the side** to preserve vertical space and stay in reach of the thumb. The side also holds the **status bar** and a **vertical Dynamic Island**.
- Those controls **remain on the side when the device opens in landscape**, for a consistent experience.
- **Exception (HIG, official):** “The exception is the **inner display in portrait**, which has enough vertical space to keep standard horizontal bars.” Tech Talk 111462: “as you open the device in portrait, the larger display returns to a familiar iPhone layout with horizontal bars.”
- In **Split View multitasking**, each app places controls along its **outer** edge (the left app’s bars are on the left).
- Vertical controls stay aligned with the hardware: **same side in right-to-left languages**, same position relative to the outer camera.
- This behavior is opted into by **building with the iOS 27.1 SDK** and using **system bars from navigation containers** (`TabView`, `NavigationStack`, `NavigationSplitView` + `.toolbar`). Do **not** build a custom side rail that fights the system.

### APIs (official)

- Detect a vertical bar: SwiftUI `@Environment(\.toolbarVerticalEdge)`; UIKit `UITraitCollection.verticalBarEdge`.
- Disable vertical presentation when appropriate (rare): SwiftUI `.toolbarVerticalBehavior(_:)`; UIKit `preferredVerticalBarBehavior`. Most apps should not opt out. Exceptions Apple cites: a single-page bottom-heavy layout (Calculator) or a sheet with only a Close button.
- Item axis: SwiftUI `axisBehavior(_:)` on toolbar content; UIKit `UIBarButtonItem.axisBehavior`.
- Overflow priority: SwiftUI `visibilityPriority(_:)`; UIKit `UIBarButtonItem.visibilityPriority`. Items overflow **from bottom to top** by default. Keep badged items (AnyFinance: unreviewed-transaction badge) visible longer.
- Put items in the overflow: SwiftUI `ToolbarOverflowMenu`; UIKit `UINavigationItem.additionalOverflowItems`. Use the **system** overflow; reserve the ellipsis symbol for it.
- Semantic placement: `ToolbarItemPlacement`, including `topBarPinnedTrailing` for prominent Done-like actions; `cancellationAction` for custom Back/Close. Reserve the **top** of a vertical bar for Back/Close, then prominent actions (Done).
- Compression when space is tight: default is **compress the toolbar first, keep the tab bar** (navigation-focused — correct for AnyFinance’s main tabs). Task-oriented screens may compress the tab bar instead. SwiftUI `ToolbarVerticalCompressionBehavior`; UIKit `UIVerticalBarCompressionBehavior`.
- Hero/background under a vertical bar: SwiftUI `.backgroundExtensionEffect()`; UIKit `UIBackgroundExtensionView`.
- Sheets: outer display, bars are vertical by default. Inner display: horizontal for centered or leading sheets, vertical for trailing. Control placement with SwiftUI `.presentationPlacement(_:)` or UIKit `UISheetPresentationController.preferredPlacement`.
  - **AnyFinance decision (Paper audit):** every sheet opts out with `.afSheetHorizontalBars()` (`.toolbarVerticalBehavior(.disabled)` on the sheet's own `NavigationStack`), because a vertical side bar floated over the sheet's content on the outer display. Close/Cancel is top-leading, actions top-trailing, Filter's Reset is the last row of the form, because on Duo (folded, and unfolded landscape) a bottom-bar item, a bottom safe-area inset and a bottom overlay were all laid out partway up the sheet, over the form rows. The app underneath keeps its native vertical side bars. `[UNVERIFIED]` on a device: that the modifier on a sheet's stack leaves the presenting shell's bars untouched (it is scoped to the sheet's view tree, so it should).
- Split views: “In a split view displaying multiple views, the system shows bars **horizontally for the sidebar or content view, and vertically for the detail view**.” Inspectors stay horizontal.
- Vertical bars have **no scroll edge effect** by default, but do get a background when Reduce Transparency is on. Flexible spacers are zero-size on the vertical axis.

### What to put on items

- **Provide both a title and a symbol** for every toolbar item that is not text-only. Vertical presentation uses the icon; horizontal prefers the icon; overflow uses icon and title. The title is also used in expanded forms.
- **If an item has a title and no icon, the system will not present it vertically.** Custom views also will not present vertically unless they fit the bar’s fixed width or adapt their own layout.
- Prefer symbols over text-only buttons (text keeps a horizontal bar).

### Safe areas — often asymmetric

From 111461 and the HIG:

- Standard bars lay out **outside** the safe area and automatically avoid the status bar and camera. Horizontal bars provide top/bottom insets; **vertical bars provide leading/trailing insets**.
- Keep interactive foreground content **inside** the safe area (SwiftUI default). Let background artwork extend with `.ignoresSafeArea()` / the view’s bounds.
- **Safe areas and layout margins are often asymmetric on iPhone Duo.** Vertical buttons can appear on the left in landscape and in Split View. **Do not assume opposite insets are equal** (do not compute `width - left * 2`). Handle each edge independently: `view.bounds.inset(by: view.safeAreaInsets)`.
- Layout margins are also asymmetric, so content can sit closer to vertical buttons and the status bar while keeping a margin on the opposite side.
- **[UNVERIFIED]** third-party simulator numbers (e.g. a trailing inset of ~84 pt, a bottom inset of 34 pt, “no top status-bar inset”) are **not Apple-published**. Use the safe-area APIs. Re-measure on the official simulator if you need them for design mockups only.

---

## 6. Reserved regions (fold and cameras)

Official sources: [ReservedRegion](https://developer.apple.com/documentation/swiftui/reservedregion) (SwiftUI); [UIView.ReservedRegion](https://developer.apple.com/documentation/uikit/uiview/reservedregion) (UIKit); [Preparing your app](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo); Tech Talk [111463 — Strike a pose](https://developer.apple.com/videos/play/tech-talks/111463/); HIG “Reserved regions.” API is **new in iOS 27.1**.

A reserved region has a `frame` (in the **view’s** coordinates, points, origin at the view’s top-leading corner, **already including `margins`**), `margins`, `isActive`, `id` (`Identifiable`), and `kind`.

Two kinds (`ReservedRegion.Kind`):

- **`.occlusion`:** something covers content (Dynamic Island, camera, window controls). Place content outside this area.
- **`.division`:** content should split, such as at the **hinge/fold**. Keep each view entirely on one side. Do not run a single full-width chart or a list row through an active fold.

How to query (SwiftUI):

```swift
GeometryReader { proxy in
    let divisions = proxy.reservedRegions(kind: .division)
    let occlusions = proxy.reservedRegions(kind: .occlusion)
    // ...
}
```

Full signature: `GeometryProxy.reservedRegions(kind:options:layoutDirectionBehavior:)`. UIKit: `UIView.reservedRegions(kind:options:)`.

Activity rules (official):

- A **division is active only when the device is partially open** (book or laptop pose). When iPhone Duo is **fully open, the division is inactive**, and the default query **returns no division regions**. The fold’s inactive frame can be read by passing `options: .includeInactive` (the inactive fold’s width may be zero — 111463: “When flat, it’s inactive and has a width of zero”). You can use inactive regions for high-level decisions (for example, prefer an **even number of columns** in a grid when a division region is present, even if inactive).
- **Outer camera occlusion: always active.** It expands into the Dynamic Island for Live Activities. System side bars already account for it.
- **Inner camera occlusion: active only while the camera is in use**; otherwise the camera is hidden. AnyFinance does not use the camera; still do not place custom floating controls where a future occlusion could land if you query only active regions and the layout would jump. `includeInactive` lets you leave room.

Direction of a division:

- Book pose: fold runs **vertically** at the center → content sits **side by side**. (`frame.height > frame.width`)
- Laptop pose: fold runs **horizontally** across the center → content stacks **above and below**.

The system **mirrors region frames in right-to-left** layouts by default. Pass `layoutDirectionBehavior: .fixed` only if your positioning does not flip.

### What most apps should do

**Most apps should not query reserved regions themselves.** Framework views already adapt: **split views, tab bars, alerts, context menus, and sheets** move or adjust for the fold and camera. Prefer those.

**Scrolling containers (lists, tables, scroll views, collection views) do not split their content around a division by default.** A row can run across the fold. If that hurts readability, arrange content yourself or use an arrangement / split view.

HIG: “Adapt your layout when the device folds. Prefer a layout container that adapts automatically, like the split view in Notes. In a grid-style layout, prefer an even number of columns so content divides cleanly. Avoid extreme layout changes… Move only what’s necessary… favor small adjustments over rearrangement.” 111463 calls this **displacement**. Continuous scrolling content (feeds, lists, articles) generally should **not** be displaced, because moving it interrupts continuity.

**AnyFinance:** use `NavigationSplitView` / `NavigationStack` as the shell so the system handles the fold. Keep important interactive controls out of the crease. Do not place a single full-width net-worth or cash-flow chart across an active division — split it, inset it, or put it in an `ArrangementView`. Query `reservedRegions` only in custom overlays or charts that the system will not move.

---

## 7. ArrangementView

Official sources: [ArrangementView](https://developer.apple.com/documentation/swiftui/arrangementview) (SwiftUI); [UIArrangementViewController](https://developer.apple.com/documentation/uikit/uiarrangementviewcontroller) (UIKit); HIG “Arrangement views”; Preparing your app; Tech Talk 111463.

`ArrangementView` lays out a **primary** and a **secondary** view based on size class, orientation, and reserved regions (the fold). Two styles:

- **`.split`** — views always occupy separate spaces: side by side when wider than tall, primary on top / secondary below when taller than wide. Adjusts automatically around an active fold. On a **closed iPhone Duo in landscape, a split arrangement shows only the primary view**. Map existing `HStack`/`VStack` patterns here. Main/detail content that should never obscure each other belongs in split.
- **`.overlay`** — layers primary over secondary on a **flat** display (closed or fully open). When **partially folded**, the views move to opposite sides of the fold (secondary leading/top, primary trailing/bottom). Map existing `ZStack` / foreground-background patterns here (video + controls). Read `overlayArrangementZIndex` (SwiftUI environment) if a view should switch collapsed/expanded representations.

Limit axes: `.arrangementViewStyle(.split.axes(.vertical))` or `.horizontal`.

**Do not** put an `ArrangementView` **inside** a `NavigationSplitView`, list, `ScrollView`, or other container that could make part of the view inaccessible. **Do not** put a `NavigationSplitView` or `TabView` **inside** an arrangement. “Keep navigation outside of arrangement views” (HIG). Arrangements are layout, not navigation.

**AnyFinance:** the app shell is `NavigationStack` / `NavigationSplitView`, not an arrangement. Consider `ArrangementView` for things like a chart plus a transaction list on the inner display, or a dashboard card that should sit above/below the fold in a laptop pose.

---

## 8. Hinge APIs — effects, not layout

Official source: Tech Talk [111464](https://developer.apple.com/videos/play/tech-talks/111464/) (code on the session page). A standalone SwiftUI doc page for the modifier was not successfully fetched at research time; treat the Tech Talk as the official API surface. Exact DocC URL is **[UNVERIFIED]**.

- SwiftUI: **`.onHingeChange`**. The closure receives the **previous** and **current** hinge context (Apple’s session code uses `{ _, context in … }`).
- `context.hinge` is **optional**. `nil` means the device has **no hinge** (every non-Duo device). Always nil-check.
- When present, `hinge.status` is one of **`.closed`**, **`.partiallyOpen`**, **`.fullyOpen`**.
- `hinge.angle` is a continuous SwiftUI `Angle`, updated live while the hinge moves.
- UIKit: **`UIHingeInteraction`**, same high-level status and continuous angle.

Apple is explicit: **hinge data is for interactions and effects** (their example: a guitar pitch-bend / whammy bar). **For layout, use arrangement views and reserved regions**, not the hinge angle.

**AnyFinance milestone 1:** do not drive navigation or size-class chrome from the hinge. Optional later: a subtle chart or wallpaper response to angle. Always provide a non-hinge path.

---

## 9. Navigation patterns for AnyFinance

Official sources: 111461; HIG; Preparing your app.

- **`NavigationSplitView`** and **`TabView`** (and UIKit equivalents) are **fully adaptive across every pose**. Closed: split columns **collapse to a single stack**. Open: columns appear **tiled and as overlays**. Sheets, popovers, context menus, and alerts adapt.
- By default, **tabs appear on both displays**, laying out vertically when appropriate.
- **On the inner display, opt into a sidebar** for richer navigation:

```swift
TabView { /* … */ }
    .defaultTabBarPlacement(.sidebar)
```

UIKit: `tabBarController.sidebar.preferredPlacement = .sidebar`.

- This is Apple's system-tab approach to a sidebar on Duo’s inner display. AnyFinance uses a native compact horizontal ScrollView paging for Dashboard, Transactions, Accounts and Tags, inside one shared navigation stack, with a fixed title strip above it and native bottom-toolbar Search/Settings actions. The regular layout retains its measured sidebar: Transactions is sidebar | list with detail pushed on demand; Accounts and Tags retain list/detail columns. Search is a native bottom-toolbar action at both widths.
- Put `.toolbar` on the `NavigationStack` / `NavigationSplitView`, not on a custom bar.
- Mail is Apple’s reference for “same hierarchy, one more level when there is room.”

---

## 10. WWDC 2026 versus Tech Talks

iPhone Duo was announced on **September 9, 2026**, after the June WWDC 2026 cycle. The official [Preparing your app](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo) page lists these videos:

**Tech Talks (Duo-specific, primary sources):**

| ID | Title | URL |
|---|---|---|
| 111466 | Design for iPhone Duo | https://developer.apple.com/videos/play/tech-talks/111466/ |
| 111461 | Prepare your app for iPhone Duo | https://developer.apple.com/videos/play/tech-talks/111461/ |
| 111462 | Raise the bar with iPhone Duo | https://developer.apple.com/videos/play/tech-talks/111462/ |
| 111463 | Strike a pose with adaptive layouts on iPhone Duo | https://developer.apple.com/videos/play/tech-talks/111463/ |
| 111464 | Leverage multiple displays and scenes on iPhone Duo | https://developer.apple.com/videos/play/tech-talks/111464/ |
| 111465 | Build a great camera experience for iPhone Duo | https://developer.apple.com/videos/play/tech-talks/111465/ (camera; not needed for AnyFinance) |

**Group Labs** (official, linked from [Get ready](https://developer.apple.com/iphone-duo/)): iPhone Duo Group Lab Day 1 and Day 2, plus Photos & Camera, SwiftUI, and UIKit Q&As on the Developer Forums.

**WWDC sessions listed as related, not Duo-specific:**

- [WWDC26 278 — Modernize your UIKit app](https://developer.apple.com/videos/play/wwdc2026/278/) — scene lifecycle (required with the latest SDKs), no `UIScreen.main`, no idiom/orientation layout, iPhone Mirroring resizability. The App Resizability skill started here.
- WWDC25 282 — listed on the Preparing page (prior-year resizability / design system context).
- “What’s new in SwiftUI” (WWDC26) is linked from Tech Talk 111462.

There is **no dedicated public WWDC 2026 session titled for iPhone Duo** in these official lists, which fits a September announcement. Use the Tech Talks and HIG as the primary API and design references.

---

## 11. Implementation checklist for AnyFinance

1. Xcode 27.2 / iOS 27.2 SDK and deployment target 27.2. XcodeGen `project.yml` must say so.
2. Scene-based lifecycle (required with latest SDKs).
3. Shell: compact width → horizontal `ScrollView` with native `.paging` inside a shared `NavigationStack` (Dashboard, Transactions, Accounts, Tags; fixed page headings; Search and Settings open from a native bottom toolbar; see `docs/design-spec.md` §5). Regular width → appearance-adaptive sidebar + dashboard canvas in a two-column `NavigationSplitView`; Transactions uses a measured two-column sidebar | list with native detail pushes; Accounts and Tags retain a three-column `HStack` because the system split collapsed their list on Duo. Search uses a native bottom toolbar rather than a sidebar field. See `architecture.md`. Switch shells on `horizontalSizeClass` only.
4. System `toolbar` on navigation containers; both title and symbol on every item; unreviewed badge has high `visibilityPriority`.
5. No `UIScreen.main`, no idiom checks, no orientation checks, no hardcoded device sizes or Duo point constants.
6. Asymmetric safe areas: inset each edge independently.
7. Prefer system split views / tabs to handle the fold. Use `ArrangementView` for two-pane content (chart + list). Query `reservedRegions(kind: .division)` only for custom charts/overlays; prefer an even column count in grids.
8. Do not drive layout from `onHingeChange`.
9. Preserve selection, scroll, and review state across fold/unfold (in-memory state is enough; the process stays alive).
10. Still designing for iPhone: standard iOS HIG applies. Test on the **iPhone Duo simulator in Device Hub**, including book pose, laptop pose, inner portrait (horizontal bars), inner landscape (vertical bars), and Split View.

---

## 12. Unverified or open items

1. **Point sizes, scale factors, and safe-area inset magnitudes** — Apple published pixels and ppi only. Third-party simulator point sizes for the **outer** display happen to match official pixels ÷ 3; **inner** third-party numbers **conflict** with official 1878 × 2670 and must not be used. Re-measure in the official simulator if a mockup needs points; never hardcode them.
2. **Exact DocC URL** for `onHingeChange` / `DeviceHingeContext` / `UIHingeInteraction` — API is demonstrated in official Tech Talk 111464 with compilable samples; the documentation-catalog URL was not retrieved here.
3. **A Forums post** claiming regular width on both displays — contradicted by Tech Talk 111461. Verify on simulator.
4. **GitHub Actions runner:** `macos-latest` is still macOS 26 / Xcode 26 and cannot build the 27.2 target; CI uses `xcode-27`. The image may already carry the Duo-specific iOS 27.2 runtime (reported as a second "iOS 27.2" row in the runner readme) [UNVERIFIED]. The workflow uses an existing Duo, else creates one on the Duo runtime, else downloads that runtime and creates one; it falls back to the newest 27.2+ iPhone only if all of that fails, and the run summary says which destination ran and how long any install took.
5. **HIG wording** in this file was read from the official page [Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) on November 12, 2026 (the page’s own change log: “September 9, 2026 — New page”). This supersedes any earlier third-party HIG mirror cited in the design spec.
6. Design-spec open questions that are now answered by official docs: inner portrait **does** keep horizontal bars (HIG + 111462). Trailing ~84 pt inset remains unverified.

---

## 13. Source list (all official unless noted)

- https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/
- https://www.apple.com/iphone-duo/specs/
- https://www.apple.com/iphone-duo/
- https://developer.apple.com/iphone-duo/
- https://developer.apple.com/iphone-duo/prepare/
- https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo
- https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo
- https://developer.apple.com/documentation/swiftui/reservedregion
- https://developer.apple.com/documentation/swiftui/arrangementview
- https://developer.apple.com/documentation/uikit/uiview/reservedregion
- https://developer.apple.com/documentation/uikit/uiarrangementviewcontroller
- https://developer.apple.com/documentation/xcode/device-hub
- https://developer.apple.com/videos/play/tech-talks/111466/ (Design)
- https://developer.apple.com/videos/play/tech-talks/111461/ (Prepare)
- https://developer.apple.com/videos/play/tech-talks/111462/ (Raise the bar)
- https://developer.apple.com/videos/play/tech-talks/111463/ (Strike a pose)
- https://developer.apple.com/videos/play/tech-talks/111464/ (Displays, scenes, hinge)
- https://developer.apple.com/videos/play/tech-talks/111465/ (Camera)
- https://developer.apple.com/videos/play/wwdc2026/278/ (Modernize your UIKit app — related resizability)
- Third-party, **not** used as constraints: Randall Torres, Oct 22, 2026, simulator measurements (cited only to flag conflicts with official inner-display pixels).

### Opened navigation spacing and selection

When `toolbarVerticalEdge` is non-nil at regular width, AnyFinance uses a fixed 44-point content heading and an empty native title to avoid the larger native title inset. Native side toolbars remain system-managed. Horizontal-bar layouts keep their native inline titles. Root and account/tag detail headings share this modifier so pushing does not shift the title. Search and Settings share the native bottom toolbar; Filter and the conditional Clear filters action are adjacent in the primary toolbar. No active-filter row appears above content.

With `toolbarVerticalEdge == .trailing`, `RegularShell` keeps the `NavigationStack` at full width and insets the root and pushed pages beside the sidebar, which sits above the stack. Resizing the stack on a sidebar toggle made the system flip the bars to horizontal and back (seen in a simulator recording). Every page pushed in the regular stack needs the same `SidebarInset`. Horizontal bars, and vertical bars on the leading edge, still place the whole stack beside the sidebar. In both arrangements only the sidebar animates on a toggle; the content takes its new width in one step, and `PrimaryPager` re-anchors the selected page without animation after any resize. Animating the width left the pager between two pages.

The sidebar selection fill interpolates measured row anchors directly from `PrimaryPager`'s fractional horizontal scroll position. It follows drags and their cancellation, and sidebar taps animate the same pager. Reduce Motion uses the selected destination without interpolating the fill. The sidebar has no settings/footer section.
