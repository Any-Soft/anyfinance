# Contributing to AnyFinance

Thanks for your interest in AnyFinance. This guide covers building, testing and opening a pull request. By taking part, you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Build

You need Xcode 27.2 or later (iOS 27.2 SDK), [XcodeGen](https://github.com/yonaskolb/XcodeGen) and an iOS 27.2 simulator, preferably iPhone Duo.

```bash
brew install xcodegen
cd ios
xcodegen
open AnyFinance.xcodeproj
```

`ios/project.yml` is the source of truth. The generated `AnyFinance.xcodeproj` is gitignored, so run `xcodegen` again whenever you add, move or remove files. Simulator builds need no signing changes. For device builds, see "Signing for your own device" in the [README](README.md).

Launch with `-DemoMode` to work on the UI with fictional sample data and no network.

## Tests

Unit tests live in `ios/AnyFinanceTests` (Swift Testing). They are hermetic: fixture JSON, fake HTTP, in-memory SwiftData and fake Keychain stores. They never touch the network or real credentials.

In Xcode, select the **AnyFinance** scheme and press ⌘U. From the command line:

```bash
cd ios
xcodegen
xcodebuild test \
  -project AnyFinance.xcodeproj \
  -scheme AnyFinance \
  -destination 'platform=iOS Simulator,name=iPhone Duo,OS=27.2' \
  CODE_SIGNING_ALLOWED=NO
```

Use any iOS 27.2 simulator name you have installed if iPhone Duo is not available.

The same scheme runs the snapshot tests (`ios/AnyFinanceTests/Snapshots`) that compare demo-data screens with the PNG baselines in `__Snapshots__`. Every scenario is captured on a normal iPhone, iPad in both orientations and iPhone Duo folded and unfolded in both orientations (AGENTS.md, "Snapshot tests"). The baselines are recorded on the iPhone Duo iOS 27.2 simulator, while it is folded (closed), so these tests are only meaningful there. After an intended UI change, re-record with `TEST_RUNNER_ANYFINANCE_RECORD_SNAPSHOTS=1 xcodebuild test …` (or `ANYFINANCE_RECORD_SNAPSHOTS=1` in the scheme's test environment), then review every changed image before you commit it.

UI tests live in `ios/AnyFinanceUITests` and run against demo data. Use the **AnyFinanceDuoUITests** scheme:

```bash
xcodebuild test \
  -project AnyFinance.xcodeproj \
  -scheme AnyFinanceDuoUITests \
  -destination 'platform=iOS Simulator,name=iPhone Duo,OS=27.2' \
  CODE_SIGNING_ALLOWED=NO
```

Run the unit tests before you open a pull request, and the UI tests when you change navigation, layout or a flow they cover.

## Pull requests

1. Create a branch from `main`.
2. Keep the change focused. Describe what changed, why, and how you tested it. Include screenshots for UI changes, ideally at both compact and regular width.
3. Add or update tests with the change.
4. Use concise, imperative commit messages.

Do not commit:

- Secrets of any kind: SimpleFIN setup tokens or access URLs, Plaid `client_id`, secrets or access tokens, Splitwise API keys, `.env` files or Keychain dumps. Test fixtures must use fake values.
- Personal signing settings: your team ID, your bundle identifier or added entitlements. The checked-in entitlements file stays empty.
- The generated Xcode project, `xcuserdata` or `.DS_Store`.

The CI workflow (`.github/workflows/ios.yml`) runs on pushes to `main` and on pull requests, and can also be started manually from the Actions tab. Still describe what you ran locally in the pull request.

## Code style and architecture

The full rules are in [`docs/architecture.md`](docs/architecture.md). The short version:

- **Swift 6 with strict concurrency** (`SWIFT_STRICT_CONCURRENCY: complete`). Changes must build without concurrency warnings.
- **No logic in views.** Filtering, grouping, totals, comparisons and section headers belong in `@Observable @MainActor` view models (`Features/*/…ViewModel.swift`) or in pure helpers in `Features/Shared`. A view renders ready-made values.
- **One data flow:** repository → `FinanceStore` → view model → view.
- **Test view-model logic.** Every new piece of view-model logic gets a hermetic unit test.
- **Small, testable types** for parsing, sync and dedupe, so tests need no live UI, network or Keychain.
- **One adaptive navigation layer.** Layout follows size classes, never device name, idiom, orientation or hinge angle. Both shells show the same screens; add a screen to both. Use system navigation and toolbars, and give each toolbar item a title and an SF Symbol.
- Say "tag", not "category", in user-visible text.

## Design constraints

- **Monochrome with colored tags.** Bone-white light surfaces, neutral ink and system dark-mode equivalents. Color belongs to the tag palette and the few documented accents in [`docs/design-spec.md`](docs/design-spec.md). Do not add new accent colors.
- **One design system.** Use the tokens and components in `Design/` (`AFColor`, `AFFont`, `AFSpace`, `AFRadius`, `AFLayout`, `TagPill`, `TransactionRow` and the rest). No raw hex values or point sizes in feature code, and no parallel component set.
- **Local-only.** There is no backend, and contributions must not add one: no server, cloud project, analytics or telemetry. Data lives in SwiftData on the device, and secrets live only in the Keychain. See [`SECURITY.md`](SECURITY.md).
- **Scope.** Accounts, transactions, tags, rules and recurring. Budgets, cash flow, investments and liabilities are out of scope; please open an issue before working on a large new feature.

## Security issues

Do not report vulnerabilities in public issues or pull requests. Follow [`SECURITY.md`](SECURITY.md).

## License

AnyFinance is licensed under the [GNU AGPL-3.0](LICENSE). By contributing, you agree that your contributions are licensed under the same license.
