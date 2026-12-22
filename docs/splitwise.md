# Splitwise research notes (AnyFinance milestone 5)

**Date:** November 13, 2026.
**Scope:** official Splitwise self-serve API v3.0, enough to let the user paste a personal API key on the device, create a shared expense from a transaction, and delete it. No backend, no OAuth.
**Primary source:** [dev.splitwise.com](https://dev.splitwise.com/) — OpenAPI 3.0.1, API version 3.0.0, published from [github.com/splitwise/api-docs](https://github.com/splitwise/api-docs) (`splitwise.yaml` and the path/schema files referenced below). Fetched November 13, 2026.

This is a personal, single-user, on-device app. The Self-Serve API's terms and possible Pro requirement are called out in §2 and are a product fact the user should know, not something we paper over.

## 1. Sources

- [Splitwise API (dev.splitwise.com)](https://dev.splitwise.com/)
- [OpenAPI root (`splitwise.yaml`)](https://github.com/splitwise/api-docs/blob/main/splitwise.yaml)
- [Create expense](https://github.com/splitwise/api-docs/blob/main/paths/create_expense.yaml), [equal group split](https://github.com/splitwise/api-docs/blob/main/schemas/expense/equal_group_split.yaml), [by shares](https://github.com/splitwise/api-docs/blob/main/schemas/expense/by_shares.yaml), [common fields](https://github.com/splitwise/api-docs/blob/main/schemas/expense/common.yaml)
- [Delete expense](https://github.com/splitwise/api-docs/blob/main/paths/delete_expense.yaml), [Undelete expense](https://github.com/splitwise/api-docs/blob/main/paths/undelete_expense.yaml)
- [Get current user](https://github.com/splitwise/api-docs/blob/main/paths/get_current_user.yaml), [Get groups](https://github.com/splitwise/api-docs/blob/main/paths/get_groups.yaml), [Get friends](https://github.com/splitwise/api-docs/blob/main/paths/get_friends.yaml)
- [Get categories](https://github.com/splitwise/api-docs/blob/main/paths/get_categories.yaml), [Get currencies](https://github.com/splitwise/api-docs/blob/main/paths/get_currencies.yaml), [Get expense](https://github.com/splitwise/api-docs/blob/main/paths/get_expense.yaml)
- [Unauthorized error](https://github.com/splitwise/api-docs/blob/main/schemas/errors/unauthorized.yaml)
- App registration / personal API keys: [https://secure.splitwise.com/apps](https://secure.splitwise.com/apps)

## 2. Terms, non-commercial use, and a possible Pro requirement (read this)

From the Overview in `splitwise.yaml` (also on [dev.splitwise.com](https://dev.splitwise.com/)):

- The API is **not intended for commercial use**, as determined by Splitwise. Specifically, it **may not be used in connection with any fee-based service**. Commercial integrations should contact `developers@splitwise.com` for a commercial license. The Self-Serve API "may be suitable for internal prototyping and other exploratory work, but it is not intended for any commercial implementation."
- **Splitwise may impose conditions on use, including, for example, maintaining an active Splitwise Pro subscription.** The docs do not say that Pro is required today, only that Splitwise may require it. If a call comes back 403, treat that as a possible account/plan restriction and say so honestly in the UI — do not guess.
- Rate and access limits are "conservative", "subject to change at any time", and "not intended for commercial projects."

AnyFinance is a personal app: no fee-based service, no backend, one user pasting their own key to talk to their own account. That matches the "hobbyists and power users… programmatically interact with their own Splitwise account" purpose. It is still subject to those terms. This is not legal advice; Each user should read the [Terms of Use on the docs site](https://dev.splitwise.com/) themselves.

We do **not** implement OAuth (registering an app, authorization-code flow). That is documented and available, but the product is a personal API key only.

## 3. Base URL, authentication, and the personal API key

- **Base URL:** `https://secure.splitwise.com/api/v3.0` (`servers` in `splitwise.yaml`). Paths are appended, e.g. `https://secure.splitwise.com/api/v3.0/get_current_user`.
- **Two security schemes**, either of which may be used (`security: [OAuth, ApiKeyAuth]`):
  - `OAuth`: OAuth 2 authorization-code. Register at [secure.splitwise.com/apps](https://secure.splitwise.com/apps). We do not use this.
  - **`ApiKeyAuth`:** HTTP Bearer. Official description (verbatim sense): *For speed and ease of prototyping, you can generate a personal API key on your app's details page. You should present this key to the server via the Authorization header as a Bearer token. The API key is an access token for your personal account, so keep it as safe as you would a password.* If it is compromised, generate a new key on the same page (that invalidates the old one).
- **Header:** `Authorization: Bearer <personal API key>`. Also send `Accept: application/json` and, on POST with a body, `Content-Type: application/json`.
- Store the key **only** in the iOS Keychain: `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, `kSecAttrSynchronizable = false`, same pattern as Plaid and SimpleFIN. Never in the repo, UserDefaults, logs, error messages, or debug dumps. Never log the Authorization header. Use the existing `HTTPPerforming` door (HTTPS only, no cookies, same-host HTTPS redirects so a hostile redirect cannot carry the Bearer token elsewhere).

## 4. Endpoints we use

All paths are relative to the base URL. Methods are as in `paths/index.yaml`.

| Action | Method | Path | Success is… |
| --- | --- | --- | --- |
| Verify the key, show "Connected as \<name\>" | `GET` | `/get_current_user` | 200 with a `user` object (`id`, `first_name`, `last_name`, `email`, `default_currency`, `locale`, …). 401 if the key is invalid. |
| List groups | `GET` | `/get_groups` | 200 `{ "groups": [ … ] }`. **Note:** expenses not in a group are listed in a group with **ID 0**. Do not offer that row as a real group to pick; use it only as the "no group" / friends-only destination (`group_id: 0`). |
| List friends | `GET` | `/get_friends` | 200 `{ "friends": [ … ] }` (friends are users plus balances). |
| Splitwise categories | `GET` | `/get_categories` | 200 `{ "categories": [ parent with `subcategories` ] }`. This path is documented with `security: []` (no auth required), but calling it authenticated is fine. **When creating an expense you must use a subcategory, not a parent.** If you want the parent and nothing more specific, use that parent's **"Other"** subcategory. |
| Currencies | `GET` | `/get_currencies` | 200 `{ "currencies": [ { "currency_code", "unit" } ] }`. `currency_code` on create must be in this list (mostly ISO 4217, plus unofficial codes like BTC). |
| Create expense | `POST` | `/create_expense` | **200 is not enough.** Success only if `errors` is empty. See §5 and §6. |
| Get one expense | `GET` | `/get_expense/{id}` | 200 `{ "expense": { … } }`. |
| Delete expense | `POST` | `/delete_expense/{id}` | **200 is not enough.** Success only if `success` is `true`. Failure example: `{ "success": false, "errors": { "expense": ["does not exist, or has already been deleted"] } }`. |
| Restore a deleted expense | `POST` | `/undelete_expense/{id}` | Success only if `success` is `true`. We do not have to expose this in the first UI; it is documented for completeness (and tests can know it exists). |

## 5. `create_expense` parameters

`Content-Type: application/json`. Two request shapes (`oneOf`), sharing [common fields](https://github.com/splitwise/api-docs/blob/main/schemas/expense/common.yaml).

**Common (both shapes):**

| Field | Type | Notes |
| --- | --- | --- |
| `cost` | **string** (required) | Decimal, **limited to 2 decimal places**, e.g. `"25.00"`. Not a number. |
| `description` | string (required) | Short description. We prefill the merchant. |
| `details` | string or null | "Also known as notes." Optional in our sheet. |
| `date` | string, `date-time` | When the expense took place, e.g. `"2012-05-02T13:00:00Z"`. May differ from `created_at`. Prefill the transaction's date. |
| `repeat_interval` | enum | `never`, `weekly`, `fortnightly`, `monthly`, `yearly`. We send `never` or omit. |
| `currency_code` | string | Must be in `get_currencies`. Prefill the transaction's currency. |
| `category_id` | integer | A **subcategory** id from `get_categories`. Optional in the API; we offer a picker with a sensible default (the "Other" subcategory of "General" / "General" if present, otherwise the first "Other" subcategory — look up by **name**, do not hard-code an id). |

**Equal group split** ([equal_group_split.yaml](https://github.com/splitwise/api-docs/blob/main/schemas/expense/equal_group_split.yaml)):

- Required: `cost`, `description`, `group_id` (the real group — **not** a friends-only expense), `split_equally: true`.
- **When splitting equally, the authenticated user is assumed to be the payer.** We can only use this shape when (a) a real group is selected, (b) the split is equal, and (c) "who paid" is me. Otherwise use by-shares.

**Split by shares** ([by_shares.yaml](https://github.com/splitwise/api-docs/blob/main/schemas/expense/by_shares.yaml)):

- Required: `cost`, `description`, `group_id` (integer; **`0` to create an expense outside of a group**).
- Shares are **flattened JSON object keys**, not a nested array: `users__{i}__user_id`, `users__{i}__paid_share`, `users__{i}__owed_share`, and optionally `users__{i}__first_name`, `users__{i}__last_name`, `users__{i}__email`. The OpenAPI documents this with `users__0__…` / `users__1__…` examples and `x-additionalPropertiesName: users__{index}__{property}`.
- Each share must include `paid_share` and `owed_share` (decimal **strings**, 2 places) and be identified by `user_id` **or** `email` + `first_name` + `last_name`. We always have ids (current user, group members, friends), so we send `user_id`.
- `paid_share` / `owed_share` are amounts, not percentages. We convert percentages to amounts locally, then send amounts.
- Use this shape for: friends-only expenses (`group_id: 0`), a non-me payer, or exact / percentage splits. Also fine for an equal group split if we compute the shares ourselves (required when "who paid" is not me).

**Encoding we send (example, JSON body):**

```json
{
  "cost": "25.00",
  "description": "Blue Bottle Coffee",
  "date": "2026-11-13T17:00:00Z",
  "currency_code": "USD",
  "category_id": 18,
  "group_id": 0,
  "details": "optional note",
  "users__0__user_id": 111,
  "users__0__paid_share": "25.00",
  "users__0__owed_share": "12.50",
  "users__1__user_id": 222,
  "users__1__paid_share": "0.00",
  "users__1__owed_share": "12.50"
}
```

Do **not** send a nested `users` array for create — the documented request is flattened keys. The **response** expense object has a `users` array of shares; parse that, don't confuse the two.

## 6. Error format (this is easy to get wrong)

- **`POST /create_expense`:** HTTP **200 with a non-empty `errors` object is a failure.** Official note: "200 OK does not indicate a successful response. The operation was successful only if `errors` is empty." On success, `expenses` is a non-empty array (take `expenses[0].id` as the Splitwise expense id; `users` has each person's `owed_share` / `paid_share`). On 200-failure, show a readable summary of `errors` (an object; keys and shapes vary).
- **HTTP 400:** `{ "errors": { "base": ["Unrecognized parameter `bad_parameter`"] } }` — `errors.base` is an array of strings. Surface those strings.
- **HTTP 401:** `{ "error": "Invalid API request: you are not logged in" }` — note the **singular** `error` string, not `errors`. Treat as an invalid or expired key: clear, tell the user to paste a new key, do not crash. Do **not** automatically delete a key just because one request 401'd if we can also prompt; a Disconnect option is available. After a confirmed 401 on `get_current_user` (connect / verify), refuse to look "connected".
- **HTTP 403:** forbidden (schema in `schemas/errors/forbidden.yaml`). Possible plan/permission restriction, including the Pro condition in §2. Honest message; do not block the rest of the app.
- **HTTP 404:** not found.
- **`POST /delete_expense/{id}` and `/undelete_expense/{id}`:** 200 is success **only if `success` is true**.
- **HTTP 429:** official Rate Limits section: limits "vary by endpoint and resource" and "are subject to change at any time without notice." "If you make too many requests in a short period, the API will respond with an `HTTP 429 Too Many Requests` status code. When you receive a `429`, you should slow down the rate at which you're making requests and retry after a short delay." In practice they describe limits as "fairly lenient" for hobby/personal use. The docs do **not** mention a `Retry-After` header; if one is present, honour it, otherwise back off (short, bounded) and show a clear "try again in a moment" message. Never tight-loop. Do not block other app features.
- **Offline / transport errors:** `URLError`, no connection. Clear message, no crash, no Keychain wipe.

Never let a Splitwise failure block dashboard, sync, accounts, or tagging.

## 7. Opening an expense, and "my owed share"

The expense schema has `id`, `group_id` (nullable), `friendship_id` (nullable), `cost`, `currency_code`, `users` (shares), `repayments`, etc. It does **not** document a public web URL. The conventional web URL, used across unofficial clients and the Splitwise site, is:

`https://secure.splitwise.com/expenses/{id}`

Treat that as a **conventional** link (not an official OpenAPI field). Open it with `openURL`. Do not use a colored Splitwise logo; a monochrome SF Symbol is enough.

"My owed share" comes from the share for `user.id == current user` on the created expense (`owed_share`, a 2-decimal string). Persist it on the local link so the detail can say "In Splitwise · your share $X" without another network call. A later refresh can update it if we add one; not required for v1.

## 8. Splits and the leftover cent

All money we send is a 2-decimal string. Locally, work in integer cents.

- **Equal:** divide `cost` cents by `n` participants. Give each person `floor(total / n)` and distribute the leftover cents (one per person) in a **deterministic** order — e.g. first to the payer, then by user id — so shares always sum to the cost **to the cent**. Validate that before sending.
- **Exact amounts:** the user types owed amounts; they must sum to `cost` to the cent or we refuse to submit with a clear message.
- **Percentages:** convert to cents (percentage of cost), then apply the same leftover-cent rule so the amounts sum to cost. Show the resulting amounts.
- **Who paid:** default is me. That person gets `paid_share = cost`, everyone else `paid_share = "0.00"`. Paid shares must also sum to `cost`. If "who paid" is not me, we cannot use `split_equally: true`.
- The participants are: for a group, the group's members (current user included); for friends, me plus the selected friends (one or more). There must be at least one other person.

## 9. Implementation notes for AnyFinance

- Follow `docs/architecture.md` and `AGENTS.md`. Design system, logic in view models, both shells, same `TransactionDetailView`. Color only on tags. The Splitwise marker is **monochrome**.
- Reuse `HTTPPerforming` / `URLSessionHTTPClient`. Tests inject a fake; CI never hits the network.
- Keychain store + `InMemory` fake; pin Keychain attributes in tests the same way as `CredentialStoreTests` / `KeychainPlaidStore` (unsigned simulator has no Keychain entitlement).
- Local SwiftData link (new record, defaulted fields, lightweight migration): transaction id / unique key → Splitwise expense id, group or friend ids, my owed share, currency, maybe description. `FinanceDataStore` is the only writer. FinanceStore exposes the link for rows and detail.
- Already-linked transactions show the marker and cannot be added again without an explicit "Add again".
- "Remove from Splitwise" calls `delete_expense`; on success, drop or mark the local link. If delete says the expense is already gone, still clear the local link.
- Demo: a fake Splitwise client (no network), sample groups and friends, one seeded linked transaction. Previews and `-DemoMode` use it.
- Settings: a Splitwise section (next to Plaid / SimpleFIN). Paste key, verify with `get_current_user`, "Connected as \<first last\>", Disconnect (deletes the Keychain item; local links can remain until removed, or be kept as stale — prefer keep links, show that we're disconnected). A short honest footnote about the Self-Serve API being non-commercial and that Splitwise may require Pro. Tell the user where to get a key (`secure.splitwise.com/apps`) without pretending we host one.
- "Add to Splitwise" on transaction detail (toolbar or a clear action), both compact and regular. Sheet: prefilled amount (absolute value of the outflow), merchant as description, date, currency; group or friends (search); who paid (default me); equal / exact / percent; optional note; optional category with default. Submit disabled until shares add up.
- Never block other features. Never print or commit the API key.

## 10. What we are not doing

- OAuth, registering a Splitwise "app" client id/secret, or a backend.
- Creating friends, groups, comments, or payments through the API (we only list groups/friends and create/delete expenses).
- Syncing Splitwise balances into net worth, or importing Splitwise expenses as transactions.
- Using Splitwise brand green. Color stays on tags only.

## 11. Implementation decisions (milestone 5)

These are choices we made where the API docs are silent. None contradicts the sections above.

- **Leftover cent, percentages.** Each person gets `floor(cost × percent / 100)`. The cents lost to rounding go one each, in the §8 order (payer first, then ascending user id), but only to people with a non-zero percentage, so a 0% person never owes money. Percentages are typed with at most two decimals and must total exactly 100.00%.
- **Equal group split is Splitwise's.** With `split_equally: true` Splitwise divides the cost and may place the leftover cent differently from our local rule. We never trust our own number there: "your share" is read from the response's `users[]` (`owed_share` for the current user), falling back to our computed share only if it is missing.
- **Date.** `date` is noon local time of the transaction's calendar day, written as UTC (`…T20:00:00Z` for noon in Pacific time). Midnight local would land on the previous day for anyone east of UTC.
- **"Add again".** One local link per transaction. After a second successful `create_expense` the stored link is replaced with the new expense id; the first expense stays in Splitwise unless the user removed it first, and the app says so in the confirmation.
- **Delete.** `success: true` is the only success. `success: false` with a message saying the expense "does not exist" or "has already been deleted", and a 404, both count as "already gone": the local link is cleared. Any other failure keeps the link.
- **Retries.** 429 on a GET: one retry after `Retry-After` (bounded to 1–30 s, default 5 s) if the wait is at most 10 s; otherwise the error is shown with the wait. POSTs are never retried (a retried create could duplicate an expense). Nothing loops.
- **Groups.** The client drops group id 0 from `get_groups`, so the sheet can never offer it by name.
- **Categories.** Default subcategory: "Other" under "General", else any subcategory named "General", else the first "Other"; never a parent, never a hard-coded id. A failed `get_categories` does not block the sheet (the category is optional).
- **Profile item.** Next to the key, the Keychain holds a small non-secret `profile` item (user id and display name) so Settings can say "Connected as …" offline. Disconnect deletes both. Local expense links are kept after a Disconnect so rows keep their marker, and add/remove explain that Splitwise is disconnected.
- **Open link.** `https://secure.splitwise.com/expenses/{id}` is conventional (§7), opened only when the user taps "Open in Splitwise".
- **Unverified.** We have not observed a live `Retry-After` header on a Splitwise 429 (handled if present). `get_friends` also returns balance data we ignore. We have not confirmed whether a free account can call the API (§2).

## 12. No-API mode (copy & open)

**Date:** November 14, 2026 (milestone 6).

### Why

Splitwise's self-serve API now effectively requires Splitwise Pro (§2 said it *may*; in practice calls come back 403 or
keys can't be created without it). Many users don't have Pro, so the app must be fully useful without the API. **Manual
mode is the default.** The API flow (§3-§11) is unchanged and used when a working key is configured.

### What Splitwise gives us to open the app (verified, do not extend)

- **No documented URL scheme and no prefill deep link.** Neither [dev.splitwise.com](https://dev.splitwise.com/) nor
  [kb.splitwise.com](https://kb.splitwise.com/) describes one.
- **`splitwise://` is undocumented, but evidenced in the wild.** The shipping American Express iOS app (which has a
  Splitwise integration) lists `splitwise` in `LSApplicationQueriesSchemes` (archived Info.plist for
  `com.americanexpress.amexservice` 5.10.0 and 5.23.0:
  [data/43/43198.plist](https://github.com/relikd/ipa-archive) and `data/42/42784.plist` in
  `github.com/relikd/ipa-archive`), and third-party apps open `splitwise://` with an App Store fallback. There are **no
  known paths or query parameters for prefilling an expense**, so we only ever open the bare `splitwise://` (open the
  app, nothing more). We never invent a path, host or query.
- **Universal links.** `https://secure.splitwise.com/.well-known/apple-app-site-association` (same on `www.` and the apex)
  lists appID `PNVC5FHCQS.com.Splitwise.SplitwiseMobile` with paths `/applinks/*`, `/a/*`, `/optional_applinks/*`,
  `/i/*`, `/join/*`, `/m/*`, `/l/add_friend/*`, `/reset/*`, `/p/*`, `/activate`, `/activate/*`, `/wa/*`. None is
  documented for adding or prefilling an expense, so we don't use them. `/expenses/{id}` is **not** in the list, so
  "Open in Splitwise" for an API-created expense opens the web page, as before (§7, §11).
- **App Store fallback:** [apps.apple.com/us/app/splitwise/id458023433](https://apps.apple.com/us/app/splitwise/id458023433)
  (linked from [secure.splitwise.com/mobile](https://secure.splitwise.com/mobile)). Used when `canOpenURL(splitwise://)`
  is false.

### Mode selection

`SplitwiseAddMode.select(isConnected:keyRejected:planRestricted:)` (pure):

| Connected | Key rejected (401) | Plan restricted (403) | Mode |
| --- | --- | --- | --- |
| no | any | any | manual, `.noKey` |
| yes | yes | any | manual, `.keyRejected` |
| yes | no | yes | manual, `.planRestricted` |
| yes | no | no | API |

`SplitwiseController.planRestricted` is set when any call returns 403 (alongside `keyRejected` for 401), and cleared on a
successful connect or a disconnect. A connect that fails with 403 still shows its message and saves nothing.

**Error to fallback** (`SplitwiseAddMode.fallbackReason(for:)`): `.unauthorized` -> `.keyRejected`; `.forbidden` ->
`.planRestricted`; `.notConnected` -> `.noKey`; everything else (`notFound`, `rateLimited`, `rejected`, `network`,
`malformedResponse`, `badStatus`, `storageFailed`) -> nil, so transient errors keep the API flow's normal message. When
the API sheet's load or create fails with a 401/403 it offers "Add by hand instead", which switches to the manual sheet
carrying over the description, amount, date and note.

### The manual sheet and the text

Fields: amount, description (prefilled with the merchant), date, optional note, with a live preview. "Copy & open
Splitwise" copies the text and opens `splitwise://` (or the App Store page); a `ShareLink` offers the system share sheet;
"Mark as added to Splitwise" records the link. Nothing is sent to Splitwise by the app.

Text format (`SplitwiseShareText`): `Din Tai Fung, $84.20, Nov 12`; the year is added when the date isn't in the current
year (`Nov 12, 2025`); description and note are trimmed; an empty description becomes `Expense`; a non-empty note is a
second line; the amount is the absolute value with two decimals, formatted for the locale and currency.

### The manual link

`SplitwiseLinkRecord.isManual` (new attribute, default `false`: lightweight migration). A manual link has `expenseID` 0,
no group, no friends, `myOwedCents` 0, and `SplitwiseLink.expenseURL` is nil. The row marker shows for it. Its detail says
"Marked as added to Splitwise" with "Open Splitwise" (the app, else the App Store), "Add again" (reopens the manual
sheet) and "Unmark" (local only, no API call). "Remove from Splitwise" (the API delete) is never attempted for it.

### Info.plist

`LSApplicationQueriesSchemes` = `[splitwise]` in `ios/AnyFinance/Info.plist`, so `UIApplication.canOpenURL` can tell
whether the app is installed.

### Settings copy

"Adding expenses through Splitwise's API needs Splitwise Pro. You don't need it: without a key, Add to Splitwise copies
the details and opens the Splitwise app so you can paste them." When the plan is restricted: the key works but the plan
doesn't allow API writes, and the app is using copy & open.

### Unverified

We have not run `splitwise://` on a device with the app installed from this codebase; its behaviour is inferred from the
evidence above. If it ever stops opening the app, `canOpenURL` returns false and the App Store page is used.
