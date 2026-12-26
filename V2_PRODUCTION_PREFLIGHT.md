# V2 Production Preflight & Firestore Rules Diff (VF-V2-009 — WP1 & WP5)

> **Target Firebase Project:** `mytiktokclone-f9789` (Spark Plan)
> **Integration Branch:** `feat/copyright-v2-integration` (`HEAD = d46fc9f` + VF-V2-009 verification fixes)
> **Live Deployment Status:** **NOT YET DEPLOYED — AWAITING EXPLICIT USER REVIEW & APPROVAL**

---

## 1. Git & Release Preflight (WP1)

| Check Item | Verified State | Evidence / Detail |
|---|---|---|
| Local Branch & HEAD | `feat/copyright-v2-integration` (`d46fc9f`) | 1 commit ahead of `24df311` (34 files, Copyright V2 only) |
| **PR #26 Status (GitHub API)** | **`CLOSED` & `MERGED`** (`2026-12-05T05:01:59Z`) | Merged `feat/copyright-firebase-integration` (`24df311`) -> `master` (`08de1fc`) |
| `origin/master` Current HEAD | `261cc37` | Includes PR #26 (V1 Copyright), PR #27 (`feat/agri-recsys`), PR #28 & #29 (`Trug-Kin/fix/vifarm-mobile-integration`) |
| Non-Destructive Conflict Check (`git merge-tree origin/master HEAD`) | **1 conflict ONLY:** `firebase/firestore.rules` | ZERO conflicts in `services/video-fingerprint/`, `apps/admin-web/`, `apps/mobile-flutter/` |
| RecSys Separation | **0 RecSys files modified** | `services/recsys/` untouched on `feat/copyright-v2-integration` |
| Student Practice Separation | **0 student files modified** | `research/vf_v2_practice/` untouched |
| Uncommitted User Working Tree | **Preserved untouched** | `video_repository.dart` (+2 `isPublic` filters) + 3 Flutter desktop generated plugin registrants |
| Secrets / Weights Hygiene | **Clean** | Zero private keys, zero `.pth` weights, zero credentials staged in Git |

> [!WARNING]
> **CRITICAL DISCOVERY — Live Production Rules Divergence (`2026-12-14`):**
> Fetching the live deployed Firestore Rules from `mytiktokclone-f9789` revealed Ruleset `80fef021-3324-4059-ae3d-5fa910467960` (**1,217 lines**, updated `2026-12-14T03:10:03Z`). This live ruleset is **newer than BOTH `feat/copyright-v2-integration` (540 lines) AND `origin/master`!**
> **DO NOT** run a blind `firebase deploy --only firestore:rules` from the 540-line `firebase/firestore.rules` on this branch — doing so would overwrite teammate production rules (`upload_drafts`, `addresses`, `store_verifications`, `commerce_audit`, `username_keys`, `social_events`, `video_view_events`, etc.)!
> Instead, we prepared a **10-line minimal additive patch** directly on top of the live 1,217-line ruleset (`logs/vf_v2_009/proposed_production_firestore.rules`).

---

## 2. Firebase Production Readiness Checklist (WP5)

| Component | Status | Verified Evidence (`2026-12-18`) |
|---|---|---|
| **Google ADC / Credentials** | **PASS** | `credentialMode: "adc"`, project `mytiktokclone-f9789` reachable |
| **DINOv2 ViT-S/14 Weights** | **PASS** | `D:\ViFarm-Research\vf-data-006\models\checkpoints\dinov2_vits14_pretrain.pth` (`88,283,115` bytes, SHA-256 `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9`) |
| **Static Gallery Index** | **PASS** | `galleryIndexVersion: "vf-gallery-v1.0-521bfa20896f"`, `galleryCount: 100` |
| **Frozen V2 Config & Hash** | **PASS** | `vf-hybrid-local-v2.0-frozen-rc1`, `configHash: 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90` |
| **Dynamic `protected_sources` Sync** | **PASS (after P0 bugfix!)** | **P0 BUG CAUGHT & FIXED:** 2 of 3 live `protected_sources` (`1796719243583` = `72.40s`, `1796726846775` = `135.23s`) exceed the 60s extraction cap, previously crashing worker startup! Added per-source fault isolation in `firebase_adapter.py:497-519` + `read_only_doctor = True` in `video_fingerprint_worker.py:169`. `firebase-doctor --mode V2_SHADOW` now succeeds (`ok: true`, `dynamicProtectedCount: 1`, 2 oversized sources logged & skipped cleanly without mutating Firestore). |
| **Live Firestore Schema Inventory (Read-Only)** | **VERIFIED** | `videos: 23` (11 approved+public+active, 9 legacy approved missing `isPublic`/`status`, 2 pending, 1 rejected), `protected_sources: 3`, `video_fingerprints: 1`, `analysis_requests: 5` (4 requested, 1 completed), `analysis_jobs: 1`, `analysis_results: 1`, `copyright_moderation_queue: 20`, `copyright_appeals: 0`, `moderation_audit_logs: 4`, `copyright_evidence_v2: 0`, `system_config: 0`, `worker_heartbeats: 0` |
| **Live Production Firestore Rules** | **ACTION REQUIRED (APPROVAL)** | Missing ONLY `copyright_evidence_v2/{evidenceId}` and `system_config/{docId}` (see exact diff below) |
| **Media Privacy Audit (WP3)** | **DISCLOSED LIMITATION** | Firestore REST unauthenticated GET returns **HTTP 403** on live `pending_review` & `rejected` docs (isolated). However, direct unauthenticated HTTP GET to raw Cloudinary URLs returns **HTTP 206** (`MEDIA_URL_EXPOSED_IF_KNOWN`) because Spark uses unsigned public Cloudinary delivery (`mediaAccessMode: "legacy_public"`). See `V2_MEDIA_PRIVACY_RESULTS.csv` and Section 4 below. |

---

## 3. Exact Minimal Additive Production Firestore Rules Diff (Pending Approval)

Base: Live production Ruleset `80fef021-3324-4059-ae3d-5fa910467960` (`logs/vf_v2_009/live_production_firestore.rules`, SHA-256 `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`)
Proposed: `logs/vf_v2_009/proposed_production_firestore.rules` (SHA-256 `faceadb6854d0d45518372f7bb1aadbbf11c542708f331c470ca8e7537a2c12b`)

```diff
--- live_production_firestore.rules (ruleset 80fef021, 2026-12-14)
+++ proposed_production_firestore.rules (+Copyright V2 minimal additive rules)
@@ -1111,6 +1111,16 @@
       allow read: if isAdminOrModerator() || (isSignedIn() && resource.data.get('authorId', '') == request.auth.uid);
       allow write: if false;
     }
+    // Copyright V2 versioned evidence (Admin/Moderator read-only; Worker writes via Admin SDK)
+    match /copyright_evidence_v2/{evidenceId} {
+      allow read: if isAdminOrModerator();
+      allow write: if false;
+    }
+    // Copyright Worker live mode & status config (Admin rollback control)
+    match /system_config/{docId} {
+      allow read: if isAdminOrModerator();
+      allow write: if isAdmin();
+    }
 
     // 21. Copyright Appeals & Immutable Moderation Audit Logs (WP3/WP4)
     match /copyright_appeals/{appealId} {
```

**Why this diff is safe:**
- Preserves **100%** (1,217/1,217 lines) of currently live production rules — zero changes to `users`, `videos`, `stores`, `orders`, `social_events`, `analysis_requests`, `copyright_appeals`, etc.
- Strictly restricts `copyright_evidence_v2` to `isAdminOrModerator()` read-only (`write: if false`, Worker writes exclusively via IAM Admin SDK).
- Strictly restricts `system_config` writes (`V1_ONLY` / `V2_SHADOW` / `V2_ASSISTED_REVIEW` mode rollback) to `isAdmin()` only.

---

## 4. Media Privacy Limitation & Recommended Remediation (WP3)

Direct unauthenticated HTTP probes (`V2_MEDIA_PRIVACY_RESULTS.csv`, `run_id = vf_v2_009_20261218T160805Z`) confirmed:
- **Firestore Metadata Layer (PROTECTED):** Unauthenticated requests to `videos/{id}` for `pending_review` (`1796133218763`) and `rejected` (`vid_1796440188038_3645`) return **HTTP 403**.
- **Cloudinary Media Layer (EXPOSED IF URL KNOWN):** Direct unauthenticated `GET` (with `Range: bytes=0-1023`) to the `res.cloudinary.com/dbxinpidm/...` URLs of `pending_review` and `rejected` videos returns **HTTP 206 (`video/mp4`, `image/jpeg`)**.

**Recommended Remediation (No bulk mutation performed in this task):**
1. **Option A (Cloudinary Authenticated Delivery):** Switch uploads to signed server-side upload with `type=authenticated` (or `access_mode=authenticated`) and mint short-lived signed URLs (TTL 5–15 min) via a lightweight trusted endpoint only for the owner / admin / approved viewers.
2. **Option B (Firebase Storage on Blaze Plan):** Enable `USE_FIREBASE_STORAGE=true`, upload pending videos exclusively to `videos/pending/{uid}/` (protected by `firebase/storage.rules` verified by `SEC-23`/`SEC-24`/`SEC-25`), and publish approved media to `videos/public/` only via Admin SDK.

---

## 5. Approval Gate Before WP5 Deploy, WP6 Production Smoke Test & WP7 Live Admin Inspector

Before proceeding to live production operations, explicit user approval is required for:
1. **Deploy the 10-line additive Firestore Rules diff above** to `mytiktokclone-f9789` (leaving all 1,217 existing lines intact).
2. **Run WP6 Controlled Production Smoke Test** in `V2_SHADOW` mode using **strictly isolated synthetic test document IDs** (`vf_v2_009_smoke_*`) and dedicated test accounts (zero modifications to existing user videos or `protected_sources`), then clean up or clearly archive test docs per preference.
3. **Run WP7 Admin Web Inspector** against live Firebase `mytiktokclone-f9789` (requires signing in as an Admin account in the browser pane).
4. **WP8 Real Android Device Test:** `adb devices` currently reports **0 connected devices**. Confirm if a physical Android phone will be connected for APK install & QA, or retain `DEVICE_TEST_PENDING`.
