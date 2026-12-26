# VF-V2-009-R2 — Controlled Production Smoke Test & Final QA Report

> **Project:** ViFarm App (`https://github.com/2212426-create/Vifarm_App`)
> **Firebase Project:** `mytiktokclone-f9789` (Spark Plan)
> **Release Candidate Branch:** `rc/copyright-v2-release` @ `9eac795d030fd25a033d84006f190a723df6c9bb` (pushed to `origin/rc/copyright-v2-release`; NOT merged to `master`)
> **Upstream Base (`origin/master`):** `261cc3749dccbd3cae0107672b51394cd0bc72ef`
> **Frozen Algorithm:** `vf-hybrid-local-v2.0-frozen-rc1` (`V2_CONFIG_HASH = 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90`)
> **Execution Authorization:** Explicit User Approval (`VF-V2-009-R2 — APPROVAL TO EXECUTE`)
> **QA Date (UTC):** `2026-12-18` (`2026-12-19` UTC+7)

---

## 1. Executive Summary

Following explicit user authorization (`APPROVAL TO EXECUTE`), work packages **WP1 through WP8** of **VF-V2-009-R2** were executed end-to-end against live Firebase production (`mytiktokclone-f9789`) under hard fail-closed Worker ID isolation (`WP2`), without modifying the frozen Copyright V2 algorithm, Auto-Hold policy, RecSys code, or any real user production data:

| Work Package | Scope | Status | Primary Evidence Artifact |
|---|---|---|---|
| **WP1** | Final Preflight (Git, Frozen Config, DINOv2 weights, APK SHA-256, Live Rules drift check, Pre-smoke 11-collection snapshot) | **PASS** | `V2_PRODUCTION_ISOLATION_REPORT.md`, `logs/vf_v2_009_r2/pre_smoke_snapshot_vf_v2_009_r2_20261218T165514Z.json` |
| **WP2** | Hard Fail-Closed Production Isolation Gate (`allowed_video_ids` across claim, reconcile, sync, commit, failure, heartbeat + read-only doctor) | **PASS (`4/4` unit + `0` live diff)** | `V2_PRODUCTION_ISOLATION_REPORT.md`, `services/video-fingerprint/tests/test_production_isolation.py` |
| **WP3** | Minimal `+29`-line Firestore Rules Deploy (`64d1c281`, byte-exact match, rollback `80fef021` preserved) | **PASS** | `V2_DEPLOYMENT_VERIFICATION.md`, `logs/vf_v2_009_r2/deploy_verification_vf_v2_009_r2_deploy_20261218T170311Z.json` |
| **WP4** | 13 Isolated Live Production Smoke Tests (`SMK-01..SMK-13`) in `V2_SHADOW` + `V1_ONLY` rollback | **PASS (`13/13`)** | `V2_PRODUCTION_SMOKE_RESULTS.csv`, `logs/vf_v2_009_r2/production_smoke_reconciled_firestore_verified.csv` |
| **WP5** | Live Admin Copyright Inspector Verification on Real Firebase (`mytiktokclone-f9789`, NO `?demo=1`) | **PASS (`SMK-13`, 8 PNGs)** | `logs/vf_v2_009_r2/inspector_live/01..08_*.png` |
| **WP6** | Android Release Candidate APK Verification (`app-release-rc-vf-v2-009-r1.apk`) | **EMULATOR VERIFIED / PHYSICAL PENDING** | `V2_REAL_DEVICE_TEST_RESULTS.csv`, `logs/vf_v2_009_r2/android_ldplayer/` (`10` PNGs + `4` logcats) |
| **WP7** | Strict Exact-ID Cleanup (87 smoke docs + 3 Auth UIDs), Mode Restore (`UNSET`), 11-Collection Pre/Post Diff | **PASS (`0` unauthorized diffs)** | `V2_PRODUCTION_CLEANUP_REPORT.md`, `logs/vf_v2_009_r2/post_cleanup_verification_vf_v2_009_r2_cleanup_final_20261218T172311Z.json` |
| **WP8** | Four-Axis Final Release Decision, Checksums, Pushed RC Branch & Consolidated QA Bundle | **COMPLETE** | `V2_FINAL_RELEASE_DECISION.md`, `V2_RELEASE_CHECKSUMS.sha256`, `origin/rc/copyright-v2-release` (`9eac795`) |

---

## 2. WP3 — Live Firestore Rules Deployment Verification

- **Pre-Deploy Drift Check:** Live Ruleset `80fef021-3324-4059-ae3d-5fa910467960` (`1,217` lines, LF SHA-256 `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`) matched R1 baseline with **ZERO drift**.
- **Rollback Backup Saved:** `logs/vf_v2_009_r2/rollback_pre_deploy_vf_v2_009_r2_deploy_20261218T170311Z.rules`.
- **Deployed Scope:** Firestore Rules ONLY (`logs/vf_v2_009_r1/proposed_production_firestore_r1.rules`, `+29` narrowed lines, `0` base lines modified/deleted).
- **Post-Deploy Re-Fetch Proof (`2026-12-18T17:03:21.682316Z`):**
  - Active Ruleset: `projects/mytiktokclone-f9789/rulesets/64d1c281-bc86-4f9e-88ec-34e078cbc57a`
  - Fetched Lines: `1,246`
  - Fetched LF SHA-256: `632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4` (**100% byte-exact match**)

---

## 3. WP4 — 13 Live Production Smoke Tests (`SMK-01..SMK-13`)

Executed in `V2_SHADOW` on live `mytiktokclone-f9789` using real permitted CC0/CC-BY videos uploaded to Cloudinary (`vifarm/qa_v2_smoke`), real Firebase Auth client ID tokens, and Worker restricted strictly to the 13 exact IDs in `logs/vf_v2_009_r2/smoke_allowlist.json` (`run_id = vf_v2_009_r2_20261218T170742Z`):

| Case | Scenario | Key Verified Live Outcome (`mytiktokclone-f9789`) | Status |
|---|---|---|---|
| **SMK-01** | Register & index 3 smoke protected sources | `synced=3/3`, `indexingStatus=indexed`, `protectedInMatcher=true`, `0` real `protected_sources` touched (`25,671.71 ms`) | **PASS** |
| **SMK-02** | Upload unrelated new agriculture video | `moderationStatus=pending_review`, `v2_cands=0`, `decisionSource=None` (total `11,529.24 ms`) | **PASS** |
| **SMK-03** | Byte-exact SHA-256 copy (different user) | **V1 Auto-Hold triggered**: `moderationStatus=copyright_restricted`, `decisionSource=backend_auto_hold`, `v2_cands=1` (`15,093.18 ms`) | **PASS** |
| **SMK-04** | Exact SHA-256 re-upload (same owner) | Same-owner exemption preserved: `pending_review`, `decisionSource=None` (`18,009.98 ms`) | **PASS** |
| **SMK-05** | Short Inserts 2s & 5s (V2 local match) | 2s (`5` segs, `3` cands) & 5s (`4` segs, `3` cands) written to `copyright_evidence_v2`; BOTH stayed `pending_review` (**ZERO Auto-Hold**) | **PASS** |
| **SMK-06** | Multi-source compilation | `4` distinct candidates (`152022632`, `smoke_src_152022632`, `168173267`, `smoke_src_168173267`), `4` localized segments; stayed `pending_review` (**ZERO Auto-Hold**) | **PASS** |
| **SMK-07** | Hard Negative video (`164094244`) | `pending_review`, `v2_cands=0`, **ZERO Auto-Hold** (`12,542.62 ms`) | **PASS** |
| **SMK-08** | Appeal submit, Admin resolve & immutable audit log | Real client tokens: submit `200`, resolve `200`, audit create `200`, audit delete **`403`** | **PASS** |
| **SMK-09** | Replace Video (`assetVersion 1 → 2`) | Client replace `200`, `assetVersion=2`, Worker v2 wrote clean evidence (`0` cands, `pending_review`), v1 never overwrote v2 | **PASS** |
| **SMK-10** | Heartbeat, queue claim & retry recovery | Heartbeat `ok=True`, retryable fail `status=failed`, re-claimed attempt #2 -> `completed`, `copyright_worker_status=ready` | **PASS** |
| **SMK-11** | Live zero-code Rollback (`V1_ONLY`) | Real Admin token switched `system_config/copyright_worker -> V1_ONLY` (`200`), Worker processed job in `V1_ONLY` (`0` V2 evidence doc written), restored `V2_SHADOW` (`200`) | **PASS** |
| **SMK-12** | Live Rules Enforcement (`64d1c281`) | `guest=403`, `user=403`, `admin_read=200`, `admin_write=403`, `user_cfg=403`, `bad_mode=403`, `hb_tamper=403`, `wildcard=403` | **PASS** |
| **SMK-13** | Live Admin Web Copyright Inspector (NO `?demo=1`) | Live Firebase login, WP4 coverage warning, side-by-side Cloudinary playback & exact seek (`0:05/0:02` & `0:07/0:03`), 4-candidate Dual Timeline, Auto-Hold + Appeal history, Worker offline banner | **PASS** |

*Audit Transparency Note:* In the raw initial runner output (`logs/vf_v2_009_r2/production_smoke_vf_v2_009_r2_20261218T170742Z.csv`), `SMK-02..SMK-07` initially logged a script key-lookup mismatch (`out.get("autoHoldTriggered") == None` because `process_one()` nests commit metadata). Both the raw original CSV (untouched for audit integrity) and the Firestore-verified reconciled CSV (`production_smoke_reconciled_firestore_verified.csv` -> `V2_PRODUCTION_SMOKE_RESULTS.csv`) are preserved in the QA bundle.

---

## 4. WP5 — Live Admin Copyright Inspector Evidence (`SMK-13`)

Verified against live `mytiktokclone-f9789` (ZERO `?demo=1` mock flags, host-verified origin `http://127.0.0.1:5173`) after adding official Firebase `signInWithEmailAndPassword` alongside Google OAuth in `apps/admin-web` (commit `9eac795`, `npm run lint` + `npm run build` PASS). All 8 screenshots are archived under `logs/vf_v2_009_r2/inspector_live/`:

1. `01_live_wp4_protected_source_coverage.png`: Live `Kho bảo vệ động (6)` displaying WP4 warning (`3/6 đã lập chỉ mục: 3 nguồn mới đăng ký chờ Worker (registered)`) — proving visually that the 3 pre-existing production sources were untouched.
2. `02_live_ins5s_side_by_side_seek_seg1.png`: `Smoke Short Insert 5s` playing real Cloudinary Query (`0:15`) & Reference (`0:19`), `vf-hybrid-local-v2.0-frozen-rc1`, `V2_SHADOW`, `candidate_only`, exact seek `0:05/0:15` ↔ `0:02/0:19`.
3. `03_live_ins5s_side_by_side_seek_pair.png`: Clicking evidence frame pair `Q: 7.0s ↔ R: 3.0s` seeked Query to `0:07/0:15` and Reference to `0:03/0:19`.
4. `04_live_ins5s_dual_timeline.png`: Dual Query/Reference Timeline highlighting only localized matched windows (not full bar).
5. `05_live_multisource_4_candidates.png`: `Smoke Multi-Source Compilation` listing all 4 detected candidates with `V2 phát hiện mới (V1: 0 → V2: 4)`.
6. `06_live_multisource_dual_timeline.png`: Multi-source Dual Timeline (`Query 4.0s → 8.0s ↔ Ref 1.0s → 5.0s`, `sim 0.9931`).
7. `07_live_exact_autohold_v2_panel.png`: `Smoke Exact SHA-256 Copy` showing V1 Auto-Hold status + V2 panel + safe moderation footer.
8. `08_live_exact_appeal_history.png`: Live Appeal history (`vf_v2_009_r2_smoke_appeal_1`, `Đã từ chối`) & Worker offline heartbeat banner when daemon stopped.

*Minor UX Observation:* Clicking segment seek before remote Cloudinary video metadata finishes loading (~1–2s) keeps the remote Reference player at `0:00` until metadata resolves; once metadata loads, seek is exact.

---

## 5. WP6 — Android Release Candidate APK Verification (LDPlayer vs. Physical Device)

- **RC APK Verified:** `apps/mobile-flutter/build/app/outputs/flutter-apk/app-release-rc-vf-v2-009-r1.apk` (`70,115,302` bytes, SHA-256 `99a2ab743cd7a5e5f27a44aab3f643ec4ce0e17cb4d7beade1e6a6545ccee71a`, built from clean `rc/copyright-v2-release` @ `7ef66ff`).
- **Environment Separation (Strict):**
  - **LDPlayer Emulator (`emulator-5554`, `SM-S928B`, Android 14 / SDK 34) against LIVE Rules `64d1c281`:**
    - `EMULATOR_PASS` (`7` flows): Install & launch (`Success`, 0 crash), Feed (`14` public approved active videos loaded), Video playback & swipe, Following, Hashtag (`#nongsan` -> `1` video), Search (`nong` -> `2` products, `10` videos, `1` technique), Profile & Menu.
    - `EMULATOR_PARTIAL` (`2` flows): Cached session loaded (`e2e_creator_b`); Upload bottom sheet rendered (`Đăng video` / `Ghi nhật ký mùa vụ`) without submitting a live mobile upload from a non-allowlisted account.
    - `EMULATOR_NOT_EXECUTED` (`3` flows): Interactive mobile Copyright status banner, Appeal UI, and Replace Video UI (backend/client-rules verified live in `SMK-08`/`SMK-09`).
    - **Honest Non-Fatal Logcat Findings (`logs/vf_v2_009_r2/android_ldplayer/08_full_logcat.txt`, `10_logcat.txt`):** Pre-existing non-blocking `[VF21] telemetry-write code=permission-denied`, RTDB presence `Permission denied`, and one `Cannot use "ref" after the widget was disposed` warning on rapid back navigation — zero crashes or white screens.
  - **Physical Android Handset:** **`12/12 DEVICE_TEST_PENDING`** (0 physical devices attached during execution; never conflated with LDPlayer).

---

## 6. WP7 — Cleanup & Zero-Unauthorized-Diff Proof

- Exact-ID cleanup deleted **87** smoke Firestore docs (85 tracked inventory docs in Pass 1 + 2 Worker-generated smoke Auto-Hold audit logs in Pass 2 after verifying `videoId` belonged strictly to `vf_v2_009_r2_smoke_*`) and **3/3** ephemeral QA Firebase Auth accounts.
- `system_config/copyright_worker` restored to initial **`UNSET`**, `ephemeral_qa_session.local.json` deleted (`0` credentials in any log/report/ZIP), and live Ruleset confirmed unchanged at `64d1c281`.
- **11-Collection Pre vs. Post Snapshot Diff (`post_cleanup_verification_vf_v2_009_r2_cleanup_final_20261218T172311Z.json`):** `59 → 59` pre-existing docs across all 11 collections, **`all_diffs: []`**, **`unauthorized_real_user_diffs_count: 0`**, verdict **`PASS_ZERO_UNAUTHORIZED_CHANGES`**.

---

## 7. Git Release Candidate, Regression Tests & Final Classification

- **Clean Worktree Branch Pushed:** `origin/rc/copyright-v2-release` @ `9eac795d030fd25a033d84006f190a723df6c9bb` (`24 files changed, +5,504 / -256` vs `origin/master` `261cc37`; **NOT auto-merged to `master`**).
- **Pull Request Status:** Local `gh` CLI is not authenticated (`gh auth status` -> not logged in). Open PR for human review via:
  `https://github.com/2212426-create/Vifarm_App/pull/new/rc/copyright-v2-release`
- **Final Regression Checks on RC Worktree:**
  - `test_production_isolation.py` + `test_protected_source_coverage.py`: **`4/4 PASS`**
  - `apps/admin-web` `npm run lint` + `npm run build`: **PASS**
  - Prior R1 `test_production_rules_v2.py` (full 1,246-line deployed ruleset): **`42/42 PASS`**
- **Four-Axis Release Decision (`V2_FINAL_RELEASE_DECISION.md`):**
  - **A. Research:** `RESEARCH_COMPLETE_WITH_LIMITATIONS`
  - **B. Application Integration:** `PASS`
  - **C. Academic Demo Readiness:** `DEMO_READY`
  - **D. Production Readiness:** `CONDITIONAL_NOT_FULLY_PRODUCTION_READY` (Media binary privacy on Spark plan + 2 existing >60s sources `unsupported` + physical Android handset `DEVICE_TEST_PENDING`).
