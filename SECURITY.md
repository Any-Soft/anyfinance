# Security policy

## Reporting a vulnerability

Please report security issues privately. Do not open a public issue or pull request for a vulnerability.

Use GitHub's private vulnerability reporting: open the repository's **Security** tab and choose **Report a vulnerability**. This creates a private security advisory visible only to you and the maintainers.

Include what you found, the affected version or commit, and steps to reproduce. Never include real credentials, access URLs, tokens or personal financial data in a report; use redacted or fake values.

AnyFinance is maintained on a best-effort basis. We will acknowledge reports as soon as we can and credit reporters in the advisory unless they prefer otherwise.

## Supported versions

AnyFinance has no tagged releases yet. Security fixes land on the `main` branch only, so build from the latest `main`.

| Version | Supported |
|---|---|
| Latest `main` | Yes |
| Older commits and forks | No |

## Security model

AnyFinance is a single-user app that runs entirely on the device.

### No backend

There is no AnyFinance server, account system, analytics or telemetry. The app makes network requests only to the providers you connect: SimpleFIN Bridge, Plaid (including the Plaid Link SDK) and Splitwise. Apple Wallet data is read on the device through FinanceKit. AI tagging uses Apple's on-device Foundation Models and makes no network request.

### Secrets stay in the Keychain

These secrets are stored only in the iOS Keychain:

- the SimpleFIN access URL, which contains credentials
- the Plaid `client_id`, the secret for each environment, and each connection's access token
- the Splitwise API key

Every item uses `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` and is not synchronizable, so it is not synced to iCloud Keychain and does not migrate to another device. Secrets are never written to `UserDefaults`, SwiftData, files or logs, and the types that hold them redact themselves when printed. The SimpleFIN setup token is used once for the claim and is not kept.

Non-secret settings, such as the Plaid environment and OAuth redirect address, saved filters and preferences, are stored in `UserDefaults`.

### Network

All provider requests use HTTPS. The shared HTTP client rejects non-HTTPS URLs, requires TLS 1.2 or later, and refuses redirects to another host or to a non-HTTPS URL. SimpleFIN credentials are sent in an `Authorization` header, not in the request URL. Error text from servers is sanitized before it is shown.

### Data on the device

Accounts, transactions, balances, tags, rules and notes are stored in a local SwiftData store in the app's container. That store is protected by the device's passcode and iOS data protection, not by additional app-level encryption. It can be included in device backups according to your iOS backup settings, so protect your backups as you would the device.

Each provider's disconnect controls remove its imported data, and **Settings → About → Storage & reset** clears imports from every provider.

### Apple Wallet data

Apple Wallet (FinanceKit) records stay on the device. They are never sent to Splitwise, through either the API or the copy-and-open flow, nor to Plaid, SimpleFIN or any other remote service.

### Plaid secret on the device: a deliberate tradeoff

Plaid's guidance is to keep the API secret and access tokens on a server and never expose them to a client. AnyFinance has no server. You enter your own Plaid `client_id` and secret, and the app stores them in the Keychain on your device and calls Plaid directly.

The consequence: anyone who can extract data from the unlocked device, for example through a compromised or jailbroken device, could act as your Plaid application. They could read the connected accounts' transactions and balances, create new connections and use up a Trial plan's connection limit.

This is acceptable for a personal app that you build yourself, with your own Plaid keys, on a device you control. It is **not** an acceptable design for a multi-user or distributed product, which must keep the secret on a server. If you suspect your secret has leaked, rotate it in the Plaid Dashboard.

There is also no webhook receiver. The app polls Plaid on launch, on refresh and during background refresh.

More detail is in [`docs/plaid-notes.md`](docs/plaid-notes.md) §2.

### Building it yourself

- Never commit tokens, access URLs, API keys, `.env` files or Keychain dumps. Test fixtures use fake values only.
- Demo mode (`-DemoMode`, Debug builds only) uses in-memory fictional data and never touches the Keychain or the network.
- The checked-in entitlements file is empty. FinanceKit and Associated Domains are opt-in local edits; do not commit them. The default Plaid OAuth redirect belongs to the maintainers' domain, so see the [README](README.md) before connecting OAuth banks in your own build.
