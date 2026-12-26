# V2 Production Isolation Gate Report (VF-V2-009-R2 — WP1 & WP2)

> **Preflight Snapshot Run ID:** `vf_v2_009_r2_20261218T165514Z`
> **Snapshot File:** `logs/vf_v2_009_r2/pre_smoke_snapshot_vf_v2_009_r2_20261218T165514Z.json`
> **Target Firebase Project:** `mytiktokclone-f9789` (Spark Plan)
> **Live Production Writes Performed So Far:** **COMPLETE — 13/13 ISOLATED SMOKE TESTS EXECUTED & CLEANED UP WITH `0` UNAUTHORIZED CHANGES** (`post_cleanup_verification_vf_v2_009_r2_cleanup_final_20261218T172311Z.json`)

---

## 1. WP1 — Final Preflight Verification (Read-Only)

| Check Item | Verified Value (`vf_v2_009_r2_20261218T165514Z`) | Status |
|---|---|---|
| Release Candidate Branch | `rc/copyright-v2-release` (`CLEAN` working tree) | **PASS** |
| Upstream `origin/master` | `261cc3749dccbd3cae0107672b51394cd0bc72ef` | **VERIFIED** |
| Frozen Config SHA-256 (`V2_FROZEN_CONFIG.json`) | `374cbd4a50091171c23c4e4ca872fcaf5687b41e413f6a62cd2d63d2841cf3e4` (`V2_CONFIG_HASH = 0f999393...`) | **MATCH** |
| Local DINOv2 ViT-S/14 Weights SHA-256 | `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9` | **MATCH** |
| Synced RC APK (`app-release-rc-vf-v2-009-r1.apk`) | `70,115,302` bytes (`66.87 MB`), SHA-256 `99a2ab743cd7a5e5f27a44aab3f643ec4ce0e17cb4d7beade1e6a6545ccee71a` | **MATCH** |
| Live Production Ruleset ID | `projects/mytiktokclone-f9789/rulesets/80fef021-3324-4059-ae3d-5fa910467960` (`2026-12-14T03:10:03Z`, `1,217` lines) | **ZERO DRIFT** |
| Live Production Rules LF SHA-256 | `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6` (`live_rules_changed_since_r1: false`) | **MATCH** |
| Existing `system_config/copyright_worker` | **NOT SET** (initial processing mode override = unset; must be restored after smoke test) | **RECORDED** |
| Existing `system_config/copyright_worker_status` | Present (`status: ready`, written by Phase 1 `firebase-doctor`; now fixed so `read_only_doctor` writes 0 docs) | **RECORDED** |
| Connected Physical Android Devices (`adb devices`) | **0 physical phones** (only LDPlayer emulator `emulator-5554` attached) | **DEVICE_TEST_PENDING** |

---

## 2. Why Prefix-Only Isolation Was Insufficient (Live Production Risk Audit)

Our read-only snapshot of live production `mytiktokclone-f9789` (`pre_smoke_snapshot_vf_v2_009_r2_20261218T165514Z.json`) revealed active real-user documents that a naive prefix-only smoke test would have accidentally processed or mutated:

1. **4 Real `analysis_requests` with `status == "requested"`:**
   - `1796719243583_v1` (`authorId: occwZFk0lCSeTt2EjHOOrG8E4vG2`)
   - `1796726846775_v1` (`authorId: occwZFk0lCSeTt2EjHOOrG8E4vG2`)
   - `1796728343929_v1` (`authorId: n0tpxji7SQb6Bq6Lla3LyGAnO9N2`)
   - `1797143211679000_v1` (`authorId: oDEFLz0xmtSE77uN4FzvoGBdWXu1`)
2. **2 Real Pending `videos`:**
   - `1796133218763` (`moderationStatus: "pending"`)
   - `1797143211679000` (`moderationStatus: "pending_review"`)
3. **3 Real Active `protected_sources` with `featureSyncStatus == "pending"`:**
   - `1796719243583` (`72.40s` > 60s), `1796726846775` (`135.23s` > 60s), `1796728343929` (`27.13s`)

**Conclusion:** Starting `firebase-worker` on production without an explicit Worker-side ID allowlist would have claimed real user `analysis_requests` and mutated the 3 real `protected_sources` documents — violating WP2.

---

## 3. Fail-Closed Production Isolation Guard Implemented (WP2 P0)

Implemented exact-ID fail-closed allowlisting (`allowed_video_ids: frozenset[str] | None`) across all Worker mutation paths in `services/video-fingerprint/firebase_adapter.py` and CLI flags `--allowed-video-ids` / `--allowlist-file` in `services/video-fingerprint/video_fingerprint_worker.py`:

| Worker Mutation / Claim Path | Fail-Closed Guard Behavior When `allowed_video_ids` Is Active | Guaranteed Isolation |
|---|---|---|
| `reconcile_missing_jobs()` (Step 1: `analysis_requests`) | Checks `self.is_video_allowed(vid)` BEFORE reading or updating `req_snap.reference` | **0** real `analysis_requests` read/updated/marked `orphaned`/`superseded`/`queued` |
| `reconcile_missing_jobs()` (Step 2: `videos` pending scan) | Checks `self.is_video_allowed(v_snap.id)` BEFORE creating any job | **0** real pending `videos` touched |
| `claim_next_job()` (queue + retry + lease recovery + `target_job_id`) | Checks `self.is_video_allowed(videoId)` BOTH before opening transaction AND inside `_claim_tx` | **0** real `analysis_jobs` claimed, even if explicitly passed via `target_job_id` |
| `sync_dynamic_protected_sources()` | Checks `self.is_video_allowed(vid)` BEFORE deletion check, `assetVersion` check, download, or Firestore write | **0** real `protected_sources` downloaded or updated (`1796719243583`, `1796726846775`, `1796728343929` remain untouched) |
| `publish_worker_heartbeat()` | Blocked when `read_only_doctor = True` | `firebase-doctor` performs **0** Firestore writes |
| `_parse_allowlist()` CLI parser | Raises `ValueError` if allowlist flag resolves to 0 IDs | Fail-closed against empty/malformed allowlist |
| V2 Auto-Hold Policy | `evaluate_auto_hold()` unchanged (Exact SHA-256 only; `V2_SHADOW` never mutates `moderationStatus`) | **0** Auto-Hold from V2 similarity |

---

## 4. Automated Isolation Proof (`test_production_isolation.py`)

Executed `services/video-fingerprint/tests/test_production_isolation.py` seeding the **exact 4 real `analysis_requests`, 2 real pending `videos`, 3 real `protected_sources`, and 1 pre-existing real queued job** alongside 2 smoke-allowlisted documents:

- **Result:** **`2/2 PASS` (`4/4 PASS` together with `test_protected_source_coverage.py`)**
- Verified byte-for-byte pre/post equality on every non-allowlisted real document (`videos`, `analysis_requests`, `protected_sources`, `analysis_jobs`) and verified `write_log` contained **0 writes** to any real document ID.
- Verified `claim_next_job(target_job_id="job_real_user_existing")` returned `None` (fail-closed).
- Verified `read_only_doctor = True` wrote **0 docs** to `system_config`.

---

## 5. Pre/Post Smoke Diff Verification Protocol (For WP4 & WP7)

Once WP0 approval is granted:
1. Run Worker strictly with `--mode V2_SHADOW --once --allowlist-file logs/vf_v2_009_r2/smoke_allowlist.json` containing ONLY the exact approved smoke video IDs (`vf_v2_009_r2_smoke_*`).
2. Save initial `system_config/copyright_worker` state (currently `ABSENT`) before `SMK-11` (`V1_ONLY` rollback test) and delete/restore exact initial state during WP7 cleanup.
3. Re-snapshot all 11 production collections after WP7 cleanup and run automated diff against `pre_smoke_snapshot_vf_v2_009_r2_20261218T165514Z.json` proving **0 changes** to any pre-existing real user document (`videos: 23`, `protected_sources: 3`, `analysis_requests: 5`).

**WP2 Production Isolation Gate Verdict:** **`PASS_ISOLATION_PROVEN_AND_VERIFIED_LIVE`**

---

## 6. Post-Execution Live Production Verification (WP4 + WP7 Proof)

Following explicit user approval (`VF-V2-009-R2 — APPROVAL TO EXECUTE`), all 13 live production smoke tests (`SMK-01..SMK-13`) were executed on `mytiktokclone-f9789` using the hard fail-closed allowlist (`logs/vf_v2_009_r2/smoke_allowlist.json` — 13 exact smoke video IDs) with `firebase_adapter.py` guards enforced across `reconcile_missing_jobs`, `claim_next_job`, `sync_dynamic_protected_sources`, `commit_result`, `commit_failure`, and `heartbeat` (commit `893748f`):

- **Live Protected Source Isolation Confirmed Visually & Programmatically:** In live Admin Web (`01_live_wp4_protected_source_coverage.png`), the 3 pre-existing production `protected_sources` (`1796719243583`, `1796726846775`, `1796728343929`) remained untouched while the 3 allowlisted smoke sources synced cleanly (`3/6 indexed`).
- **Post-Cleanup 11-Collection Diff Proof (`logs/vf_v2_009_r2/post_cleanup_verification_vf_v2_009_r2_cleanup_final_20261218T172311Z.json`):**
  - Pre-smoke vs. Post-cleanup counts across all 11 collections (`videos: 23`, `protected_sources: 3`, `analysis_requests: 5`, `analysis_jobs: 1`, `analysis_results: 1`, `copyright_evidence_v2: 0`, `system_config: 1`, `copyright_moderation_queue: 20`, `copyright_appeals: 0`, `moderation_audit_logs: 4`, `video_fingerprints: 1`): **`all_diffs: []`**, **`unauthorized_real_user_diffs_count: 0`**, **`cleanup_verdict: PASS_ZERO_UNAUTHORIZED_CHANGES`**.
