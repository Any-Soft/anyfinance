# On-device AI transaction categorization

Research notes for milestone 3: categorize SimpleFIN (and any still-uncategorized) transactions with Apple's on-device Foundation Models, plus a merchant-memory learning loop. Written November 13, 2026 against the current Apple documentation for iOS 27.2 / WWDC 2026. The iOS 27 APIs are newer than many model training cutoffs — follow these pages, not remembered iOS 26 names, when they disagree.

This feature is **fully on-device**. There is no backend, and we do **not** use Private Cloud Compute or any server model. Transaction descriptions, amounts, and tags never leave the phone.

## Current behavior — November 15, 2026

This section supersedes the historical backfill and merchant-learning implementation notes below.

- Manual edits affect only the selected transaction. No implicit merchant rules are learned or applied; legacy memory records remain for schema compatibility.
- Automatic AI claims only **newly imported** transactions from SimpleFIN, Plaid and Wallet. `TransactionRecord.aiTaggingPending` is optional: migrated rows are nil/ineligible, new rows start true, and a run atomically consumes eligibility. Repeated syncs never turn old rows back on. Pending → posted Plaid replacements inherit eligibility, AI tags and notes.
- Rules run first. Both candidate selection and the final write recheck the current rule engine, including account-only rules and rules saved without historical application. New manual choices, including No tags, are protected. New provider tags can be improved by AI; later provider syncs preserve AI choices unless an explicit rule applies.
- Automatic passes do not revisit old failures, empty answers or transactions imported while the toggle/model was off. Background limits leave only unprocessed new imports queued. There is no automatic historical backfill.
- **Retag all with AI** requires a destructive confirmation explaining that manual tags/No tags can be replaced, AI may be wrong, totals may change and there is no automatic undo. This explicit operation can run while automatic AI is off; it includes old transactions (and transfers), but always excludes current rule matches. No valid result means existing tags remain.
- Both modes use only the current tag catalog. The store revalidates returned IDs and checks a full snapshot plus `tagRevision`, so deleted tags, edits, account changes and rules created during generation win over stale results. Nothing is cleared in advance. Storage/model errors are reported without exposing transaction text.
- Notes are local metadata, never part of an AI request. Framework selection, privacy and dynamic-schema guidance below remain unchanged. All tests use mocked inference; simulator/demo mode does not claim to verify actual model output.

## Official sources

### Framework and API

- [Foundation Models](https://developer.apple.com/documentation/foundationmodels) — framework overview. On-device models for summarization, entity extraction, classification; Private Cloud Compute (and other server models) exist for larger context / stronger reasoning, and we deliberately do not use them.
- [SystemLanguageModel](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel) — the on-device Apple Foundation Model. Use `SystemLanguageModel.default` for general-purpose generation. Specialized `UseCase` values (e.g. `.contentTagging`) exist; they are not the right fit for mapping a merchant onto the user's finance tags (see below).
- [SystemLanguageModel.Availability](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.enum) and [UnavailableReason](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.enum/unavailablereason) — runtime availability.
- [Detecting available Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models) — availability, variants (AFM Core / AFM Core Advanced), versions, context-window variance, and (for PCC only) quota. **iOS 27 note:** "Apple Intelligence is on by default and can no longer be turned off."
- [LanguageModelSession](https://developer.apple.com/documentation/foundationmodels/languagemodelsession) — the session that prompts the model. Stateful: each `respond` is recorded in the transcript and consumes the context window.
- [prewarm(promptPrefix:)](https://developer.apple.com/documentation/foundationmodels/languagemodelsession/prewarm(promptprefix:)) — load session assets ahead of a request.
- [Generating Swift data structures with guided generation](https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation) — `@Generable` / `@Guide`.
- [DynamicGenerationSchema](https://developer.apple.com/documentation/foundationmodels/dynamicgenerationschema) — runtime schemas, including [`init(name:description:anyOf:)`](https://developer.apple.com/documentation/foundationmodels/dynamicgenerationschema/init(name:description:anyof:)) which accepts `[String]` choices. Convert to a validated [`GenerationSchema(root:dependencies:)`](https://developer.apple.com/documentation/foundationmodels/generationschema/init(root:dependencies:)) before inference.
- [GenerationGuide.anyOf(_:)](https://developer.apple.com/documentation/foundationmodels/generationguide/anyof(_:)) — compile-time "string must be one of these values" (only for values known at compile time). For the user's tag list, use the dynamic `anyOf` schema instead.
- [respond(to:schema:includeSchemaInPrompt:options:)](https://developer.apple.com/documentation/foundationmodels/languagemodelsession/respond(to:schema:includeschemainprompt:options:)) — prompt + runtime `GenerationSchema`; returns `Response<GeneratedContent>`.
- [Managing the context window](https://developer.apple.com/documentation/foundationmodels/managing-the-context-window) — 4096-token default for the on-device model; everything counts; how to recover.
- [LanguageModelError](https://developer.apple.com/documentation/foundationmodels/languagemodelerror) — iOS 27 error type (`@nonexhaustive`). iOS 26's `LanguageModelSession.GenerationError` is deprecated in 27.0.
- [LanguageModelError.rateLimited](https://developer.apple.com/documentation/foundationmodels/languagemodelerror/ratelimited(_:)) — too many requests in a short window; `resetDate` is when a retry is likely to succeed.
- [SystemLanguageModel.Error.assetsUnavailable](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/error) — model assets not available (iOS 27; replaced the deprecated `GenerationError.assetsUnavailable`).
- [tokenCount(for:)](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/tokencount(for:)) — count tokens for instructions, prompts, schemas, or transcript entries. [`contextSize`](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/contextsize) is the session maximum (varies by variant/version; always read it at runtime).
- [LanguageModelSession.Usage](https://developer.apple.com/documentation/foundationmodels/languagemodelsession/usage-swift.struct) — input/output/total token counts per response (iOS 27).
- [Updating prompts for new model versions](https://developer.apple.com/documentation/foundationmodels/updating-prompts-for-new-model-versions) — prompts can need revision when the on-device model updates (26.0–26.3 / 26.4 / 27.0).
- [Categorizing and organizing data with content tags](https://developer.apple.com/documentation/foundationmodels/categorizing-and-organizing-data-with-content-tags) — the `.contentTagging` use case. It extracts topics / actions / objects / emotions; Apple says to use the **general** model when you are not tagging those kinds. We use `SystemLanguageModel.default`.
- [Foundation Models updates](https://developer.apple.com/documentation/updates/foundationmodels) — WWDC 2026 and March/February 2026 release notes.
- [Prompting an on-device foundation model](https://developer.apple.com/documentation/foundationmodels/prompting-an-on-device-foundation-model)
- [Improving the safety of generative model output](https://developer.apple.com/documentation/foundationmodels/improving-the-safety-of-generative-model-output)
- [Acceptable Use Requirements for the Foundation Models Framework](https://developer.apple.com/apple-intelligence/acceptable-use-requirements-for-the-foundation-models-framework)

### Human Interface Guidelines

- [HIG: Generative AI](https://developer.apple.com/design/human-interface-guidelines/generative-ai) (updated June 8, 2026). Relevant rules we follow:
  - **Keep people in control.** Honor requests, let people dismiss / revert / retry. Clearly identify when and where AI is used. Let people refine results and confirm them.
  - **Fallback.** "Ensure a great experience even when generative features aren’t available or people opt not to use them." Categorization is complementary: the app works with Uncategorized and with manual / memory tags if the model is missing.
  - **Transparency.** Disclose AI. Set expectations about what it can and cannot do.
  - **Privacy.** "On-device models keep people’s information on their device, respond quickly, and work offline." Prefer on-device. "The Foundation Models framework requires a compatible device with Apple Intelligence turned on."
  - **Feedback** is voluntary and must not interrupt; we don't add a thumbs-up chrome in this milestone (confirm / change of a suggested tag is the feedback loop).

### WWDC sessions

- [WWDC 2025-301: Deep dive into the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2025/301/) — guided generation, dynamic schemas, context-window recovery (start a new session; optionally seed it with condensed transcript).
- [WWDC 2025-248: Explore prompt design & safety for on-device foundation models](https://developer.apple.com/videos/play/wwdc2025/248/) — on-device model is a compact general-purpose LLM (about 3 billion parameters), limited world knowledge; instructions must come from the developer, never untrusted input mixed into instructions; guardrails on input and output.
- [WWDC 2026-241: What’s new in the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2026/241/) — rebuilt on-device model, Private Cloud Compute (larger context, ~32K, daily quota, entitlement, network) which we do **not** use, `LanguageModel` protocol, open-source utilities.
- [WWDC 2026-227](https://developer.apple.com/videos/play/wwdc2026/227/) — referenced from the HIG Generative AI page.

---

## Availability

Before any inference, create `SystemLanguageModel.default` and inspect `availability` (or `isAvailable` for a Boolean). Official pattern:

```swift
let model = SystemLanguageModel.default
switch model.availability {
case .available:
    // Ready.
case .unavailable(.deviceNotEligible):
    // The device does not support Apple Intelligence.
case .unavailable(.appleIntelligenceNotEnabled):
    // Apple Intelligence is not enabled.
    // On iOS 27+, Apple Intelligence is on by default and can no longer be turned off,
    // but this case still exists in the enum (older OS, unusual configurations).
case .unavailable(.modelNotReady):
    // The model isn't ready because it's downloading or because of other system reasons.
case .unavailable(let other):
    // Unknown / future reason. Handle forward-compatibly.
@unknown default:
    // Same.
}
```

Sources: [SystemLanguageModel](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel), [UnavailableReason](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.enum/unavailablereason) cases:

| Case | Official description |
|---|---|
| `appleIntelligenceNotEnabled` | "Apple Intelligence is not enabled on the system." |
| `deviceNotEligible` | "The device does not support Apple Intelligence." |
| `modelNotReady` | "The models aren’t available on the user’s device." (downloading or other system reasons) |

The specialized `UseCase` models (including `.contentTagging`) are not available unless the default use case is available — always check `SystemLanguageModel.default` first ([Detecting available Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models)).

When the model is unavailable we **skip quietly**: leave transactions uncategorized (or already tagged), do not error the sync, and show a small Settings note that explains the reason in plain language. The Settings toggle (on by default) can also turn AI categorization off even when the model is available.

### Simulator and CI

Apple's current availability article lists device eligibility, region, language, and storage. It does **not** list the iOS Simulator as a supported Apple Foundation Models environment. At runtime the Availability API is authoritative:

- On the iPhone Duo simulator — and on GitHub Actions `xcode-27` runners — expect `.unavailable(.deviceNotEligible)` or `.modelNotReady`. The implementation must treat that as a normal fallback, not a crash or a failed test.
- Historically (iOS 26 / WWDC 2025), some Apple Silicon Macs could serve the on-device model to the simulator if Apple Intelligence was enabled on the **Mac**. That is host-dependent and must not be assumed. Availability alone does not guarantee inference: the November 13 Duo probe reported available but the runtime rejected generation as unsupported. Settings must also explain generation failures.
- **Unit tests never run model inference.** Pipeline tests use a `TransactionCategorizer` mock; schema regression tests construct a real `GenerationSchema` without loading a model. Both are hermetic.
- To exercise the real Foundation Models path, run the app on a **physical Apple Intelligence-capable iPhone** (the Duo, or any eligible device) with the model downloaded. In iOS 27 Apple Intelligence is on by default. The Settings note reports the exact `UnavailableReason` if it still can't run.

### Private Cloud Compute — do not use

[`PrivateCloudComputeLanguageModel`](https://developer.apple.com/documentation/foundationmodels/privatecloudcomputelanguagemodel) is a server-side Apple model with a larger context window, an entitlement, authentication, a **daily quota** (`quotaUsage.isLimitReached`), and a network path. AnyFinance's product rule is that all data stays on the device and this feature makes **no network calls**. We only use `SystemLanguageModel`.

---

## LanguageModelSession, prewarm, and guided generation

### Session

```swift
let session = LanguageModelSession(
    model: model,
    instructions: """
        You assign personal-finance category tags to bank transactions.
        Pick exactly one tag from the provided list, or "none" if none fits.
        Prefer the most specific fitting tag. Do not invent tags.
        """
)
```

Instructions are the developer's rules and must not include untrusted transaction text ([WWDC 2025-248](https://developer.apple.com/videos/play/wwdc2025/248/), [Improving the safety of generative model output](https://developer.apple.com/documentation/foundationmodels/improving-the-safety-of-generative-model-output)). Merchant names, raw descriptions, and amounts go in the **prompt**.

A session is **single-flight**: a second `respond` while `isResponding` is true throws `LanguageModelSession.Error.concurrentRequests` (iOS 27; this moved out of the deprecated `GenerationError`). Serialize requests on a given session.

### prewarm

[`prewarm(promptPrefix:)`](https://developer.apple.com/documentation/foundationmodels/languagemodelsession/prewarm(promptprefix:)):

```swift
final func prewarm(promptPrefix: Prompt? = nil)
```

- "Loads the resources required for this session into memory ahead of a request."
- Useful when there is a strong signal the session will be used within a few seconds. **Only call it when there is at least a 1 second window before `respond`.**
- Passing a known prompt prefix lets the system process it eagerly and reduce latency.
- **"Calling this method doesn’t guarantee that the system loads your assets immediately, particularly if your app is running in the background or the system is under load."**
- Call `prewarm()` when a sync finishes and we are about to categorize, and when the user opens Settings and taps "Recategorize uncategorized". Do not rely on it having completed.

### Constraining output to the user's tag list

The tag list is user-defined at runtime, so a compile-time `@Generable` enum or `@Guide(.anyOf(["Dining", "Groceries"]))` is not sufficient. Use a **dynamic any-of schema**, which guided generation will enforce (the model cannot invent a string outside the list):

```swift
let choices = tagNames + ["none"]
let tagSchema = DynamicGenerationSchema(
    name: "TagName",
    description: "One of the user's tags, or none.",
    anyOf: choices
)
let resultSchema = DynamicGenerationSchema(
    name: "Categorization",
    description: "A tag assignment for one transaction.",
    properties: [
        DynamicGenerationSchema.Property(
            name: "tag",
            description: "The chosen tag name, or none.",
            schema: tagSchema
        ),
        DynamicGenerationSchema.Property(
            name: "confidence",
            description: "Confidence from 0 to 1.",
            schema: DynamicGenerationSchema(type: Float.self, guides: [.range(0.0...1.0)])
        ),
    ]
)
let schema = try GenerationSchema(root: resultSchema, dependencies: [])
let response = try await session.respond(to: prompt, schema: schema)
let tag: String = try response.content.value(String.self, forProperty: "tag")
```

Official API:

- `DynamicGenerationSchema.init(name:description:anyOf:)` has an overload `anyOf choices: [String]` and one for `[DynamicGenerationSchema]` ([docs](https://developer.apple.com/documentation/foundationmodels/dynamicgenerationschema/init(name:description:anyof:))).
- `DynamicGenerationSchema.Property.init(name:description:schema:isOptional:)` ([docs](https://developer.apple.com/documentation/foundationmodels/dynamicgenerationschema/property/init(name:description:schema:isoptional:))).
- `GenerationSchema.init(root:dependencies:)` throws on naming conflicts or undefined references ([docs](https://developer.apple.com/documentation/foundationmodels/generationschema/init(root:dependencies:))).
- `respond(to:schema:includeSchemaInPrompt:options:)` returns `LanguageModelSession.Response<GeneratedContent>`. Leave `includeSchemaInPrompt` at its default `true` unless the model has already seen exhaustive examples in this session ([docs](https://developer.apple.com/documentation/foundationmodels/languagemodelsession/respond(to:schema:includeschemainprompt:options:))).
- Read properties with `GeneratedContent.value(_:forProperty:)` ([docs](https://developer.apple.com/documentation/foundationmodels/generatedcontent)).

For a **batch**, use a dynamic array schema (`init(arrayOf:minimumElements:maximumElements:)`) of the same `Categorization` object, plus a stable transaction index or id in each element, and set `maximumElements` to the batch size. Keep batches small (see context window). After parsing, **drop any tag that is not in the provided list** (defense in depth; guided generation should already prevent this) and treat `"none"` as "leave uncategorized."

A compile-time `@Generable` wrapper may still be used for the confidence field or a batch row *if* the tag itself is produced by the dynamic schema. Do not pretend a static enum can list the user's tags.

---

## Context-window limits and batching

From [Managing the context window](https://developer.apple.com/documentation/foundationmodels/managing-the-context-window):

- Apple’s on-device foundation model has a context window of **4096 tokens per session** (a token is typically 3–4 characters in English). This is the documented default; **always read `model.contextSize` at runtime** — "Context window size can vary, even within the same model variant and version" ([Detecting available…](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models)).
- Everything in the session counts: instructions, prompts, tool definitions and I/O, **generable type schemas**, and all model responses. Reusing a session accumulates history.
- After the limit, the session throws. In **iOS 27** catch `LanguageModelError.contextSizeExceeded`. (The iOS 26 name `LanguageModelSession.GenerationError.exceededContextWindowSize` is deprecated.) Recover by starting a **new session** (optionally seeded with a condensed transcript of the first and last entries). We do not need multi-turn conversation here: **prefer a fresh session per batch**, or reuse only while `session.usage` / `tokenCount` show comfortable headroom, then rotate.
- Strategies we follow: short instructions, small schemas, no tool calling (we already have the tag list), small batches, `tokenCount(for:)` to size a batch before sending. A conservative starting batch is on the order of **8–15 transactions**, adjusted downward if the tag list is long. If a batch fails with `contextSizeExceeded`, split it and retry on a new session.
- Use the Foundation Models instrument in Xcode when iterating on prompts (optional for this milestone; not required in CI).

---

## Rate limits, timeouts, refusals, guardrails, background

iOS 27 `LanguageModelError` ([docs](https://developer.apple.com/documentation/foundationmodels/languagemodelerror)), `@nonexhaustive` — switch with `@unknown default`:

| Case | Meaning | What we do |
|---|---|---|
| `contextSizeExceeded` | Transcript exceeded `contextSize`. | New session, smaller batch, retry once. |
| `rateLimited` | "This failure can happen if you make too many requests in a short window. You can recover by spacing your requests or reducing system load." `RateLimited.resetDate` is when a retry is likely to succeed. | Pause until `resetDate` (or a short backoff if it is nil), then continue. Do not spin. If we still can't finish, stop and leave the rest uncategorized; the user can tap Recategorize later. |
| `refusal` | The model refused to answer. | Skip that batch/item; leave uncategorized. |
| `timeout` | The request timed out. | Retry once on a new session; then skip. |
| `guardrailViolation` | Safety guardrails triggered on the prompt or the output. | Skip that item (a raw bank description can occasionally trip this). Do not surface the raw violation to the UI. |
| `unsupportedCapability` / `unsupportedTranscriptContent` / `unsupportedGenerationGuide` / `unsupportedLanguageOrLocale` | Feature / content / guide / language not supported. | Skip; leave uncategorized. Log for debugging. |
| `SystemLanguageModel.Error.assetsUnavailable` | Required model assets aren't available (thermal, background, not downloaded mid-request). | Skip quietly; Settings already explains unreadiness if `availability` is not `.available`. |

`prewarm` and `respond` may be delayed or fail when the app is in the **background** or the system is under load. A `BGAppRefreshTask` sync should still run the **memory** step (no model needed). The AI step may run if `isAvailable`, but must fail soft: never keep the background task alive trying to force inference, and never fail the sync because the model was busy.

There is no published numeric "N requests per minute" for `SystemLanguageModel` — only the `rateLimited` error with an optional `resetDate`. We serialize work (one session `respond` at a time) and honor that error. We do not invent a tighter client-side quota.

---

## How this maps onto AnyFinance

1. **`TransactionCategorizer` protocol** — pure input/output, `Sendable`. The Foundation Models implementation is one conformer; tests inject a mock. Input: cleaned merchant name, raw description, signed amount, account type, the user's tag list (id + name). Output: one tag from that list, or "none", plus a confidence. No network.
2. **Merchant-name normalizer** — a matching key, separate from the existing display `MerchantNameCleaner`. Strip processor prefixes (`SQ *`, `TST*`, `SP *`, `POS`, `PAYPAL *`, etc.), store numbers, trailing city/state and ZIP, collapse whitespace, case-fold. Used as the memory key and as extra signal in the AI prompt. Display names stay as `MerchantNameCleaner` produces them (or the user's edit).
3. **Merchant memory** — SwiftData `MerchantMemoryRecord`: normalized name → `categoryID`, updated when the user **changes** a tag. Applied to that merchant's other **uncategorized** transactions (and to future ones). Memory **always wins over the AI**. Memory does **not** overwrite a tag the user set by hand (`categoryIsUserSet` / a `.manual` source). Existing `RuleEngine` rules still run at sync-apply time, as today; memory then fills what's left; AI fills what's still left. If memory and a previous AI suggestion disagree, memory overwrites the suggestion.
4. **Assignment source** on each transaction (new field with a default, lightweight SwiftData migration): `manual`, `memory`, `suggestion` (AI), `rule`, `provider` (e.g. Plaid's mapped category), or none. AI tags apply immediately and look the same as other tags. There is no review state or confirmation workflow. Changing tags updates memory and marks the source manual. Plaid / rule tags are not "suggested" and are left alone (they already have a category).
5. **Pipeline** after every successful SimpleFIN or Plaid sync (and on "Recategorize uncategorized"): memory first, then AI for the remainder, only if the Settings toggle is on and the model is `.available`. Never overwrite manual tags. A one-time backfill of existing uncategorized rows runs with visible progress (a Settings / chrome progress state is enough; do not block the whole UI). Record that backfill has been offered/run so it doesn't restart every launch; the button can run it again for whatever is still uncategorized.
6. **UI** — tapping a tag in any transaction row or detail opens the flat multi-select tag picker. There is no review queue, suggested marker, confirmation action, or separate Change button. The picker has no search or groups. Applying it updates merchant memory.
7. **Settings** — toggle "AI categorization" (on by default, `UserDefaults`). "Recategorize uncategorized" button. A small note when the model is unavailable, naming the reason (device not eligible, model downloading, Apple Intelligence, or a generic fallback). Mention that everything runs on this device.
8. **Demo mode** — seed some transactions with `.suggestion` tags so the marker and confirm are visible without the model. Demo does not call Foundation Models.
9. **Tests** — mock categorizer only. Cover pipeline order, memory precedence, never-overwrite-manual, normalizer cases, fallback when the categorizer is unavailable / throws, and backfill. Hermetic, Swift Testing, no network.

### Prompts

Keep instructions short (they cost tokens on every batch). Version the prompt string in one place so it can be revised when the on-device model changes (iOS 26.0–26.3 / 26.4 / 27.0; see [Updating prompts…](https://developer.apple.com/documentation/foundationmodels/updating-prompts-for-new-model-versions)). We ship targeting 27.2, so a single 27.x prompt is enough; still keep it in one constant or a small catalog.

Do not send account numbers, full account names beyond type (checking / credit card / …), or anything that isn't needed to categorize.

---

## What we are not doing in this milestone

- No Private Cloud Compute, no third-party server LLM, no network for this feature.
- No built-in "famous merchant" seed list (that was a later idea in the earlier stack; memory + AI are the scope here).
- No rule-editing UI (rules already exist at the data layer and still apply).
- No budgets, investments, cash flow, or recurring screens.
- No relying on `.contentTagging` to invent finance categories.

---

## Implementation (milestone 3)

Code lives in `ios/AnyFinance/Services/Categorization/` unless noted. Only `FoundationModelsCategorizer.swift` imports FoundationModels.

| Piece | File |
|---|---|
| `TransactionCategorizer` protocol, request / result types, `UnavailableCategorizer`, `ModelAvailability` (Settings wording) | `TransactionCategorizer.swift` |
| Foundation Models conformer (actor): availability, runtime `DynamicGenerationSchema`, fresh session per batch, `LanguageModelError` handling, prewarm, serialized `respond` | `FoundationModelsCategorizer.swift` |
| Versioned instructions, prompt builder, context-window batching, response parser (pure, tested) | `CategorizationPrompt.swift` |
| Matching key (`SQ *`, store numbers, city / state ...). Separate from the display `MerchantNameCleaner` | `MerchantNameNormalizer.swift` |
| `CategorySource` and `CategoryPolicy` (who may overwrite whom) | `Models/CategorySource.swift` |
| Orchestration: memory, then AI, chunked with progress | `CategorizationPipeline.swift` |
| Observable state + entry points (after sync, backfill, Recategorize) | `CategorizationController.swift` |
| Toggle and backfill flag (`UserDefaults`) | `CategorizationPreferences.swift` |
| `MerchantMemoryRecord`; `TransactionRecord.categorySourceRaw` | `Data/Persistence/CategorizationRecords.swift`, `Records.swift` |
| Memory learning, `setCategory`, pipeline reads / writes | `Data/Persistence/FinanceDataStore+Categorization.swift` |
| In-memory twin of the learning step for `FinanceStore` (demo, previews) | `MerchantLearning.swift` |
| Multi-select tag picker (`TagPickerModel`), suggested marker, Confirm | `Features/Transactions/TagPickerSheet.swift`, `TagPickerModel.swift`, `TransactionDetailView`, `TransactionRow`, `TagPill` |
| Tests (mock categorizer only) | `AnyFinanceTests/CategorizationTests.swift`, `CategorizationPipelineTests.swift` |

Decisions worth knowing:

- **Authority:** manual > memory > provider / rule > AI suggestion. Memory fills uncategorized rows, replaces suggestions, and re-tags rows memory itself filled earlier (so changing your mind about a merchant is not half-applied). It never touches manual, provider or rule tags. The data store re-checks `CategoryPolicy` when it writes, so a slow AI run cannot overwrite a tag the user set meanwhile.
- **Pipeline:** one model request per distinct normalized merchant, fanned out to every uncategorized row of that merchant; results under confidence 0.3 are ignored. AI suggestions are never re-requested (only rows with no category are asked), but rows the model answered "none" for are asked again on the next run.
- **Choosing "Uncategorized"** locks the row (manual, no tag) and forgets the merchant's memory.
- **Batching** uses a character-based token estimate and `model.contextSize`, not `tokenCount(for:)`, and relies on `contextSizeExceeded` -> split for the rest. Switching to `tokenCount(for:)` is a possible refinement once it can be compiled and measured on a device.
- These APIs compile against iOS 27.2: `LanguageModelError.rateLimited.resetDate`, `SystemLanguageModel.contextSize`, and dynamic integer range guides.

## Milestone 4: tag sets

A transaction now has a SET of tags (`TransactionTagRecord`, one row per tag with its own source), so memory and the model deal in sets:

- **Memory is a tag set.** `MerchantMemoryRecord.tagIDs` is the ordered set the user last chose for a merchant (milestone 3 rows, with only `categoryID`, read as a one-tag set). Applying the picker upserts the set and applies it to the merchant's other transactions that memory may change.
- **The model returns one to three suggested tags, or none.** The runtime schema is `{ results: [ { index, tags: [anyOf the user's tag names] (0...3), confidence } ] }`; an empty array means "none fits" (there is no "none" choice to pick by mistake). Every returned tag is a `.suggestion`; confidence is per set. Still `SystemLanguageModel.default`, on device, no Private Cloud Compute. Dynamic array schemas and reading `[String]` from `GeneratedContent` were verified against the real framework.
- **Manual is never touched.** Automation may not add to, remove from or replace a set that has any manual tag, or one the user locked (an explicit empty "No tags" is a lock). The model only fills transactions with no tags at all; memory may additionally replace a set that is purely suggested (or purely remembered). `CategoryPolicy` takes "has tags" and the whole set's source.
- Applying a tag selection makes its tags manual and teaches memory. Choosing "No tags" locks the row and forgets the merchant.
- Deleting a tag removes it from every transaction, memory set and name rule; a set left empty is unlocked (the user did not choose "No tags").


## November 13: schema failure and retry fix

The nested `TagName` and `Categorization` types are embedded in the root schema. Listing them again in
`GenerationSchema(root:dependencies:)` throws `SchemaError.duplicateType` before inference. Dependencies are only
needed for separately referenced types; our inline schema now passes an empty dependency array. Regression tests
construct the actual app schema for several batch sizes and a single allowed tag, without invoking the model.
A separate local host-model probe with a fictional coffee purchase produced the allowed `Dining` tag.

A subsequent manual probe on the iOS 27.2 Duo simulator used the real app categorizer and pipeline with two
fictional purchases in an isolated in-memory store. `availability` reported available, but generation failed with
Apple runtime messages `InferenceError::operationNotAllowed::Simulator is not supported` and missing Model Catalog
assets. No tags were applied. This runtime cannot be validated by the availability check alone. Generic generation
failures in simulator builds now direct testing to a compatible iPhone; normal device builds retain retry guidance.
The temporary inference probe was removed after verification so the checked-in tests remain hermetic.

`CategorizationBatchOutcome` carries valid results and an optional safe `CategorizationIssue`. Pipeline/controller
preserve successful suggestions and report failed or partial runs in Settings without exposing prompts or raw
transaction text. Failed runs no longer appear as “No new tags found” and do not complete backfill. The backfill flag
is versioned to `.v2` so installations mistakenly marked complete by the old schema get another attempt; only
eligible untagged rows are considered, and manual tags remain protected. Demo mode explicitly reports that AI is
disabled; actual phone inference still requires running normally with an available on-device model.
