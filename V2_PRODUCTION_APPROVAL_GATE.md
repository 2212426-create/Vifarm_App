# V2 Controlled Production Approval Gate (VF-V2-009-R1 — WP6)

> **Target Firebase Project:** `mytiktokclone-f9789` (Spark Plan)
> **Release Candidate Branch / Commit:** `rc/copyright-v2-release` @ `7ef66ff` (`f912c96` Copyright V2 + `7ef66ff` Gradle 9.3.1/AGP 9.1.1 restore)
> **Target Worker Processing Mode:** **`V2_SHADOW`** (default safe mode; V1 continues deciding all business statuses; V2 writes isolated versioned evidence only; ZERO Auto-Hold from V2 similarity)
> **Current State:** **WAITING FOR EXPLICIT USER APPROVAL — ZERO PRODUCTION DEPLOY OR PRODUCTION WRITES PERFORMED**

---

## 1. Exact Firestore Rules Diff to Deploy

- **Verified Live Base Ruleset:** `projects/mytiktokclone-f9789/rulesets/80fef021-3324-4059-ae3d-5fa910467960` (`updateTime: 2026-12-14T03:10:03.998099Z`, `1,217` lines, LF SHA-256 `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`)
- **Drift Check (`vf_v2_009_r1_20261218T162634Z`):** **`CHANGED_SINCE_PHASE1 = False`** (0 changes since Phase 1).
- **Proposed Rules File:** `logs/vf_v2_009_r1/proposed_production_firestore_r1.rules` (`1,246` lines, LF SHA-256 `632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4`) — identical to `rc/copyright-v2-release:firebase/firestore.rules`.
- **Exact Diff (`logs/vf_v2_009_r1/production_rules_r1_narrowed.diff`):** Adds **ONLY 29 lines** after `video_fingerprints/{id}` (line 1113), preserving **100%** (1,217/1,217 lines) of live production rules:
  1. `match /copyright_evidence_v2/{evidenceId}` — `allow read: if isAdminOrModerator(); allow write: if false;`
  2. `match /system_config/copyright_worker` — `allow read: if isAdminOrModerator();` `create`/`update` strictly `isAdmin()`, key allowlist `['processingMode', 'updatedBy', 'updatedByUid', 'updatedAtMs']`, mode allowlist `['V1_ONLY', 'V2_SHADOW', 'V2_ASSISTED_REVIEW']`, `updatedByUid == request.auth.uid`, `updatedAtMs is int`, `delete: if false;`
  3. `match /system_config/copyright_worker_status` — `allow read: if isAdminOrModerator(); allow write: if false;` (protects Worker heartbeat/status)

### Pre-Deploy Safety Check Command (Fail-Closed Drift Guard)
Before running deploy, re-verify live Ruleset ID is still `80fef021-3324-4059-ae3d-5fa910467960` and LF SHA-256 is `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`. **Abort immediately if base rules changed.**

---

## 2. Rollback Artifacts & Instant Rollback Procedures

### A. Firestore Rules Rollback Artifact
- **Exact Backup File:** `logs/vf_v2_009_r1/live_production_firestore_backup_vf_v2_009_r1_20261218T162634Z.rules`
- **Backup LF SHA-256:** `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6` (`1,217` lines)
- **Rollback Command (Instant Restore via Firebase Rules API or CLI):**
  ```powershell
  # Restore exact prior ruleset release 80fef021 without even re-uploading source:
  # PATCH https://firebaserules.googleapis.com/v1/projects/mytiktokclone-f9789/releases/cloud.firestore
  # body: { "release": { "name": "projects/mytiktokclone-f9789/releases/cloud.firestore", "rulesetName": "projects/mytiktokclone-f9789/rulesets/80fef021-3324-4059-ae3d-5fa910467960" } }
  ```

### B. Zero-Code Worker Processing Mode Rollback (`V2_SHADOW` -> `V1_ONLY`)
- **Firestore Live Override (effective on next job, no worker restart needed):**
  Set `system_config/copyright_worker.processingMode = "V1_ONLY"` via Admin Web dropdown (or Admin SDK).
- **CLI / Environment Fallback:**
  Restart Worker with `--mode V1_ONLY` or `$env:VF_COPYRIGHT_MODE = "V1_ONLY"`.

---

## 3. Pre-Deploy Security Test Verification Evidence

- **Full Proposed Production Ruleset (`1,246` lines):** **`42/42 PASS, 0 FAIL`** (`V2_PRODUCTION_SECURITY_RESULTS.csv`, `run_id = vf_v2_009_r1_20261218T163135Z`).
- **Legacy + Storage Ruleset (`test_security_rules.py`):** **`53/53 PASS, 0 FAIL`** (`FIREBASE_SECURITY_RESULTS.csv`, `run_id = vf_v2_009_20261218T161222Z`).
- **WP4 Protected Source Coverage Unit Tests:** **`2/2 PASS, 0 FAIL`** (`test_protected_source_coverage.py`).
- **Worker & Research Unit Tests:** **`9/9` worker contracts + `13/13` local matching + `6/6` benchmark integrity — ALL PASS**.
- **Admin Web TypeScript & Production Bundle:** **`npm run lint` (0 errors) + `npm run build` (PASS)**.

---

## 4. Controlled Production Smoke Test Plan (WP7 — Executes ONLY After Approval)

### A. Worker Mode & Safety Invariants
- **Processing Mode:** `V2_SHADOW` (strictly locked during smoke test; never `V2_ASSISTED_REVIEW` unless separately approved).
- **Non-Interference Guarantee:**
  - NEVER modify, approve, reject, or delete ANY existing user video (`videos` count = 23 currently) or existing `protected_sources` (3 currently).
  - NEVER trigger Auto-Hold on pHash or DINOv2 similarity — ONLY Exact SHA-256 against our isolated smoke test protected source.
  - Every smoke test document uses strict prefix **`vf_v2_009_r1_smoke_`** for unambiguous isolation and clean teardown.

### B. Dedicated Test Accounts (Authorized QA Accounts Only)
| Role | Test Account Identifier | Scope |
|---|---|---|
| Owner / Source Creator (`QA_OWNER`) | Dedicated Firebase Auth test UID (provided/approved by user) | Uploads protected original source & tests same-owner re-upload |
| Second Uploader (`QA_UPLOADER_B`) | Dedicated Firebase Auth test UID (non-admin `role: "user"`) | Uploads smoke test variants (`new`, `exact`, `short_insert`, `multi_source`, `hard_neg`, `appeal`, `replace`), tests unauthorized read/write denials |
| Admin Reviewer (`QA_ADMIN`) | Authorized Admin account (`role: "admin"`) | Signs in to live Admin Web (NO `?demo=1`), inspects real Firestore `copyright_evidence_v2`, verifies Inspector playback/seek, tests `V1_ONLY` rollback |

### C. Isolated Test Document Manifest (All Prefixed `vf_v2_009_r1_smoke_`)
| Smoke Case ID | Isolated Video Doc ID | Analysis Request ID | Evidence V2 Doc ID | Media Input | Expected Outcome (`V2_SHADOW`) |
|---|---|---|---|---|---|
| `SMK-01` | `vf_v2_009_r1_smoke_src_orig` | `..._v1` | `...` | Clean short agriculture MP4 (<=20s) uploaded to Cloudinary | Protected source `indexed` (`protectedInMatcher=true`) |
| `SMK-02` | `vf_v2_009_r1_smoke_new` | `..._v1` | `...` | Unrelated agriculture MP4 | V1 `no_match`, V2 `no_match`, stays `pending_review` |
| `SMK-03` | `vf_v2_009_r1_smoke_exact` | `..._v1` | `...` | Byte-exact copy of `SMK-01` by `QA_UPLOADER_B` | V1 Auto-Hold -> `copyright_restricted`; V2 exact evidence recorded |
| `SMK-04` | `vf_v2_009_r1_smoke_same_owner` | `..._v1` | `...` | Byte-exact copy of `SMK-01` by `QA_OWNER` | NO Auto-Hold (same-owner exemption preserved) |
| `SMK-05` | `vf_v2_009_r1_smoke_ins3s` | `..._v1` | `...` | Real 3s focal insert from Gallery/SMK-01 | V1 misses; V2 records localized segment in `copyright_evidence_v2`; **NO Auto-Hold** (`pending_review`) |
| `SMK-06` | `vf_v2_009_r1_smoke_multi` | `..._v1` | `...` | Real 2-source compilation | V2 records multi-source segments; **NO Auto-Hold** |
| `SMK-07` | `vf_v2_009_r1_smoke_hardneg` | `..._v1` | `...` | Hard Negative agriculture video | **NO Auto-Hold**, `no_match` or candidate-only |
| `SMK-08` | `vf_v2_009_r1_smoke_exact` (Appeal) | N/A | N/A | Appeal doc `vf_v2_009_r1_smoke_appeal_1` | Creator submits appeal -> Admin resolves -> immutable audit log |
| `SMK-09` | `vf_v2_009_r1_smoke_exact` (Replace v2) | `..._v2` | `...` | Clean replacement video (`assetVersion: 2`) | Stale v1 evidence never overwrites v2; resets to `pending_review` |
| `SMK-10` | `vf_v2_009_r1_smoke_rollback` | `..._v1` | None | Switch `system_config/copyright_worker.processingMode = "V1_ONLY"` | Next job runs V1 only (0 V2 evidence written); restore `V2_SHADOW` |
| `SMK-11` | `QA_UPLOADER_B` unauthorized probe | N/A | `copyright_evidence_v2/...` | Direct REST GET/PATCH by non-admin | HTTP 403 Permission Denied on live production Rules |
| `SMK-12` | Admin Web Inspector (Live Firebase) | N/A | `copyright_evidence_v2/...` | Live Admin Web (NO `?demo=1`) | Dual timeline, side-by-side playback & timestamp seek verified with screenshots |

### D. Post-Smoke Cleanup Plan
1. Remove all synthetic documents matching prefix `vf_v2_009_r1_smoke_` from: `videos`, `analysis_requests`, `analysis_jobs`, `analysis_results`, `copyright_evidence_v2`, `copyright_moderation_queue`, `protected_sources`, `copyright_appeals`, `video_fingerprints` (leaving `moderation_audit_logs` archived or cleaned via Admin SDK per user preference).
2. Keep `system_config/copyright_worker.processingMode = "V2_SHADOW"` (or `"V1_ONLY"` per user instruction).
3. Verify post-cleanup counts of existing user `videos` (23) and existing `protected_sources` (3) match pre-smoke snapshot 100%.

---

## 5. Sign-Off Checklist Required From User Before Executing WP7

- [ ] **Approve deploying** `proposed_production_firestore_r1.rules` (+29 narrowed lines onto live Ruleset `80fef021`) to `mytiktokclone-f9789`.
- [ ] **Approve executing** isolated WP7 Production Smoke Test (`V2_SHADOW`, prefix `vf_v2_009_r1_smoke_`) and specify whether to clean up smoke test docs afterward.
- [ ] **Confirm Admin Web login** for WP7 live Inspector verification (no `?demo=1`).
- [ ] **Confirm WP8 Device Policy:** Connect physical Android phone via ADB (currently only LDPlayer emulator `emulator-5554` is attached, 0 physical phones), or keep `DEVICE_TEST_PENDING`.
