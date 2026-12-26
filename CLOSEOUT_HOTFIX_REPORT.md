# VF-V2-009-CLOSEOUT-HOTFIX — Demo Operations Safety Report

> **Priority:** P0 — Demo Operations Safety
> **Date (UTC / UTC+7):** `2026-12-18` / `2026-12-19`
> **Scope Enforced:** **Feature Freeze preserved 100%** — ZERO changes to frozen algorithm (`vf-hybrid-local-v2.0-frozen-rc1`), frozen thresholds, DINOv2 weights, Auto-Hold policy, RecSys, `rc/copyright-v2-release` (`9eac795`), or `research/vf_v2_practice/`. Only demo operational scripts, manifest metadata, and student learning docs were hardened.
> **Overall Acceptance Verdict:** **`PASS — ALL 15 REQUIRED FIXES VERIFIED ON EMULATOR (6/6) & LIVE FIREBASE REHEARSAL (0 CONTENT DIFF)`**

---

## 1. Fix-by-Fix Implementation & Evidence Matrix (15/15 Complete)

| # | Required Fix | Exact Implementation (File & Lines) | Verification Evidence |
|---:|---|---|---|
| **1** | Unique `run_id` per demo seed | `scripts/defense_demo_seed.py` (`make_run_id()` L64, per-run dir `logs/defense_demo/runs/<run_id>/` L279, namespaced video IDs `<run_id>_*` L293 & Auth emails `vf_demo_*_<run_id>@vifarm.test` L371) | Emulator `test_04` (two concurrent runs have disjoint `run_id`, Auth UIDs & Firestore docs) + Live `vf_demo_rehearsal_v2_20261219` |
| **2** | Never overwrite existing Auth accounts or Firestore docs | `scripts/defense_demo_seed.py` (`_create_new_auth_user_fail_closed()` L237 calls `create_user` ONLY, refuses existing email; `_create_doc_fail_closed()` L248 uses atomic Firestore `ref.create()`, NEVER `ref.set()`) | Emulator `test_02`, `test_04` (duplicate `run_id` fails closed; pre-existing `real_farmer@vifarm.test` & `real_prod_video_001` untouched) |
| **3** | Cleanup ONLY Auth accounts actually created in the current run | `scripts/defense_demo_seed.py` (`inv["created_auth_uids"].append(uid)` ONLY after `create_user` succeeds L378; `action_cleanup` deletes ONLY UIDs in that run's `created_auth_uids` L629) | Emulator `test_02`, `test_03`, `test_04` (`real_farmer@vifarm.test` & Run 1 UIDs remain intact when cleaning Run 2) |
| **4** | Persist inventory immediately after EVERY resource creation | `scripts/defense_demo_seed.py` (`save_json_atomic()` L82: `tmp -> flush -> os.fsync -> os.replace`) called immediately after every Auth user, Cloudinary upload, and Firestore doc creation (L380, L412, L457, L480, L524, L539) | Emulator `test_03` (after crash at step 5, exact 3 UIDs + 2 uploads + 3 `users/*` docs were persisted atomically) |
| **5** | Safe cleanup when seed is interrupted mid-way | `scripts/defense_demo_seed.py` (`--simulate-interrupt-after`, `KeyboardInterrupt` & `Exception` handlers persist `INTERRUPTED_*` / `FAILED_PARTIAL` status L572-L586; `action_cleanup` cleanly removes partial resources) | Emulator `test_03` (`exit 130` -> partial cleanup `exit 0` -> `PASS_ZERO_CONTENT_DIFF`) |
| **6** | Verify SHA-256 of ALL 10 demo videos BEFORE upload | `scripts/defense_demo_seed.py` (`verify_all_manifest_assets()` L94 called at Step `[0/5]` L273 BEFORE creating any Auth/Cloudinary/Firestore resource) | Emulator `test_01` (tampered manifest SHA-256 aborts with `0` side effects) + Live Rehearsal `10/10` verified |
| **7** | Track Cloudinary `public_id`, `resource_type` & per-run assets; report cleanup limitation without API secret | `scripts/defense_demo_seed.py` (`_upload_cloudinary()` L180 records `public_id`, `resource_type`, `asset_id`, `folder`, `sha256`, `run_id`; `action_cleanup` L655-L677 destroys via API if `CLOUDINARY_API_KEY/SECRET` provided, else reports `SKIPPED_NO_API_SECRET_UNSIGNED_UPLOAD_ONLY` + full asset list) | Emulator `test_02` + Live Rehearsal (`cleanup_report_20261218T180117Z.json` lists all 10 exact `public_id`s & `resource_type: video`) |
| **8** | Full document content-hash diff before/after (not just count & ID) | `scripts/defense_demo_seed.py` (`canonical_doc_hash()` L76, `snapshot_collections_with_content_hashes()` L117, `diff_content_snapshots()` L129 across ALL 12 collections: `users` + 11 collections) | Emulator `test_02..05` + Live Rehearsal (`unexpected_content_diffs_count: 0`, `PASS_ZERO_CONTENT_DIFF`) |
| **9** | Never overwrite `system_config/copyright_worker` if modified externally outside demo | `scripts/defense_demo_seed.py` (records `initial_worker_config_sha256` L319; `action_cleanup` L637-L653 compares current hash vs initial & demo-written hash, returns `SKIPPED_EXTERNAL_MODIFICATION_DETECTED` on external change) | Emulator `test_05` (external change to `V1_ONLY` preserved intact on cleanup) |
| **10** | `stop-worker` stops ONLY exact PID started by script | `scripts/vifarm_demo_ops.ps1` (`start-worker-demo` L103-L143 writes `demo_worker.pid.json` with `pid`, `creation_utc`, `command_line`; `stop-worker` L145-L172 verifies PID + `CreationDate` + `CommandLine` before `Stop-Process`, never scans arbitrary processes) | Emulator `test_06` (PID-reuse guard refuses to kill unrelated live Python process, leaves it running) |
| **11** | `doctor` fails loudly if APK checksum mismatches (never prints OK for DIFFERS) | `scripts/vifarm_demo_ops.ps1` (L80-L89: missing or mismatched APK prints `[ERROR] RC APK SHA-256 MISMATCH` in Red and exits `1`) | Emulator `test_06` (tampered APK exits non-zero without `[OK]`; real RC APK exits `0` with `[OK] RC APK SHA-256 MATCH`) |
| **12** | Reconcile 7 speed hypotheses against frozen RC source & fix docs | Verified `config.py:L40` & `v2_config.py:L83` & `V2_FROZEN_CONFIG.json`: **`ALIGN_SPEEDS = (0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0)`**. Fixed incorrect list (`0.75x..1.35x`) in `STUDENT_LEARNING_ROADMAP.md`, clarified off-grid test speeds in `CODE_WALKTHROUGH.md`, added Q12 in `DEFENSE_QA.md`. | Verified verbatim against frozen RC `config.py:L40`, `v2_config.py:L83`, `V2_FROZEN_CONFIG.json` |
| **13** | Fill complete provenance, author & license for demo videos with `provenance=None` | Recovered exact Wikimedia Commons URLs, authors & CC licenses from upstream batch manifests (`152022632`, `168173267`, `112310205`, `31297205`, `188211159`, `A_original`/`156720340`) into `DEMO_DATA_MANIFEST.json` (`0` null/`"None"` fields across all 10 assets). | Verified `DEMO_DATA_MANIFEST.json` (`10/10` assets have `author`, `license`, `license_url`, `source_url`, `provenance`, `sha256`, `duration_seconds`) |
| **14** | Test seed/cleanup on Firebase Auth + Firestore Emulators (incl. interrupted seed & 2nd seed) | Created & ran `scripts/tests/test_demo_ops_safety.py` under `firebase-tools@13.35.1 emulators:exec --only auth,firestore`. Caught & fixed real `compute_job_id(vid, 1, PIPELINE_VERSION, 1)` bug BEFORE touching production! | **`6/6 OK`** (`logs/defense_demo/emulator_safety_suite_pass_20261219.log`) |
| **15** | Controlled rehearsal on live Firebase `mytiktokclone-f9789` | First rehearsal (`vf_demo_rehearsal_20261219`) proved `PASS_ZERO_CONTENT_DIFF` and caught missing `status: "active"` + approved `videos/{sid}` doc on demo protected sources; fixed and re-verified on `vf_demo_rehearsal_v2_20261219`. | **PASS** — all 3 sources `indexed`, `exact` -> `copyright_restricted` (`backend_auto_hold`), `ins2s/ins5s/multi` -> V2 localized segments (`pending_review`), cleanup `52` docs + `3` Auth UIDs -> **`PASS_ZERO_CONTENT_DIFF`** (`0` unexpected diffs across 12 collections) |

---

## 2. Emulator Safety Verification Proof (Fix #14)

- **Command:** `firebase-tools@13.35.1 emulators:exec --config logs/vf_v2_009_r1/firebase.prod_rules_test.json --only auth,firestore --project mytiktokclone-f9789 "python -m unittest scripts/tests/test_demo_ops_safety.py -v"`
- **Log:** [emulator_safety_suite_pass_20261219.log](file:///d:/Vifarm_App/logs/defense_demo/emulator_safety_suite_pass_20261219.log)
- **Result:** **`Ran 6 tests in 120.011s — OK (6/6 PASS)`**
  1. `test_01_pre_upload_sha256_tamper_gate_aborts_cleanly` — **ok**
  2. `test_02_normal_seed_and_cleanup_zero_content_diff` — **ok**
  3. `test_03_interrupted_mid_seed_recovers_cleanly` — **ok**
  4. `test_04_second_seed_run_no_collision_and_duplicate_run_id_refused` — **ok**
  5. `test_05_external_worker_config_modification_never_overwritten` — **ok**
  6. `test_06_ps1_doctor_apk_mismatch_fails_and_stop_worker_exact_pid_guard` — **ok**

---

## 3. Controlled Live Firebase Rehearsal Proof (Fix #15)

- **Rehearsal Run ID:** `vf_demo_rehearsal_v2_20261219` (Firebase project `mytiktokclone-f9789`, Ruleset `64d1c281`, Worker mode `V2_SHADOW` with exact 10-ID allowlist & `galleryCount = 100`).
- **Evidence Files:**
  - Seed log (password redacted): [live_rehearsal_v2_seed_20261219.log](file:///d:/Vifarm_App/logs/defense_demo/live_rehearsal_v2_seed_20261219.log)
  - Live Firestore verification: [live_rehearsal_verification.json](file:///d:/Vifarm_App/logs/defense_demo/runs/vf_demo_rehearsal_v2_20261219/live_rehearsal_verification.json)
  - Full 12-collection content-hash cleanup report: [cleanup_report_20261218T180117Z.json](file:///d:/Vifarm_App/logs/defense_demo/runs/vf_demo_rehearsal_v2_20261219/cleanup_report_20261218T180117Z.json)

### Live Rehearsal Matching Summary (`vf_demo_rehearsal_v2_20261219`)

| Demo Video | Live `moderationStatus` | `decisionSource` | `v2Candidates` | `v2Segments` | Verdict |
|---|---|---|---:|---:|---|
| `unrelated` | `pending_review` | `null` | `0` | `0` | **PASS** |
| `exact` (SHA-256 copy) | **`copyright_restricted`** | **`backend_auto_hold`** | `1` | `1` | **PASS (V1 Auto-Hold)** |
| `ins2s` (Short Insert 2s) | `pending_review` | `null` | `3` | `5` | **PASS (V2 Local, NO Auto-Hold)** |
| `ins5s` (Short Insert 5s) | `pending_review` | `null` | `3` | `4` | **PASS (V2 Local, NO Auto-Hold)** |
| `multi` (Multi-Source) | `pending_review` | `null` | `4` | `4` | **PASS (Multi-Source, NO Auto-Hold)** |
| `hardneg` (Hard Negative) | `pending_review` | `null` | `0` | `0` | **PASS (No Auto-Reject)** |
| 3 Protected Sources | `indexingStatus = "indexed"`, `featureSyncStatus = "synced"` | — | — | — | **PASS (3/3 Indexed)** |

### Live Cleanup Content-Hash Diff (`12` Collections: `users` + `11` Collections)
- **Deleted Firestore Docs:** `52` (exact run inventory + Auto-Hold audit log belonging to run allowlist)
- **Deleted Auth UIDs:** `3/3` (zero pre-existing Auth users touched)
- **Worker Config Restore:** `UNCHANGED_MATCHES_INITIAL`
- **Cloudinary Cleanup Status:** `SKIPPED_NO_API_SECRET_UNSIGNED_UPLOAD_ONLY` (10 exact `public_id`s under `vifarm/defense_demo_v2/vf_demo_rehearsal_v2_20261219/*` recorded in cleanup JSON for optional Cloudinary Console removal)
- **Pre vs. Post Counts (`users: 31`, `videos: 23`, `protected_sources: 3`, `analysis_requests: 5`, `analysis_jobs: 1`, `analysis_results: 1`, `copyright_evidence_v2: 0`, `system_config: 1`, `copyright_moderation_queue: 20`, `copyright_appeals: 0`, `moderation_audit_logs: 4`, `video_fingerprints: 1`):** **`unexpected_content_diffs_count: 0`**, **`expected_non_user_diffs: []`**, **`cleanup_verdict: PASS_ZERO_CONTENT_DIFF`**.

---

## 4. Modified / Created Files & Invariant Confirmation

- **Modified Scripts:** [scripts/defense_demo_seed.py](file:///d:/Vifarm_App/scripts/defense_demo_seed.py), [scripts/vifarm_demo_ops.ps1](file:///d:/Vifarm_App/scripts/vifarm_demo_ops.ps1)
- **New Automated Test Suite:** [scripts/tests/test_demo_ops_safety.py](file:///d:/Vifarm_App/scripts/tests/test_demo_ops_safety.py)
- **Updated Manifest & Docs:** [DEMO_DATA_MANIFEST.json](file:///d:/Vifarm_App/DEMO_DATA_MANIFEST.json), [STUDENT_LEARNING_ROADMAP.md](file:///d:/Vifarm_App/STUDENT_LEARNING_ROADMAP.md), [CODE_WALKTHROUGH.md](file:///d:/Vifarm_App/CODE_WALKTHROUGH.md), [DEFENSE_QA.md](file:///d:/Vifarm_App/DEFENSE_QA.md), [FINAL_DEMO_CHECKLIST.md](file:///d:/Vifarm_App/FINAL_DEMO_CHECKLIST.md)
- **Invariants Preserved:** `rc/copyright-v2-release` (`9eac795`) untouched & not merged to `master`; frozen algorithm/thresholds unchanged; `$0` extra cloud cost; `research/vf_v2_practice/` untouched; `0` credentials in repository or logs.
