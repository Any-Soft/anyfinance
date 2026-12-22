# Plaid research notes (AnyFinance milestone 2)

> **Scope cut (Nov 12, 2026).** AnyFinance is **accounts + transactions + tags** only. There are no budgets and no investments. We therefore use the **Transactions** product (plus `/accounts/balance/get`) and nothing else: **no Investments, no Liabilities, no `/transactions/recurring/get`.** `/link/token/create` sends `products: ["transactions"]` and no `optional_products`. The sections below that describe those endpoints (marked **[NOT USED]**) are kept as research so they can be revived later; no code, models or fixtures for them exist. Liability *account types* (credit, loan) still store negative balances; that is the account type, not the Liabilities product.


**Researched:** November 12, 2026 (America/Los_Angeles).  
**Scope:** official Plaid documentation needed to link accounts on-device, with no backend, on a Trial plan.  
**Updated:** November 15, 2026: OAuth redirect verified with a signed build, signed LinkKit 7.4 build verified, and a Trial-plan Dashboard shows a 20-connection allocation. Real bank consent remains a device validation step. Mark other unconfirmed behavior as **[UNVERIFIED]**.

This is a single-user, on-device app that you build yourself. Several official Plaid rules assume a server. Those contradictions are called out in §2 and are a deliberate product decision, not an oversight.

---

## 1. Sources (all official unless noted)

- [Link iOS SDK](https://plaid.com/docs/link/ios/)
- [Plaid Link iOS for SPM](https://github.com/plaid/plaid-link-ios-spm) (`https://github.com/plaid/plaid-link-ios-spm.git`)
- [LinkKit 7 migration guide](https://github.com/plaid/plaid-link-ios/blob/master/v7-migration-guide.md)
- [Link endpoints (`/link/token/create`)](https://plaid.com/docs/api/link/)
- [Items (`/item/public_token/exchange`, `/item/remove`, `/item/get`)](https://plaid.com/docs/api/items/)
- [API overview (tokens, secrets, environments)](https://plaid.com/docs/api/)
- [Transactions API (`/transactions/sync`, `/refresh`; `/recurring/get` not used)](https://plaid.com/docs/api/products/transactions/)
- [Transactions integration overview](https://plaid.com/docs/transactions/)
- [Investments API — not used (scope cut)](https://plaid.com/docs/api/products/investments/)
- [Liabilities API — not used (scope cut)](https://plaid.com/docs/api/products/liabilities/)
- [OAuth guide](https://plaid.com/docs/link/oauth/)
- [Updating Items via Link (update mode)](https://plaid.com/docs/link/update-mode/)
- [Link troubleshooting](https://plaid.com/docs/link/troubleshooting/)
- [Link best practices](https://plaid.com/docs/link/best-practices/)
- [Plaid pricing and billing (Trial plan)](https://plaid.com/docs/account/billing/)
- [What is the Plaid Trial plan?](https://support.plaid.com/hc/en-us/articles/39994173227159-What-is-the-Plaid-Trial-plan)
- [What are Plaid's prices and pricing plans?](https://support.plaid.com/hc/en-us/articles/16110502116887-What-are-Plaid-s-prices-and-pricing-plans-and-how-do-they-differ)
- Apple: [Allowing apps and websites to link to your content](https://developer.apple.com/documentation/xcode/allowing-apps-and-websites-to-link-to-your-content) (Universal Links)

---

## 2. The no-backend plan vs official Plaid guidance (important tradeoff)

**Official guidance, which we are deliberately not following for this single-user, self-built app:**

- `/link/token/create` "should never happen directly from the mobile client, as it risks exposing your API secret" ([Link Android SDK](https://plaid.com/docs/link/android/index.html.md); the same rule is implied throughout the iOS docs, which use placeholders like `<#LINK_TOKEN_FROM_SERVER#>`).
- [API overview — Storing API data](https://plaid.com/docs/api/): "Except for the `public_token` and `link_token`, all Plaid tokens are long-lasting and should never be exposed on the client side." That includes `access_token` and the `secret`.
- Almost every product endpoint requires `client_id` and `secret` (body or `PLAID-CLIENT-ID` / `PLAID-SECRET` headers).

**What AnyFinance does instead (a deliberate decision):** there is no server. The user pastes their own `client_id` and `secret` in Settings. They live **only** in the iOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, `kSecAttrSynchronizable = false`). The app calls Plaid's HTTPS API with `URLSession`. Each Item's `access_token` is also Keychain-only. Nothing is in the repo, UserDefaults, logs, or backups we control.

**Risks this accepts:**

- Anyone with the unlocked device (or a Keychain dump from an unencrypted backup / jailbreak) can act as the Plaid app: create Items, pull transactions, burn the Trial's lifetime Item cap (removal does not free a slot — §10).
- Official Plaid support and security review assume a backend. If the user later upgrades off Trial, a security questionnaire will expect server-side secret handling ([OAuth guide, compliance center](https://plaid.com/docs/link/oauth/)).
- There is **no webhook receiver**. We cannot get `SYNC_UPDATES_AVAILABLE`, `ITEM: ERROR`, or `PENDING_EXPIRATION` in real time. We poll: app launch, pull-to-refresh (`/transactions/refresh` then `/transactions/sync`), and optional `BGAppRefreshTask`. Document this in the UI (last-sync time, "re-auth needed").

**Mitigations we will implement:** Keychain accessibility and non-sync as above; never log `secret`, `access_token`, `public_token`, or `client_id`; redact in `CustomStringConvertible` / debug dumps; HTTPS + TLS 1.2 only (Plaid requires TLS 1.2; [API overview](https://plaid.com/docs/api/)); no certificate pinning (Plaid forbids it); confirm before creating a Production Item; persist a lifetime Item counter that does not decrement on `/item/remove`.

This is acceptable for a single-user personal finance app on a device the user controls. It is **not** a pattern to copy into a multi-user product.

---

## 3. Link iOS SDK (LinkKit) via SPM

From [Link iOS SDK](https://plaid.com/docs/link/ios/) and [plaid-link-ios-spm](https://github.com/plaid/plaid-link-ios-spm):

- Use **`https://github.com/plaid/plaid-link-ios-spm`** (or `.git`). Do **not** use the main `plaid-link-ios` repo for SPM — it is ~1 GB of git history. The SPM repo is <500 KB and points at the precompiled `LinkKit.xcframework` on [plaid-link-ios releases](https://github.com/plaid/plaid-link-ios/releases).
- Product name: **`LinkKit`** for Swift (`import LinkKit`). `LinkKitObjC` is only for Objective-C.
- **LinkKit 7.x:** Xcode 16.1+, iOS 15+, Swift 5.10+. Installed and built on Nov 15, 2026: **7.4.0**. `ios/project.yml` pins `exactVersion: 7.5.0` so every build resolves the same binary; re-verify the session API when you bump it. CocoaPods is not supported in 7.x.
- LinkKit 7 is **session-based**, not Handler-based, and has native SwiftUI (`.sheet { linkSession?.sheet() }` and, per the [v7 migration guide](https://github.com/plaid/plaid-link-ios/blob/master/v7-migration-guide.md), modifiers like `.plaidLink(isPresented:token:...)`). Official iOS docs show:

```swift
let configuration = LinkTokenConfiguration(
    token: linkToken,
    onSuccess: { success in /* success.publicToken */ },
    onExit: { exit in },
    onEvent: { event in },
    onLoad: { /* ready to present */ }
)
linkSession = try Plaid.createPlaidLinkSession(configuration: configuration)
```

- Create the session when the screen appears (Link pre-loads). Present on user action.
- Isolate LinkKit behind a protocol so **unit tests never import or launch Link**. Tests inject a fake that returns a fixture `public_token`.
- **OAuth return is automatic.** Plaid removed the need to call `continue(from:)` on iOS in March 2023 ([official changelog](https://plaid.com/docs/changelog/)). The installed LinkKit 7.4 interface exposes no explicit resume method. Keep the same `PlaidLinkSession` alive and let its sheet handle the return; do not add a no-op URL handler or invent a resume API.

---

## 4. Token flow

Environments ([API overview](https://plaid.com/docs/api/)): **`https://sandbox.plaid.com`** and **`https://production.plaid.com`**. Items cannot move between environments. Trial Production traffic uses **production** (the Settings switch: Sandbox / Production; "Trial uses production"). All requests are `POST` with `Content-Type: application/json`.

### 4.1 `/link/token/create` — [docs](https://plaid.com/docs/api/link/)

Creates a short-lived, one-time `link_token` used to initialize Link.

Important fields for us:

- `client_id`, `secret`
- `client_name`: `"AnyFinance"`
- `language`: `"en"`
- `country_codes`: `["US"]`
- `user.client_user_id`: a stable on-device id (not a secret; generate once, store locally — **not** Keychain-necessary; can be an Application Support UUID). Required.
- `products`: `["transactions"]` only. We send no `optional_products` and no `additional_consented_products` (investments and liabilities were cut from scope).
- `transactions.days_requested`: default 90, max 730. 90 is fine for M2 (matches our SimpleFIN lookback).
- **`redirect_uri`:** required for iOS OAuth. Must be HTTPS, exactly matching a URI allowlisted in the Dashboard (no query string, no `#`, no wildcard in the API call). See §9.
- `webhook`: we have no server; **omit**.
- Update mode: pass the existing Item `access_token` and **do not** pass `products`. Same `redirect_uri`. The access token **does not change** after update mode ([update mode](https://plaid.com/docs/link/update-mode/)).

### 4.2 Link `onSuccess` → `public_token`

Ephemeral, **expires in 30 minutes** ([Items](https://plaid.com/docs/api/items/)). Exchange immediately. Metadata includes institution and accounts (name, mask, type, subtype) — use this for the SimpleFIN-collision picker (§11) *before* or right after exchange.

### 4.3 `/item/public_token/exchange` — [docs](https://plaid.com/docs/api/items/)

```json
{ "client_id": "...", "secret": "...", "public_token": "public-xxx" }
```

Returns `access_token` (long-lived; revoke with `/item/remove`) and `item_id` (not a secret; used to identify the Item). Store `access_token` in Keychain keyed by `item_id`. Persist `item_id`, institution, environment, cursor, and lifetime-counter increment on **Production** only.

### 4.4 `/item/remove`

Revokes the access token and disconnects the Item at Plaid. On Trial, **this does not free a Production slot** (§10). After a successful remove: delete the Keychain access token, stop syncing that Item, keep or delete local data according to the existing Disconnect vs Erase pattern (Disconnect = credentials only; Erase = local data).

### 4.5 `/item/get`

Useful to read `item.error` (`ITEM_LOGIN_REQUIRED`) and `item.status.transactions.last_successful_update` without webhooks.

---

## 5. `/transactions/sync` — [API](https://plaid.com/docs/api/products/transactions/), [overview](https://plaid.com/docs/transactions/)

The incremental API we must use. **Not** `/transactions/get`.

- First call: **omit `cursor`** (or pass null). Response includes `added`, `modified`, `removed` (removed is a list of `transaction_id`s), `next_cursor`, `has_more`.
- Persist **`next_cursor` per Item** (upper bound 256 chars of base64). Next call sends that cursor.
- If `has_more` is true, keep paginating. **Save the cursor from the first page of a `has_more` loop.** If a page fails (`TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION`), **restart the whole loop from that original cursor**, not the mid-loop `next_cursor`. Only persist the final `next_cursor` after the full loop succeeds.
- First call right after Item creation may return **empty arrays** — Plaid is still extracting. Retry with backoff (a few seconds is too soon; the overview suggests waiting for a webhook we do not have). Poll with a short delayed retry, then rely on pull-to-refresh / launch.
- Supports `credit`, `depository`, and `loan` accounts. Investment accounts have no transactions via this endpoint (we do not ingest investment transactions); they can still appear as ordinary accounts with a balance from `/accounts/balance/get`.
- Plaid typically refreshes 1–4 times per day per institution. On-demand: `/transactions/refresh` (§6).

**Amount sign (critical):** Plaid: **positive = money out**, negative = money in. Our `Transaction` model (SimpleFIN convention): **positive = money in**. **Negate Plaid amounts** when storing.

**Pending → posted:** A pending transaction may later appear in `removed` and the posted one in `added`, often with `pending_transaction_id` pointing at the old id. Apply `removed` then `modified` then `added` (or follow Plaid's recommended apply order: typically added, then modified, then removed — **implement the official overview's apply order** and cover both directions in tests). Do not leave a duplicate pending+posted pair. Preserve user-edited merchant / category / review state when the logical transaction is updated (same as SimpleFIN: user edits are not overwritten). If the id changes (pending id removed, new posted id), migrate user edits via `pending_transaction_id` when present.

**`personal_finance_category`:** object with `primary`, `detailed`, and often `confidence_level`. Map `primary` (and `detailed` when useful) onto our existing Category set (design-spec 8-hue chips). Keep the raw Plaid category on the record for debugging. Do not invent new chip colors.

**Ids:** Plaid `transaction_id` is unique per Item (stronger than SimpleFIN's per-account uniqueness). Still key our row as `(account_id, transaction_id)` for consistency. Plaid `account_id` is stable for the Item.

---

## 6. `/transactions/refresh` — [API](https://plaid.com/docs/api/products/transactions/)

On-demand extraction. Included in Trial ("Transactions (including Transactions Refresh)" — [billing](https://plaid.com/docs/account/billing/)). Call from **pull-to-refresh**. Latency is typically <10s, occasionally **30s+** — use a long timeout (at least 45s, preferably 60–90s). After it returns, call `/transactions/sync` with the stored cursor (we have no webhook). Not supported for Capital One (`ins_128026`) Items that are only non-depository (`PRODUCTS_NOT_SUPPORTED`) — treat as a soft failure and still try `/transactions/sync`.

---

## 7. `/transactions/recurring/get` — **[NOT USED]**

Returns inflow and outflow **streams** (recurring merchants / bills / income) plus associated transaction ids. **Not called.** The Recurring screen was cut, so there is no stream model and no call. If a per-transaction "recurring" flag is ever wanted, it would be derived from this endpoint into a flag on the transaction, not a separate screen.

---

## 8. Balances (investments and liabilities: not used)

### `/accounts/balance/get`

Real-time-ish balances. Trial includes Balance. Use on pull-to-refresh and after link. Write a balance snapshot (we already snapshot per SimpleFIN sync). Capital One non-depository accounts have freshness constraints — handle errors without failing the whole sync.

### `/investments/holdings/get` and `/investments/transactions/get` — **[NOT USED]** — [docs](https://plaid.com/docs/api/products/investments/)

Holdings: positions (`account_id`, `security_id`, quantity, cost basis, institution value/price) plus a `securities` array (ticker, name, type, close_price). Investment transactions are a **separate** product endpoint, paginated by date — not `/transactions/sync`. Cut from scope: nothing is persisted and no screen exists. A brokerage account is still an ordinary account (balance only).

### `/liabilities/get` — **[NOT USED]** — [docs](https://plaid.com/docs/api/products/liabilities/)

Credit cards (APR, last payment, minimum payment, overdue), student loans, mortgages. Cut from scope. Credit and loan accounts still carry negative balances from `/accounts/balance/get`.

---

## 9. OAuth and Universal Links (Chase, BofA, Wells Fargo)

**Required** for US institution connections. Without a correctly configured `redirect_uri`, OAuth banks (Chase, Wells Fargo, Bank of America, Capital One, and many others) **do not appear in Link** ([troubleshooting](https://plaid.com/docs/link/troubleshooting/)).

### Setting up OAuth for your own build

The checked-in `AnyFinance.entitlements` is empty, so a fresh build has no Associated Domains entitlement and cannot receive the OAuth return. The app's default redirect, `https://anysoft.ai/anyfinance/plaid/oauth`, is associated only with the maintainers' signed App ID; it does not return to a build signed by another team or with another bundle ID. To connect OAuth banks, use a domain you control:

1. **Choose a redirect URL** on your domain, for example `https://example.com/anyfinance/plaid/oauth`. Serve a small static HTTPS page there as a fallback for when the Universal Link does not open the app. Keep it free of scripts and analytics, do not reflect query parameters, and tell the user to return to the app.
2. **Host an `apple-app-site-association` file** at `https://<your domain>/.well-known/apple-app-site-association`. It must be served over HTTPS with a valid certificate, as JSON (`Content-Type: application/json`), **without redirects** and without a file extension. The `appIDs` entry is `<TEAMID>.<bundle id>`, and `components` lists the redirect path:
   ```json
   {
     "applinks": {
       "details": [
         {
           "appIDs": ["<TEAMID>.<your bundle id>"],
           "components": [{ "/": "/anyfinance/plaid/oauth" }]
         }
       ]
     }
   }
   ```
   Apple fetches the file through its CDN, so a change can take a while to reach devices. Both the redirect path and the association file must respond directly; a redirect from the apex domain to `www` (or the reverse) breaks the association for the redirected host.
3. **Add the Associated Domains entitlement**, either to `ios/AnyFinance/AnyFinance.entitlements`, inside the top-level `<dict>` (replace the empty `<dict/>`), or to the gitignored `ios/AnyFinance/AnyFinance.local.entitlements`, which `scripts/archive-testflight.sh` uses automatically when it exists (`DEVELOPMENT_TEAM=YOUR_TEAM_ID ./scripts/archive-testflight.sh --upload`). Use your domain in place of `anysoft.ai`:
   ```xml
   <key>com.apple.developer.associated-domains</key>
   <array>
       <string>applinks:anysoft.ai</string>
   </array>
   ```
   Associated Domains needs a paid Apple Developer Program team; free personal teams cannot sign it. Keep this edit out of your commits (README, "Signing for your own device").
4. **Register the redirect in the Plaid Dashboard** under Build → API → Allowed redirect URIs. It must match exactly.
5. **Enter the same URL in the app** in the Plaid setup's OAuth redirect field. Initial linking and update mode send the exact same URI. A blank setting falls back to the default; custom values are preserved.

LinkKit resumes OAuth automatically. `LinkKitPresenter` retains its session until success/exit and presents the SDK sheet above Settings. An SDK exit with an error is a failure, not a user cancellation.

Custom URL schemes are not supported. A real-bank app-to-app/browser consent round trip still needs validation on the device.

### Institution-specific (official [OAuth guide](https://plaid.com/docs/link/oauth/))

- **Chase:** On a **Trial plan, the Security Questionnaire is not required** for Chase Production access ("Unless you are on a Trial plan, you must complete the Security Questionnaire…"). User picks consent duration: 6 months, 1 year, or "always" ("always" only if Auth is enabled — we are not using Auth, so expect 6 months or 1 year). Expiry → `ITEM_LOGIN_REQUIRED`. Creating a new Chase Item with the same credentials but a different account set can **invalidate the existing Item**. Account selections persist across Items. Handle update mode for expiry. Tokenized account numbers matter only for Auth/Transfer, which we do not use.
- **Bank of America:** Migration to a new BofA API ended **October 15, 2026**. Unmigrated Items are `ITEM_LOGIN_REQUIRED`; update mode moves them to the new API. New API: **12-month consent expiration**, and BofA hosts its own account-select screen.
- **Wells Fargo:** No institution-specific business-logic section in the OAuth guide (retrieved Nov 12). It is a major OAuth bank. Same Universal Link / `redirect_uri` requirements; without them, Wells (named in [troubleshooting](https://plaid.com/docs/link/troubleshooting/) alongside Capital One) will not appear in Link.
- **Capital One:** 1-year consent; `/transactions/refresh` may be `PRODUCTS_NOT_SUPPORTED` for non-depository-only Items; often **no pending transactions**; descriptions may be redacted.
- **Charles Schwab:** extra waiting period (up to 5 business days) after Production approval — Trial's "almost all OAuth institutions immediately" may still exclude some brokerages. Only one active Schwab OAuth Item per user per app; a new link **invalidates** the old one.
- **PNC:** Trial skips the "latest MSA" requirement that paid plans have.

### Update mode for `ITEM_LOGIN_REQUIRED`

[Updating Items via Link](https://plaid.com/docs/link/update-mode/): `/link/token/create` with the existing `access_token` + `redirect_uri` (no `products`). Launch LinkKit with that token. After success, **do not re-exchange for a new access token** (it is unchanged). Then sync again. Surface a clear "Reconnect" action on the Item / Settings when we see `ITEM_LOGIN_REQUIRED` from any API call. Sandbox test: `/sandbox/item/reset_login` (we can expose this only in Sandbox, or just unit-test the update-mode token request with fixtures).

---

## 10. Trial plan limits — [billing](https://plaid.com/docs/account/billing/), [help center](https://support.plaid.com/hc/en-us/articles/39994173227159-What-is-the-Plaid-Trial-plan)

- New US/Canada teams created on or after **April 15, 2026**.
- **Free Production** with real institutions. Sign up: [dashboard.plaid.com/trial-plan](https://dashboard.plaid.com/trial-plan).
- **Observed Dashboard allocation: 20 Production connections**, verified November 15, 2026. The public Trial docs retrieved still say 10; this app follows the signed-in account's displayed allocation. An Item is one connection to one institution (one login). **`/item/remove` does not free a slot.** Duplicate links of the same account also count. "All access tokens created in Production will count against your Trial plan Item limit."
- API calls on already-connected Items are **not capped**.
- Products included: Assets, Auth, Balance, Identity, **Investments (incl. Investments Refresh)**, **Liabilities**, **Transactions (incl. Transactions Refresh)**, Statements. (We use Balance and Transactions + Refresh only. Investments and Liabilities are included in Trial but deliberately unused.)
- Almost all OAuth institutions are available on Trial without the full Production registration; Security Questionnaire is deferred until a paid upgrade. **Once you apply for paid Production, you cannot revert to Trial.**
- Trial traffic is **Production** environment (production `secret` + `https://production.plaid.com`). Sandbox remains free and unlimited and does **not** count against the allocation.
- **UI we must ship:** a visible **Items-used counter** (`N of 20` Production Items ever created). Before starting Link in Production, confirm: "This uses a lifetime Trial slot (N of 20 used). Removing the Item later will not free the slot. Continue?" Block Link at 20 with an explanation and a link to Plaid's upgrade docs. Persist the counter **on device**; increment only after a successful Production `public_token` exchange. If the Keychain/counter is lost, the user can still burn slots at Plaid — show a reminder to check the Dashboard homepage count as source of truth.

---

## 11. One provider per account (Plaid vs SimpleFIN)

Each account is owned by **exactly one** provider. Model a `provider` field (`simplefin` | `plaid`). When a newly linked Plaid account matches an existing SimpleFIN account, **ask the user** which provider owns it; **never double-count** (one row, one contribution to net worth).

Suggested match: same institution (name / Plaid `institution_id` vs SimpleFIN org name/domain — fuzzy, case-insensitive) **and** (account **mask** last-4 if both have it, else normalized account **name**). If multiple candidates, list them. If the user picks Plaid, keep Plaid as the sync source and stop treating the SimpleFIN row as a separate account (hide or attach as "replaced by Plaid", do not sum both). Inverse if they pick SimpleFIN. Record the decision so later syncs do not recreate the duplicate.

Identity: do not overload `simplefinId` as the only unique key. Use a stable app id plus `(provider, providerAccountId)` (Plaid `account_id` or SimpleFIN account id). Lightweight SwiftData migration: existing rows are `provider = simplefin`, `providerAccountId = simplefinId`.

---

## 12. Device setup

1. In **Settings → Plaid**, choose **Production**, then enter your `client_id` and Production secret in the app. Credentials are stored only in Keychain and sent to Plaid over HTTPS. Never paste them into source code or logs.
2. For OAuth banks, set the OAuth redirect to the URL you configured in §9. The default, `https://anysoft.ai/anyfinance/plaid/oauth`, only returns to the maintainers' signed build.
3. Choose **Link a bank**, confirm the Trial slot, and complete the bank's consent. Select the accounts you want together within the same login.
4. Watch the Dashboard connection count; it is authoritative if the on-device ledger is lost. Disconnecting does not restore a lifetime slot.
5. If a secret is ever leaked, rotate it in the Dashboard.

OAuth banks additionally need the redirect, association file and Associated Domains entitlement from §9. Sandbox remains available for isolated development but is not required for a real-data setup.

---

## 12a. As implemented (November 15, 2026)

- `AnyFinance.entitlements` is checked in empty. Associated Domains (`applinks:<your domain>`, §9) and FinanceKit (`docs/financekit.md`) are opt-in local edits; the OAuth return was verified in a signed device build with the Associated Domains entitlement present.
- LinkKit 7.4 session APIs compile for device and simulator; no explicit OAuth resume method is needed.
- `PlaidLinkHost` belongs to Settings so Link is presented above the existing sheet. Settings cannot dismiss interactively while Link is active.
- Default/blank redirect handling and identical initial/update token requests are covered by unit tests. The 20-connection Trial gate is covered at its last available slot and full limit.
- Plaid sends credentials as `PLAID-CLIENT-ID` / `PLAID-SECRET` headers; request bodies carry `access_token` / `public_token` only where required.

## 13. Open / unverified

- Real Production bank consent/return and initial account import on the physical device.
- Whether a Trial team can use Fidelity / Schwab immediately (docs disagree slightly: Trial "almost all immediately" vs Schwab's post-approval waiting period).
- Wells Fargo-specific consent duration or account-select quirks — not listed in the institution-specific OAuth section retrieved Nov 12.
- Apply-order edge cases for pending → posted when `pending_transaction_id` is absent.

---
