## What changed

<!-- A short summary of the change. -->

## Why

<!-- The problem or motivation. Link an issue if there is one. -->

## Testing

<!-- What you ran locally (CI runs on manual dispatch only): unit tests, UI tests, devices or simulators.
     Add screenshots for UI changes, ideally at compact and regular width, using demo data. -->

## Checklist

- [ ] No secrets or personal data: no tokens, access URLs, API keys, `.env` files, real transactions, or personal signing settings (team ID, bundle ID, entitlements).
- [ ] Follows the monochrome design: design-system tokens and components only, color only on tags and the documented accents.
- [ ] No logic in views; new view-model logic has a hermetic unit test.
- [ ] Unit tests pass locally, and UI tests where navigation, layout or a covered flow changed.
- [ ] Works at compact and regular width (both shells) where the change affects UI.
- [ ] Stays local-only: no backend, analytics or telemetry.
- [ ] Docs updated where behaviour changed.
