# Business acceptance, phase 2 ? 2026-12-19

Status: IN PROGRESS. This is scoped QA acceptance, not acceptance of all F01?F33 or production rollout.

## Implemented changes and root causes

| Area | Root cause / change | Source boundary |
|---|---|---|
| Seller shipping | New configurations previously preselected methods and supplied invented pickup/coverage/preparation values. Start blank, require explicit terms, persist revision +1 and reject stale concurrent edits. | `ShippingConfiguration.validate`, `ShippingSettingsScreen` / `_ShippingFormState.save`, `DeliveryRepository.saveShipping` |
| Checkout | Buyer had no server preview before placing an order. Add authenticated `POST /v1/checkout/quote`, reuse canonical transaction validation, then explicit confirmation. Quote expires after 120 seconds and binds canonical terms. | `service.cjs: checkout / previewCheckout`, `server.cjs`; `OrderRepository.previewOrdersFromCart`, `CheckoutScreen._placeOrder` |
| Save | Actual Chrome/Emulator reproduction: Firestore permission-denied at saved_techniques Rules lines 305/308. Client wrote title/crop/growthStage although Rules allow only videoId/savedAt. | `SavedTechniquesRepository.toggleSaveTechnique`: reference-only transaction; local cache updated after commit |
| Admin branding | Sidebar label and raster logo still showed older branding. | Sidebar, new leaf SVG mark, HTML favicon |
| Admin environment identity | Moderation screen hardcoded production project name while using the demo Emulator. | Render the configured Firebase project and Emulator mode; no research parameters or algorithms changed |

The quote preview writes only `carts/{uid}/checkout_quotes/{id}`. It creates no order, receipt or stock reservation. Confirmation recomputes prices, stock, store and shipping, then checks quote expiry and canonical terms. Existing receipt idempotency is checked before quote expiry and before any reservation. Legacy API callers without a preview remain supported and still use server prices. No client Rule access to quote ledger was added.

## Verification layers

| Layer | Latest result | Evidence |
|---|---|---|
| Flutter full suite | 324 PASS, 6 SKIP | `apps/mobile-flutter/flutter-phase2-final.log` |
| Flutter analyzer | exit 0; 0 errors, 0 warnings, 186 infos (`--no-fatal-infos`) | `apps/mobile-flutter/analyze-phase2-final.log` |
| Flutter shipping/checkout focus | 25 PASS; Save contract tests 2 PASS, included in full suite | `shipping-phase2.log`, `saved-contract-phase2.log` |
| Backend unit/HTTP/outbox | 14/14 PASS, including new authenticated quote route regression | `.tooling/e2e-current/backend-phase2-final.log` |
| Production compatibility, local fixtures | 10/10 PASS; not a production write or live deployment assertion | `.tooling/e2e-current/compatibility-phase2-final.log` |
| CORS positive/negative | 2/2 PASS, exact stable origins; outsider port and unauthenticated calls denied | `.tooling/e2e-current/cors-phase2-final.log` |
| Launcher regressions | Both launcher suites PASS | `.tooling/e2e-current/*launcher-phase2-final.log` |
| Firebase Emulator integration | 21 scenarios PASS | `.tooling/e2e-current/emulator-phase2-final.log` |
| Admin | Typecheck and production/QA builds PASS; bundle-size warning remains | `.tooling/e2e-current/admin-*-phase2.log`, `admin-qa-build.log` |
| Chrome QA | See final browser result artifact; scoped UI + real repository integration | `.tooling/qa-business/browser-results.json` |
| Android | SDK found and toolchain validated; device test BLOCKED by actual adb permission failure | `.tooling/host-runtime/android-doctor.log`, `android-devices-explicit-sdk-phase2.log` |

No new performance comparison against a matched baseline is claimed.

## Chrome QA boundary and reproducibility

Runner: `scripts/qa_browser_acceptance.cjs`; host: `services/application-api/test/qa-browser-host.cjs`; test-only Flutter target: `test_driver/qa_browser_main.dart`. Production entrypoint stays `lib/main.dart`.

The host asserts demo project `demo-vifarm-recovery` and exact local Auth/Firestore/RTDB Emulator ports before initializing. It resets only that disposable demo namespace to isolate browser fixtures from deliberately broken integration-test media. Four synthetic identities are buyer, seller, outsider and admin. There are two independent buyer/seller Chrome contexts, plus isolated authorization contexts. Contexts are disposed afterwards; user tabs and host processes are left alone.

The browser keeps origins 8082/3000 and API URL 8081. Only requests in these disposable contexts are intercepted and sent to the verified demo-only API on an ephemeral loopback port. Emulator tokens never reach the real Windows-host API. Browser loopback permissions are granted only to these contexts and these origins. Production Firebase/Cloudinary requests are blocked. Firebase Auth may attempt an accounts:lookup during persisted-session bootstrap before its Emulator connection finishes; the exact blocked requests (including failed dependent preflights) are recorded separately, never ignored as general network errors. Firestore/RTDB listeners are not intercepted, avoiding cancelled-long-poll interception failures. Unexpected network failures fail acceptance.

Checkout shipping selection, quote request and confirmation use real browser mouse events on Flutter semantics controls. The exact successful request is replayed against the demo API to prove idempotency. Admin email login and navigation use the rendered React form/sidebar. Other business setup/actions invoke the real Flutter repositories through a test-only JS bridge and render selected screens. These actions are browser integration evidence, not a claim that every button was exercised manually.

The approved seller store is an explicit QA fixture. Product creation uses the real seller repository; a guarded test callback performs QA product approval. Store registration/document review is not proven by this fixture.

## Coverage and remaining gates

- Seller shipping saved/read back; product/cart/address, canonical quote and order creation; seller confirmed ? preparing ? shipping ? delivered; buyer completed; stock and receipt reconciliation.
- Price-changed/expired preview, insufficient stock, duplicate checkout, cancellation restock exactly once and outsider denial are covered by Emulator integration. Browser coverage is the delivery success path and exact-request replay.
- Like/Follow/Comment/Save use real SDKs and Rules; buyer state persists after reload and seller has no buyer bookmark. Two Save regressions prove reference payload and rejected-commit cache behavior. Full UI rapid-toggle/rollback and all Home/Profile counter combinations remain a separate acceptance gate.
- Direct/group messages, owner add/remove member, group video share, Inbox read and notification delivery/read ACK use real repositories and Emulator services. Notification actions include Follow/Comment/Like/Chat/Order; production Outbox stays OFF. Long-idle lease expiry and every group-management UI gesture are not claimed by this run.
- Admin regular-user denial must be HTTP 403, not any arbitrary exception. Admin login/dashboard and users/stores/products/video/reports are read-only UI smoke visits. Moderation decisions, appeals approval/rejection and all Admin edit actions still need dedicated UI scenarios.
- F14 store registration remains blocked at secure document intake: `submitStoreRegistration` explicitly refuses submission because private document infrastructure is not configured. The next implementation requires an authenticated private document contract and its Emulator tests; public Cloudinary URLs are not a substitute. This functionality remains in scope and is not accepted.
- F19 negotiated quotes have Emulator contract coverage, not the full two-account negotiation UI. Other report features retain explicit pending statuses in `FUNCTIONAL_SCOPE_33.md`.
- Android SDK is `C:/Users/kaito/AppData/Local/Android/Sdk`; adb is present. With this explicit process-local SDK configuration, device discovery exits 1: `Cannot mkdir \.android: Permission denied`. No global PATH change, SDK installation or user process termination was attempted.

## Host commands

The existing Windows-host backend was not replaced during demo QA. The new checkout preview endpoint needs a verified restart with current source. Run from the official Downloads workspace in a normal Windows terminal:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start_vifarm_host.ps1 -ApiPort 8081 -RestartApi -ApiOnly
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_vifarm.ps1 -Target chrome -ApiUrl http://127.0.0.1:8081
npm.cmd --prefix apps/admin-web run dev
```

If 8082 is still occupied, end the already-verified Downloads Flutter session with `q` in its own terminal before relaunching. The launcher intentionally refuses to adopt/kill an unknown listener. Do not add `-EnableOutbox`. These commands keep `main.dart`, Flutter 8082, API 8081 and Admin 3000.

For Android Emulator, use `run_vifarm.ps1 -Target android -DeviceId <verified-device-id> -ApiUrl http://10.0.2.2:8081` after device access is restored. A physical device requires the approved reachable host URL and matching exact network configuration; no localhost substitution or wildcard CORS is supplied.

## Production protections

No production data writes, migrations, Rules publication, IAM changes, event resets/replays, production Outbox activation or research changes occurred. Existing production inventory/manifest remains read-only. Source compatibility tests do not certify currently published Firebase Rules/indexes or repaired legacy records.
