# ViFarm application API v1

Firebase remains the database. This service performs authenticated privileged
commerce, membership, notifications, AI and analytics operations. Research code
in the two Python services is unchanged.

Production gate: `../../docs/VIFARM_OUTLINE_ACCEPTANCE.md`. Firebase Admin SDK
13.6.0 is now installed and represented in the lockfile. `npm test` passes 10/10.
The production adapter still needs a credentialed Admin SDK Emulator/integration
run and hosted smoke test before deployment; installation alone is not a live
Firebase acceptance result.

Use Node 22 or later. Copy `.env.example` to a private environment file outside
artifacts. Start with `node --env-file=<private-env-file> server.cjs`. Supply
GCLOUD_PROJECT, FIREBASE_DATABASE_URL, ALLOWED_ORIGINS and an approved hosting
identity using Application Default Credentials. End users use Firebase ID tokens;
no end-user ADC or old local project is needed. Keep the service behind HTTPS.
HOST defaults to loopback; set the host required by the approved runtime.

For demo testing set project `demo-vifarm-recovery` and all three Emulator host
variables (Firestore 127.0.0.1:8187, Auth 127.0.0.1:9097, RTDB 127.0.0.1:9007).
Use RTDB URL `http://127.0.0.1:9007/?ns=demo-vifarm-recovery-default-rtdb`.
Mixed emulator/production configuration is refused. Run from repository root:

```powershell
npm.cmd --prefix services/application-api test
firebase emulators:exec --project demo-vifarm-recovery --only auth,firestore,database "node services/application-api/test/emulator.cjs"
```

The current integration runner explicitly uses a privileged Firebase compat QA
adapter and Auth Emulator REST lookup. It tests real database transactions/Rules/HTTP;
it does not yet certify the Admin SDK
revocation, production indexes, external services or device UI performance.
Fixtures exist only inside the demo Emulators and are not survey participants.

All `/v1` requests require `Authorization: Bearer <Firebase ID token>`. The
server takes UID from the verified token, rechecks account state, and checks role
and ownership in each operation. JSON POST bodies must be objects. Responses
carry X-Request-ID; errors include a safe code and requestId. CORS is an explicit
allowlist. Error statuses include 401, 403, 409, 422, 429 and 503. Some invalid
identifiers return 400. Request logs exclude tokens and request bodies.

| Method/path | Contract |
|---|---|
| GET /health, /ready | Liveness; bounded Firestore + RTDB readiness |
| POST /v1/chat/session, /v1/chat/rooms | `{peerId}`; trusted two-account room/short lease, membership evidence required for legacy rooms |
| GET /v1/chat/rooms/:peerId/access | Authenticated pair preflight; reports the membership blocker without creating membership, issuing a lease or reading message bodies |
| GET /v1/orders/:orderId/processing | Buyer/Seller participant only; reports reservation/receipt compatibility without changing status or exposing other order IDs or private checkout contents |
| POST /v1/checkouts (alias /v1/checkout) | `{requestId,items:[{productId,variantId,quantity}],shippingMethods:{sellerUid:methodId},contactPhone,deliveryAddress}`; server computes price/stock/fees, atomically reserves and creates receipts |
| POST /v1/quotes/:quoteId/accept | Checkout request plus quote revision expected by service; quote price/expiry validated transactionally |
| POST /v1/orders/:id/actions (alias /status) | `{requestId,status}`; participant state machine, terminal protection, idempotency |
| POST /v1/ai/video-analysis | `{mimeType,data,description?}` inline base64 MP4/WebM/JPEG/PNG <=8MiB; or staff `{mode:"moderation_text",description}`. Response summary/category/hashtags/source/copyrightDecision. Never a copyright match decision |
| POST /v1/analytics/events | `{kind,videoId?,watchedMs?,documentId?,campaignId?}`; qualified views >=3 seconds, 15-min dedupe; source fact timestamps required |
| GET /v1/admin/session, /analytics | Active admin/moderator/viewer; aggregation counts + seven UTC daily records; missing telemetry remains null |
| GET /v1/admin/campaigns | Staff read, latest 50 records |
| POST /v1/admin/campaigns/:id | Admin only; `{name,status,startsAt,endsAt,regions,hashtags,weight}`; epoch ms, weight 0–100 |
| GET /v1/campaigns | Active and in-period, bounded 20 candidates |
| GET /v1/products/:id/related | Up to six approved category matches from 20 candidates, approved stores, same-region priority |
| GET /v1/search?q=...&after=... | Authenticated prefix product search, 20 records and document cursor; requires searchPrefixes migration |

`service.processEvents()` drains social, order and chat outboxes. Production
server polls every second, skips overlapping ticks, and retries failures on the
next tick. Deterministic notification IDs and create-if-absent transactions
preserve read ACKs across retries. Outbox payload recipients are derived from
canonical records. Monitor pending age and failures; this process is part of the
service runtime, not an optional manual step.

In-memory rate limits are per instance, not a distributed quota. Scale-out needs
an approved shared limiter/edge policy. No production hosting, cost, Gemini model
availability or quota has been certified here. GEMINI_API_KEY/GEMINI_MODEL are
server-only; missing configuration, quota and timeouts are errors, never an AI
success fallback.

Migration CLI is offline dry-run by default: `node migration.cjs <scoped.json>`.
See its usage before writing output; store input exports privately. Production
apply is locked. Review preimage hashes, ambiguous relationships and missing stock
with owners. Never fill fictitious provenance, stock or order receipts.

## Private store registration and review

Store registration now uses authenticated API transactions; clients do not write
approval decisions or private tax/document fields into publicly readable stores.

| Endpoint | Permission / purpose |
|---|---|
| POST /v1/stores/:id/documents | Owner, editable registration; PNG/JPEG/PDF, signature checked, maximum 5 MiB; stable requestId returns opaque documentId |
| GET /v1/stores/:id/documents/:documentId | Active owner or admin/moderator; authenticated JSON bytes, no public/signed URL |
| POST /v1/stores/:id/registration/draft | Owner; expectedVersion, documentIds, taxCode, representative; private draft only |
| GET /v1/stores/:id/registration | Owner/staff private metadata; staff additionally gets at most 50 review audit entries |
| POST /v1/stores/:id/registration | Owner; requestId, expectedVersion, profile, documentIds and private business fields; versioned submission |
| POST /v1/admin/stores/:id/review | Admin/moderator; requestId, expectedVersion, action, reason/internalNote; self-review denied |

Public store fields stay in `stores/{id}`. Private metadata, document references,
request receipts and review audits use `store_registration_private/{id}` and its
subcollections, denied to direct clients by the existing default Rules. The
review transaction also writes an `audit_logs` action. Private objects use
`store_verification/{uid}/{storeId}/...` in an explicitly configured bucket.
Cloudinary remains the public-media adapter. Legacy public verification fields
are neither copied nor deleted: those registrations require a reviewed
reconciliation and resubmission before the new review endpoint accepts them.

Set `VIFARM_STORE_DOCUMENT_BUCKET` only to an approved, existing private bucket.
There is no guessed bucket, provisioning or IAM/Rules change in startup.
Production document I/O first reads bucket metadata and requires explicit
`iamConfiguration.publicAccessPrevention=enforced`. On non-uniform buckets it
also requests private object ACLs. No Firebase download tokens are created.
The CLI also refuses a demo project with an explicit bucket unless the Storage
Emulator is configured at `127.0.0.1:9197`; configuring only the other three
emulators must never send demo private documents to a real storage endpoint.
Missing/unprotected storage fails closed with HTTP 503; ordinary health/readiness
does not certify this optional storage dependency. Text-only individual
registrations can be submitted without documents; business submissions require
selected private documents plus tax/representative information.

Retries use the same requestId and payload. Object creation uses generation-zero
preconditions, so a retry can recover an object written before a failed metadata
commit. Changed payloads or stale versions fail instead of silently overwriting.
If a registration changes during object upload, its private object can remain
unreferenced; retention/reconciliation is a separate trusted operation. This code
does not delete objects, run production cleanup or reset production events.

The runtime revision includes `store-registration.cjs`. Use the verified host
launcher to restart an older managed API before using the new routes; keep
production Outbox disabled. No production bucket or policy has been certified
or changed by the local tests.

Tests: `test/store-registration.test.cjs` covers transaction contracts, private
ACL/PAP guard, failures, recovery, idempotency, stale data and role revocation.
`test/store-registration-emulator.cjs` requires exact demo Auth/Firestore/RTDB/
Storage endpoints and exercises real SDK bytes, Rules, HTTP and review audits.
The Storage Emulator does not implement GCS IAM/PAP; that test injects only its
explicit local privacy boundary and does not certify production IAM/PAP. The
production factory retains the strict default guard.


Reviewed order compatibility: contract1 retains its existing trusted receipt policy.
Contract2 is supported only for the recognized reviewed legacy transaction shape:
original deterministic checkout receipt, matching Buyer/order/time, existing review
attestation, consistent reserved/released flags and exact frozen line/shipping totals.
The adapter reads and validates in the transition transaction; it does not write a
receipt, backfill receiptPath, change contractVersion or rewrite order snapshots.
Missing or contradictory evidence stays blocked with a precise preflight reason.
This does not approve legacy Chat membership or authorize production migration.
