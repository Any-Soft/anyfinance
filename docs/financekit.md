# FinanceKit (Apple Wallet)

AnyFinance can read Apple Card, Apple Cash and Savings from Apple Wallet through [FinanceKit](https://developer.apple.com/documentation/financekit). Access is **read-only** and **on-device**. The app never initiates payments or moves money, and Wallet records never leave the device.

FinanceKit is opt-in for anyone building AnyFinance. It needs an entitlement that Apple grants to a specific developer account and App ID, so the checked-in entitlements file does not request it.

## Enabling FinanceKit in your own build

1. **Request the entitlement from Apple.** Register an explicit App ID for your bundle identifier in your Apple Developer account, then submit the [FinanceKit request form](https://developer.apple.com/contact/request/financekit/). Apple reviews the request against the eligibility rules on the [FinanceKit overview](https://developer.apple.com/financekit/) and the [FinanceKit APIs Addendum](https://developer.apple.com/contact/request/download/financekit.pdf). You need a paid Apple Developer Program membership.
2. **Enable the capability.** After Apple approves the request, enable FinanceKit on that App ID in the Developer portal.
3. **Add the entitlement.** In `ios/AnyFinance/AnyFinance.entitlements`, replace the empty `<dict/>` with a `<dict>` that contains:

   ```xml
   <key>com.apple.developer.financekit</key>
   <array>
       <string>financial-data</string>
   </array>
   ```

   The value is an **array containing `financial-data`**, not a Boolean. A Boolean does not match the provisioning profile.
4. **Sign and run on a device.** Set your team and bundle identifier (README, "Signing for your own device"), run `xcodegen`, and build to an eligible physical iPhone. Automatic signing regenerates the provisioning profile with the capability.
5. Keep the entitlement edit out of your commits.

**Alternative: a local entitlements file.** To keep the checked-in `AnyFinance.entitlements` empty, put the same key in the gitignored `ios/AnyFinance/AnyFinance.local.entitlements` (a full plist with a `<dict>`). `scripts/archive-testflight.sh` picks that file up automatically when it exists:

```bash
DEVELOPMENT_TEAM=YOUR_TEAM_ID ./scripts/archive-testflight.sh --upload
```

Without the entitlement, Apple Wallet shows as unavailable in Settings and the rest of the app works normally. Simulator builds always report Wallet as unavailable: FinanceKit data is device-only.

`NSFinancialDataUsageDescription` in `ios/AnyFinance/Info.plist` explains the local account, spending and tagging uses. It is already present and needs no change.

## Connect on a device

1. Run an entitled, signed build on an eligible physical iPhone, without `-DemoMode`.
2. Open **Settings → Apple Wallet → Connect Apple Wallet**.
3. Choose the accounts and available history in Apple's permission sheet. The app never requests permission automatically at launch.
4. The connection imports authorized balances and transactions, then shows account and transaction counts and the last sync. If a Wallet account matches an existing account, choose which provider should own it in Settings before it counts in totals.

Wallet-only connections use the real repository even if there are no transactions; they do not fall back to sample transactions.

## How AnyFinance uses FinanceKit

- **One import.** `Services/Wallet/FinanceKitClient.swift` is the only file that imports FinanceKit. It fully qualifies `FinanceKit.FinanceStore` to avoid the app's own `FinanceStore` name. Everything else talks to the `WalletClient` protocol, so tests use a fake.
- **Availability.** The client reports `.unavailable` in the Simulator and wherever `FinanceStore.isDataAvailable(.financialData)` is false. Settings then shows Wallet as unavailable and disables Connect.
- **Sync.** `WalletService` joins SimpleFIN and Plaid through `CompositeSyncService`. Launch, pull-to-refresh and background app refresh read Wallet data. There is no FinanceKit background-delivery extension.
- **Namespaced IDs.** Wallet accounts and transactions are keyed as `wallet:<UUID>`, so they cannot collide with other providers.
- **History tokens.** A Codable history token is stored per account and committed atomically with the inserted, updated and deleted transactions. An invalid token triggers a full reconciliation. Credits and debits, pending updates, manual names and tags, multi-tag rules and rule provenance are preserved.
- **Connection state.** `WalletStateRecord` stores connection state, the last success or error, and a session ID. Disconnect rotates the session ID so a suspended sync cannot restore deleted records.
- **Authorization checks.** Authorization is checked before and after reading history, including during the refresh throttle. Revocation purges Wallet imports when it is detected, and a successful sync removes accounts that are no longer shared. Permission changes made outside the app are detected the next time iOS lets the app run.
- **Disconnect and purge.** **Disconnect and remove Wallet data** immediately purges Wallet accounts, transactions, tag assignments, balance history, institution records and deletion markers, while preserving other providers and user-owned tags, groups and rules.
- **Erase synced data** removes imports from all providers, clears Wallet history tokens and invalidates pending syncs. It keeps connections and tag and rule definitions, so later refreshes can import authorized records again.

## Privacy boundaries

- **Isolation from Splitwise.** Wallet transactions cannot enter either Splitwise sharing flow, through the API or copy-and-open. Neither flow can create a sharing sheet for a Wallet record.
- **No remote services.** No Wallet records go to Plaid, SimpleFIN, remote AI, analytics or marketing. AnyFinance has no backend.
- **No implicit learning.** Manual Wallet tagging does not create a learned merchant profile. Rules are explicit, local and user-authored.
- **Local storage.** Wallet imports live in the same on-device SwiftData store as other providers and follow your iOS backup settings (see [`SECURITY.md`](../SECURITY.md)).

The app links a privacy policy from **Settings → About** (`https://anysoft.ai/anyfinance/privacy`). It describes the maintainers' build. If you distribute your own build, publish your own policy, point that link at it, and review the FinanceKit APIs Addendum's data protection and retention obligations.

## Tests

Wallet behaviour is covered by hermetic unit tests with a fake `WalletClient`: incremental imports, rules, duplicate-source choice, revoked access, session invalidation, rollback after history errors and provider isolation, with and without a connected Splitwise account. Fixtures stay in the test target.

## Identifiers

The Keychain service names keep their original `com.anysoft.anyfinance.*` strings. They are storage identifiers, not the bundle ID, and changing them would orphan saved connections on existing installs. Wallet itself stores no secrets in the Keychain.

## Primary sources

- [FinanceKit overview and eligibility](https://developer.apple.com/financekit/)
- [FinanceKit documentation](https://developer.apple.com/documentation/financekit)
- [FinanceKit entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.financekit)
- [FinanceKit entitlement request form](https://developer.apple.com/contact/request/financekit/)
- [FinanceKit APIs Addendum](https://developer.apple.com/contact/request/download/financekit.pdf)
