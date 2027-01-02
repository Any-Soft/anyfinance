# AnyFinance

AnyFinance is a native SwiftUI personal finance app for iOS. It is **local-only**: there is no backend, no account to create and no analytics. The app talks directly to the providers you connect, keeps secrets in the iOS Keychain, and stores your data on the device with SwiftData.

It is built for iPhone, iPad, and **iPhone Duo**: the same screens adapt cleanly across iPhone, iPad, and both the folded outer display and the unfolded inner display of iPhone Duo.

The design is monochrome. Light mode uses bone-white surfaces with neutral ink, and dark mode uses the system equivalents. Color is reserved for tag pills, spending comparisons and the AI toggle.

AnyFinance 1.0 is currently in App Store Review. You can try it now through the public [TestFlight beta](https://testflight.apple.com/join/rX7n1UxP), or build and run it yourself from source.

<table>
  <tr>
    <td align="center" valign="bottom">
      <img src="docs/images/readme-iphone.png" alt="AnyFinance Dashboard on iPhone, showing the monthly surplus chart and recent transactions" width="240" />
      <br /><sub>iPhone</sub>
    </td>
    <td align="center" valign="bottom">
      <img src="docs/images/readme-duo-folded.png" alt="AnyFinance Dashboard on the folded outer display of iPhone Duo" width="355" />
      <br /><sub>iPhone Duo, folded</sub>
    </td>
  </tr>
</table>
<table>
  <tr>
    <td align="center" valign="bottom">
      <img src="docs/images/readme-duo-unfolded.png" alt="AnyFinance on iPhone Duo, folded outer display beside the unfolded inner display with its sidebar" width="620" />
      <br /><sub>iPhone Duo, unfolded</sub>
    </td>
    <td align="center" valign="bottom">
      <img src="docs/images/readme-ipad.png" alt="AnyFinance Dashboard on iPad, with the sidebar, monthly chart, recent transactions and top tags" width="330" />
      <br /><sub>iPad</sub>
    </td>
  </tr>
</table>

## Features

- **Accounts.** A flat list grouped by type, with balances, per-account activity, renaming and hiding.
- **Transactions.** Search, saved filters, notes, an editable type (expense, income, transfer) and deletion that survives later syncs.
- **Tags and tag groups.** A transaction can carry several tags. Tags have an emoji and a color and can sit in a group. Month trends and comparisons are on the Dashboard and Tags pages.
- **Rules.** Match an account or card, a title, or both, then set tags, the transaction type, or both. Rules are ordered, and the first match wins. Manual choices are protected.
- **Recurring.** Track repeating bills from posted expenses, with a monthly calendar and estimates.
- **Siri and Shortcuts.** Ask for this month's spending or upcoming recurring expenses, open a page, or search transactions.
- **On-device AI tagging.** Optional tag suggestions for new imports through Apple Foundation Models. Nothing leaves the device, and the model can only pick from your existing tags. The app does not learn merchant preferences on its own; repeated tagging is done with explicit rules.
- **SimpleFIN Bridge.** Read-only sync with your own [SimpleFIN Bridge](https://bridge.simplefin.org/) subscription.
- **Plaid (optional).** Bring your own Plaid keys. Transactions and balances only.
- **Apple Wallet (optional).** Apple Card, Apple Cash and Savings through FinanceKit. This needs an Apple-granted entitlement; see [Apple Wallet](#apple-wallet-financekit).
- **Splitwise (optional).** Add a transaction as a shared expense with your personal API key, or use **Copy & open Splitwise** without any API key.

Budgets, cash flow, investments and liabilities are out of scope.

## Requirements

- **Xcode 27.2 or later** with the iOS 27.2 SDK. The deployment target is **iOS 27.2**.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen). `ios/project.yml` is the source of truth; the generated Xcode project is not checked in.
- An iOS 27.2 simulator. Prefer the **iPhone Duo** simulator in Device Hub, which has open, close, rotate and fold controls.

## Build and run

```bash
brew install xcodegen
cd ios
xcodegen
open AnyFinance.xcodeproj
```

1. Select the **AnyFinance** scheme and an iOS 27.2 simulator (iPhone Duo if you have it).
2. Run. Simulator builds need no team or signing changes.
3. To run on your own iPhone, set up signing as described below.

Before you connect anything, the app shows built-in demo data and Settings says so.

### Signing for your own device

The checked-in project uses the maintainers' bundle ID (`ai.anysoft.anyfinance`) and an **empty entitlements file**, so automatic signing works with any developer team, including a free personal team. To install on a device, you need your own values:

1. In `ios/project.yml`, under the `AnyFinance` target's `settings.base`, change `PRODUCT_BUNDLE_IDENTIFIER` to an ID you own and add `DEVELOPMENT_TEAM: <your team ID>`.
2. Run `xcodegen` again.
3. Optionally add entitlements (below).
4. Keep these personal settings out of your commits:

   ```bash
   git update-index --skip-worktree ios/project.yml ios/AnyFinance/AnyFinance.entitlements
   ```

   Git then ignores your local edits to those two files. Undo it with `--no-skip-worktree` before you pull upstream changes to them or want to contribute a change to either file.

You can also set the team and bundle ID in Xcode under **Signing & Capabilities**. The generated project is gitignored, so that leaves no tracked changes, but the next `xcodegen` run resets it. The entitlements file is tracked either way.

**Optional entitlements.** Two features need an entitlement that depends on your Apple developer account, so neither is checked in. To opt in, replace the empty `<dict/>` in `ios/AnyFinance/AnyFinance.entitlements` with a `<dict>` holding the keys you need. Automatic signing fails while the file requests an entitlement your provisioning profile lacks, so add only what your account has.

- **Apple Wallet (FinanceKit).** Only after Apple has granted FinanceKit to your App ID; see [Apple Wallet](#apple-wallet-financekit).

  ```xml
  <key>com.apple.developer.financekit</key>
  <array>
      <string>financial-data</string>
  </array>
  ```

- **Plaid OAuth (Associated Domains).** Needs a paid Apple Developer Program team and a domain you control. Replace `anysoft.ai` with your own domain; see [Plaid](#plaid-bring-your-own-keys).

  ```xml
  <key>com.apple.developer.associated-domains</key>
  <array>
      <string>applinks:anysoft.ai</string>
  </array>
  ```

Without them, the app builds and runs normally: Apple Wallet shows as unavailable, and Plaid banks that need OAuth cannot return to the app.

**Local entitlements file (recommended).** Instead of editing the checked-in file, put your keys in `ios/AnyFinance/AnyFinance.local.entitlements`, which is gitignored, so `git pull` never touches it:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.developer.financekit</key>
    <array>
        <string>financial-data</string>
    </array>
    <key>com.apple.developer.associated-domains</key>
    <array>
        <string>applinks:anysoft.ai</string>
    </array>
</dict>
</plist>
```

Include only the keys your account and App ID support. [`scripts/archive-testflight.sh`](scripts/archive-testflight.sh) uses this file automatically when it exists, and otherwise signs with the checked-in empty file:

```bash
DEVELOPMENT_TEAM=YOUR_TEAM_ID ./scripts/archive-testflight.sh --upload
```

Leave out `--upload` to only create the archive (`/tmp/AnyFinance.xcarchive` by default). `BUNDLE_ID` and `ARCHIVE_PATH` can be overridden through the environment. When building from Xcode instead, point the target's **Code Signing Entitlements** build setting at `AnyFinance/AnyFinance.local.entitlements` (or pass `CODE_SIGN_ENTITLEMENTS=AnyFinance/AnyFinance.local.entitlements` to `xcodebuild`). The generated project is reset by the next `xcodegen` run.

Changing the bundle ID does not affect storage. The Keychain service names are fixed strings (`com.anysoft.anyfinance.*`), not derived from the bundle ID, and the app uses no App Groups. The background-refresh task ID (`ai.anysoft.anyfinance.refresh`) is also a fixed string, declared in `Info.plist`. A build with a different bundle ID is a separate app with its own data.

### Demo mode

Debug builds accept launch arguments for trying the UI with fictional sample data. Add them in the scheme's **Run → Arguments**, or pass them to `simctl launch`:

| Argument | Effect |
|---|---|
| `-DemoMode` | In-memory sample data. No Keychain, no network, no sync. |
| `-DemoScreen <name>` | Opens `dashboard`, `transactions`, `transaction-detail`, `accounts`, `accounts-net-worth`, `tags`, `recurring` or `settings`. Needs `-DemoMode`. |
| `-ForcedSizeClass compact\|regular` | Overrides the horizontal size class. Needs `-DemoMode`. |

```bash
xcrun simctl launch booted ai.anysoft.anyfinance -DemoMode -DemoScreen recurring
```

Demo mode is compiled out of release builds.

## Connecting your accounts

Settings lists Plaid, Apple Wallet and SimpleFIN under Connections, Rules and Splitwise under Tools, and About under Other.

| Provider | Cost | Setup | Best for |
|---|---|---|---|
| **Plaid (Free Trial)** | Free. The Trial plan allows a limited number of live Production connections (Plaid's docs list 10; the Dashboard this app was tested with showed 20). Sandbox is unlimited. | Create a free Plaid developer account and paste your keys. | Free live US bank and card sync. |
| **SimpleFIN Bridge** | About $1.50/month. | Paste a single setup token. No API keys or OAuth setup. | Easiest setup across US and Canadian banks. |
| **Apple Wallet (FinanceKit)** | Free. | One tap in Settings on the App Store or TestFlight build. A build from source needs Apple's FinanceKit entitlement. | Apple Card, Apple Cash and Savings. |
| **Splitwise (optional)** | Free with copy and open, or a personal API key. | None for copy and open. An optional API key goes in Settings. | Logging shared expenses. |

### SimpleFIN Bridge

SimpleFIN Bridge is a paid, read-only aggregator, about $1.50 a month, at [bridge.simplefin.org](https://bridge.simplefin.org/).

1. Create an account at SimpleFIN Bridge, link your bank accounts there, and generate a **Setup Token**.
2. In the app, open **Settings → SimpleFIN → Connect SimpleFIN** and paste the token.
3. The app claims the token on the device and stores the returned access URL in the Keychain.
4. Sync runs immediately, then on launch, on pull-to-refresh and optionally in the background. It stays within SimpleFIN's limit of about 24 requests a day.

- If SimpleFIN answers **403**, the token was already claimed or is invalid and may be compromised. Disable it in your SimpleFIN Bridge account and create a new one.
- **Disconnect and remove data** deletes the saved access and all SimpleFIN accounts, transactions, balance history and their local tag and Splitwise assignments. Other providers, tags, groups and rules stay. Disconnecting does not revoke the token at SimpleFIN.

The SimpleFIN protocol docs publish a reusable demo token you can use to try the flow:

```
aHR0cHM6Ly9icmlkZ2Uuc2ltcGxlZmluLm9yZy9zaW1wbGVmaW4vY2xhaW0vZGVtbw==
```

[`ios/README.md`](ios/README.md) explains sync, dedupe keys and the rate limit.

### Plaid (bring your own keys)

Plaid also runs entirely on the device, with no backend and no webhook server. You need your own Plaid developer account.

**Getting free Plaid keys**

1. Sign up for a free developer account at [dashboard.plaid.com](https://dashboard.plaid.com/). No backend is required. The free Trial plan includes live Production connections, up to a lifetime limit (Plaid's docs list 10; the Dashboard this app was tested with showed 20), plus unlimited Sandbox testing. Trial plans are available to new US and Canadian teams.
2. In the Plaid Dashboard, open the **Keys** page ([dashboard.plaid.com/developers/keys](https://dashboard.plaid.com/developers/keys)) to find your `client_id` and **Production** secret, or the **Sandbox** secret if you only want to test first.
3. For OAuth banks such as Chase, Bank of America and Capital One, register a redirect URI first; see **OAuth banks** below.

**In the app**

1. Open **Settings → Plaid → Set up Plaid**. Choose **Production** for real accounts (Sandbox is for testing; each environment has its own secret).
2. Enter your Plaid `client_id` and secret under **API credentials**. They are stored only in the Keychain and are never shown again.
3. Choose **Connect a bank** and select all the accounts you want from that login in the same Link session.
4. If a bank reports `ITEM_LOGIN_REQUIRED`, Settings shows **Reconnect**.
5. If a new Plaid account matches an existing SimpleFIN one, you pick which provider to use. Only that provider's account and transactions are shown and counted. Histories and manual tags are not merged.

> **Security tradeoff.** Plaid expects the secret to stay on a server. This single-user app stores your own secret on your device, so anyone who can extract data from the unlocked device could act as your Plaid app. See [`SECURITY.md`](SECURITY.md) and [`docs/plaid-notes.md`](docs/plaid-notes.md) §2.

**Trial plan.** The app tracks Production connections as `N of 20`, confirms before creating one and blocks at 20. Removing a connection does not free a slot, and Sandbox does not count. The limit of 20 reflects the allocation observed on a Trial-plan Dashboard; your allocation may differ, and your Dashboard count is authoritative.

**OAuth banks.** Many large US banks connect through OAuth, which needs an HTTPS redirect that opens the app as a Universal Link.

- **App Store or TestFlight build.** In the Plaid Dashboard, add `https://anysoft.ai/anyfinance/plaid/oauth` under **Allowed redirect URIs** (on the API settings page). That is all. These builds are already signed for that Universal Link, and it is prefilled as the default OAuth redirect in Settings.
- **Building from source yourself.** The default redirect, `https://anysoft.ai/anyfinance/plaid/oauth`, belongs to the maintainers' domain and App ID. It does not return to a build signed with a different team or bundle ID, and the checked-in entitlements file has no Associated Domains entry. If you need OAuth banks in your own build:

1. Host an HTTPS redirect page and an `apple-app-site-association` file on a domain you control. Serve the file as JSON over HTTPS without redirects, listing your App ID (`<TEAMID>.<bundle id>`) and the redirect path.
2. Add the Associated Domains entitlement to `ios/AnyFinance/AnyFinance.entitlements`, replacing `anysoft.ai` with your domain:

   ```xml
   <key>com.apple.developer.associated-domains</key>
   <array>
       <string>applinks:anysoft.ai</string>
   </array>
   ```

3. Add the redirect under **Allowed redirect URIs** in your Plaid Dashboard.
4. Enter the same address in the app's Plaid setup, in the OAuth redirect field.

Custom URL schemes are not supported. Otherwise, use banks that do not need OAuth, or connect through SimpleFIN. Details are in [`docs/plaid-notes.md`](docs/plaid-notes.md) §9.

Never commit your `client_id`, secrets or tokens. If a secret leaks, rotate it in the Plaid Dashboard.

### Apple Wallet (FinanceKit)

Apple Wallet works out of the box on the App Store and TestFlight builds. You only need to request the FinanceKit entitlement from Apple when building from source with your own team.

FinanceKit access requires an entitlement that Apple grants to a specific developer account and App ID, and it only works in a build signed by that account. The checked-in entitlements file does not request it. Without your own grant, Apple Wallet shows as unavailable; use SimpleFIN Bridge or Plaid instead. Simulator builds always show Wallet as unavailable.

To enable it, [request the FinanceKit entitlement from Apple](https://developer.apple.com/contact/request/financekit/) for your App ID. Once it is granted and enabled on the App ID, add this to `ios/AnyFinance/AnyFinance.entitlements`:

```xml
<key>com.apple.developer.financekit</key>
<array>
    <string>financial-data</string>
</array>
```

With an approved, signed build on an eligible iPhone:

1. Open **Settings → Apple Wallet → Connect Apple Wallet** and choose the accounts and history to share in Apple's permission sheet.
2. Authorized balances and transactions appear alongside your other accounts. If an account overlaps an existing connection, select its source in Settings.
3. Pull to refresh or use **Sync Apple Wallet**. **Disconnect and remove Wallet data** stops syncing and removes Wallet imports while keeping other connections, tags, groups and rules.

Wallet records stay on the device and cannot be sent to Splitwise. Setup and implementation details are in [`docs/financekit.md`](docs/financekit.md).

### Splitwise

Open **Add to Splitwise** from a transaction. Without an API key, the app copies the details and opens Splitwise so you can paste them; you can then mark the transaction as added. With a personal API key saved in **Settings → Splitwise**, the app creates the expense through the Splitwise API. Splitwise may require Splitwise Pro for API writes; the copy-and-open path always works. See [`docs/splitwise.md`](docs/splitwise.md).

## Using the app

### Layout

- **Folded or compact width (outer display):** swipe between Dashboard, Transactions, Tags, Recurring and Accounts, with a fixed title strip and fading neighboring names. Search, filters and Settings use the system toolbar, which iPhone Duo positions at the side.
- **Unfolded or regular width (inner display):** a sidebar and content layout. Accounts and tag details open on tap; transactions and Settings open as sheets. Selection carries through folding, and page swipes cycle at both widths.

### Monthly totals

Dashboard and Tags open in **Net**. Net spending is spending minus income. A surplus appears with a plus sign when income is higher, except in the two totals above the Tags chart, which show labels without signs. Tap **…** beside the months to see all three amounts and switch the chart, tag rows and group totals between Net, Spending and Income. Tap the dashed month to choose a comparison.

Spending counts regular payments going out. Income counts deposits marked Income. Both include pending transactions through today and skip transfers, hidden accounts and transactions with any excluded tag. A regular refund stays outside both totals.

### Rules and AI tagging

In **Settings → Rules**, match an account or card, a title, or both. The first matching rule can set the transaction type, assign tags, or do both. Selecting a type turns on **Also apply to existing transactions** by default. Review the matches before saving. Manual type and tag choices are protected independently.

For example, to exclude a card repayment from spending, match the payment title and choose **Transfer**. Leave **Tags** at **Unchanged**. If you start from a tagged transaction, choose **Keep existing tags** in the rule's tag picker to remove the prefilled tag action.

Automatic AI tagging uses your existing tags for new imports that do not match a rule. **Retag all with AI** is a separate, confirmed action that can replace manual tags while preserving rule matches. AI tagging needs a device that supports Apple Intelligence.

### Recurring

Open **Recurring** to see what is left to pay, what has posted and the expected total for the month. Use the month picker to see earlier payments or future estimates. The filter narrows the schedule to one account, and currencies stay separate.

- **Track a bill** from any eligible posted expense with the repeat button, or confirm a suggestion after three similar charges to the same merchant and account.
- **Spot a recurring charge** by the repeat icon beside its amount in transaction lists and search. Only payments matched to a confirmed schedule get the icon.
- **Inspect an estimate** by tapping an upcoming payment. Variable amounts use up to three recent charges. Tap a paid row to open its transaction.
- **Edit or stop tracking** in the payment sheet. This only affects AnyFinance. It does not schedule, change or cancel real payments.

Recurring uses on-device transaction history. Forecasts and unconfirmed suggestions never affect Dashboard or Tags.

### Siri and Shortcuts

AnyFinance adds four shortcuts to Siri, Spotlight, the Shortcuts app and the Action button. No setup is needed, and the answers are computed on the device.

- **Spending This Month:** "How much have I spent this month in AnyFinance". You hear the month-to-date total and how it compares with the same point last month. Transfers, income, hidden accounts and tags left out of spending are not counted.
- **Upcoming Recurring:** "What bills are coming up in AnyFinance". You hear the next payments from the schedules you track in Recurring.
- **Open Page:** "Open Transactions in AnyFinance", or Dashboard, Tags, Recurring or Accounts.
- **Search Transactions:** "Search transactions in AnyFinance". Siri asks what to look for, then opens Search with the results.

Until an account is connected, every answer starts by saying that it describes the built-in sample data.

### Keyboard shortcuts

With a hardware keyboard on iPad, iPhone or iPhone Duo, hold **Command** to see the list. On iPad the same commands are in the menu bar.

| Shortcut | Command | Menu |
| --- | --- | --- |
| ⌘1 to ⌘5 | Dashboard, Transactions, Tags, Recurring, Accounts | Go |
| ⌥⌘→ / ⌥⌘← | Next Page / Previous Page, looping like a swipe | Go |
| ⌘[ | Back, from an account, tag or No tags detail | Go |
| ⇧⌘F | Search | Go |
| ⌘L | Filter Transactions, on Dashboard and Transactions | Go |
| ⌘R | Sync Now, the same request as pull-to-refresh | View |
| ⌥⌘, | AnyFinance Settings | AnyFinance |
| ⌃⌘S | Hide or show the sidebar, at regular width | (toolbar button) |

Opening a page from the keyboard shows its first screen, like choosing it in the sidebar. While a sheet is open (a transaction, Search, Filter, Settings, an editor), only Sync Now is available: close the sheet first, so a shortcut never discards something you were editing. ⌘F and ⌘, are not used because iPadOS keeps them for Find and for the app's page in the Settings app.

### Removing data

**Settings → About → Storage & reset** clears imports from every provider while keeping connections, tags and rules. To remove one provider, use its disconnect controls.

## Repo layout

- `ios/` — the SwiftUI app (XcodeGen project), unit tests and UI tests. See [`ios/README.md`](ios/README.md).
- `docs/` — [architecture](docs/architecture.md), [design spec](docs/design-spec.md), [iPhone Duo notes](docs/iphone-duo-notes.md), and research notes for [Plaid](docs/plaid-notes.md), [Splitwise](docs/splitwise.md), [FinanceKit](docs/financekit.md) and [AI tagging](docs/ai-categorization.md).
- `scripts/` — CI screenshot helpers ([`docs/screenshots.md`](docs/screenshots.md)) and `archive-testflight.sh` for signed archives and TestFlight uploads.
- `.github/workflows/` — iOS simulator build and unit tests, run on pushes to `main` and on pull requests.

## Contributing and security

See [`CONTRIBUTING.md`](CONTRIBUTING.md) for building, testing and pull requests. Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md). Coding agents should read [`AGENTS.md`](AGENTS.md). To report a vulnerability, follow [`SECURITY.md`](SECURITY.md); please do not open a public issue.

## License

Copyright (C) 2026 Anysoft LLC

This program is free software: you can redistribute it and/or modify it under the terms of the GNU Affero General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU Affero General Public License for more details.

You should have received a copy of the GNU Affero General Public License along with this program. If not, see <https://www.gnu.org/licenses/>.

The full license text is in [`LICENSE`](LICENSE), and the copyright notice is in [`NOTICE`](NOTICE). Third-party components and their licenses are listed in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
