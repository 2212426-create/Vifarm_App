# FINAL RELEASE HANDOFF — Release Freeze Certificate (VF-V2-009-CLOSEOUT)

> **Project:** ViFarm App (`https://github.com/2212426-create/Vifarm_App`)
> **Freeze Date (UTC / UTC+7):** `2026-12-18` / `2026-12-19` (Defense Target: `24/12/2026`)
> **Decision Status:** **RELEASE FROZEN — NO FURTHER FEATURE OR ALGORITHM EXPANSION**
> **Release Classification:** Research `RESEARCH_COMPLETE_WITH_LIMITATIONS` | Integration `PASS` | Academic Demo `DEMO_READY` | Production `CONDITIONAL_NOT_FULLY_PRODUCTION_READY`

---

## 1. Frozen Git Release Candidate & Pull Request Handoff

| Field | Verified Value |
|---|---|
| **Release Branch** | `rc/copyright-v2-release` (pushed to `origin/rc/copyright-v2-release`) |
| **Frozen HEAD Commit** | `9eac795d030fd25a033d84006f190a723df6c9bb` |
| **Upstream Base (`origin/master`)** | `261cc3749dccbd3cae0107672b51394cd0bc72ef` |
| **Total Diff vs `origin/master`** | `24 files changed, +5,504 / -256` (`0` RecSys files touched, `0` student practice files touched, `0` secrets/weights committed) |
| **Auto-Merge Status** | **NOT MERGED TO `master`** (awaiting human PR review) |
| **Pull Request Creation URL** | `https://github.com/2212426-create/Vifarm_App/pull/new/rc/copyright-v2-release` *(local `gh` CLI is not authenticated — student opens PR directly via this URL)* |

### Ready-to-Paste Pull Request Title & Summary
- **Title:** `feat(copyright-v2): integrate frozen Local-Global Copyright V2, narrowed production Rules, and Admin Inspector V2 (RC)`
- **Summary:** Reconciles frozen algorithm `vf-hybrid-local-v2.0-frozen-rc1` (`configHash: 0f999393...`), fail-closed WP2 production isolation allowlist, WP4 >60s protected source fault isolation, narrowed `+29`-line production Firestore Rules (`64d1c281`), and live Admin Web Copyright Inspector V2 onto `origin/master` (`261cc37`) without altering Auto-Hold policy (Exact SHA-256 only), frozen thresholds, or RecSys.

---

## 2. Release Candidate APK Provenance & Post-Build Diff Proof

| Property | Verified Value |
|---|---|
| **APK Path** | `apps/mobile-flutter/build/app/outputs/flutter-apk/app-release-rc-vf-v2-009-r1.apk` |
| **Built From Commit** | `7ef66ffd8b9945706976eb66e5fd4a03a1e5db01` (`rc/copyright-v2-release`) |
| **Size / SHA-256** | `70,115,302` bytes (`66.87 MB`) / `99a2ab743cd7a5e5f27a44aab3f643ec4ce0e17cb4d7beade1e6a6545ccee71a` |
| **APK Manifest** | `V2_RELEASE_APK_MANIFEST.json` |

### Proof That Commits After `7ef66ff` Do NOT Affect the Flutter Binary
Verified via `git diff --stat 7ef66ff..9eac795` (`3` commits: `e04700a`, `893748f`, `9eac795`):
- `apps/admin-web/src/components/auth-provider.tsx` (`+39`) — Admin Web Email/Password sign-in
- `apps/admin-web/src/lib/firebase.ts` (`+2 / -1`) — Export `signInWithEmailAndPassword`
- `apps/admin-web/src/pages/LoginPage.tsx` (`+53 / -1`) — Admin Web staff login form
- `services/video-fingerprint/firebase_adapter.py` (`+31 / -4`) — WP2 fail-closed `allowed_video_ids` guard
- `services/video-fingerprint/video_fingerprint_worker.py` (`+33 / -6`) — `--allowed-video-ids` / `--allowlist-file` flags
- `services/video-fingerprint/tests/test_production_isolation.py` (`+264`) — WP2 isolation unit tests

**Files changed under `apps/mobile-flutter/` between `7ef66ff` and `9eac795`: `0`.** Therefore the built APK `app-release-rc-vf-v2-009-r1.apk` remains 100% valid for frozen commit `9eac795`.

---

## 3. Live Firebase & Frozen Algorithm Integrity

- **Firebase Project:** `mytiktokclone-f9789` (Spark Plan, `$0` extra cost).
- **Deployed Firestore Ruleset:** `projects/mytiktokclone-f9789/rulesets/64d1c281-bc86-4f9e-88ec-34e078cbc57a` (`1,246` lines = `1,217` original base lines intact + `29` narrowed V2 lines; LF SHA-256 `632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4`).
- **Preserved Rollback Ruleset:** `projects/mytiktokclone-f9789/rulesets/80fef021-3324-4059-ae3d-5fa910467960` (backup archived at `logs/vf_v2_009_r2/rollback_pre_deploy_vf_v2_009_r2_deploy_20261218T170311Z.rules`, LF SHA-256 `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`).
- **Frozen Algorithm:** `vf-hybrid-local-v2.0-frozen-rc1` (`V2_CONFIG_HASH = 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90`), DINOv2 ViT-S/14 weights SHA-256 `b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9` (never retrained).
- **Post-Smoke Production Cleanup State:** `PASS_ZERO_UNAUTHORIZED_CHANGES` (`59 → 59` real docs across 11 collections, `0` diffs, Worker stopped, `system_config/copyright_worker` restored to initial `UNSET`).

---

## 4. Mandatory Research & QA Disclosures (Section 7 — State Transparently at Defense)

1. **Final Test Terminology (`LOCKED_CONFIG_FINAL_TEST_AFTER_DATA_BUGFIX`):** Final Benchmark used the locked configuration (`V2_FROZEN_CONFIG.json`) and was re-run after fixing 4 stale FFmpeg MP4 files that mismatched ground truth — ZERO thresholds or algorithm parameters were changed (`V2_RESEARCH_INTEGRITY_RECONCILIATION.md`).
2. **Production Smoke Test (`13/13 PASS` after Firestore reconciliation):** Initial script output logged a key-lookup mismatch on `autoHoldTriggered`; direct live Firestore reconciliation verified `SMK-03` (`copyright_restricted`, `backend_auto_hold`) and `SMK-02/04/05/06/07` (`pending_review`, `decisionSource=None`). Both the untouched raw CSV and reconciled CSV are preserved.
3. **Android Emulator Verification (LDPlayer `emulator-5554`, Android 14):** Achieved **`7 PASS, 2 PARTIAL, 3 NOT_EXECUTED`** against live deployed Rules `64d1c281` (`V2_REAL_DEVICE_TEST_RESULTS.csv`), with non-fatal pre-existing logcat warnings disclosed (`telemetry-write permission-denied`, RTDB presence warning, one `ref after disposed` warning).
4. **Physical Android Device Status:** **`12/12 DEVICE_TEST_PENDING`** — no physical handset was connected during QA; LDPlayer is strictly separated from physical phone acceptance.
5. **Cloudinary Media Privacy Limitation (Spark Plan):** Firestore metadata of `pending_review`/`rejected`/`copyright_restricted` videos is locked (`HTTP 403`), but raw Cloudinary `type=upload` URLs remain publicly readable (`HTTP 206`) if the exact URL is known (`V2_MEDIA_PRIVACY_SPIKE_REPORT.md`). Demo uses ONLY permitted non-sensitive CC0/CC-BY/DEMO_LIVE media.
6. **Protected Sources > 60 Seconds:** Two existing production sources (`1796719243583` = `72.40s`, `1796726846775` = `135.23s`) exceed the 60s extraction cap and are isolated with explicit status `unsupported` (`protectedInMatcher = false`) and Admin warning banners rather than silently truncated.
7. **Decision-Support Policy (Not Automated Legal Verdict):** Copyright V2 outputs strictly `candidate_only` similarity evidence to assist human moderators; Auto-Hold remains exclusively Exact SHA-256 meeting all 5 legal/ownership rules.
8. **Academic Contribution Transparency:** AI Agent implemented source code, test suites, and operations scripts; the student directed requirements, challenged/reviewed design & audit findings, controlled the production approval gate, performed acceptance, retains exclusive responsibility for completing `research/vf_v2_practice/` (strictly untouched), and owns defense presentation (`AI_CONTRIBUTION_LOG.md`). RecSys is NOT claimed.

---

## 5. Complete Closeout Deliverables Index

| Deliverable | File Path | Purpose |
|---|---|---|
| Release Freeze Handoff | [FINAL_RELEASE_HANDOFF.md](file:///d:/Vifarm_App/FINAL_RELEASE_HANDOFF.md) | Release freeze record, PR URL, APK diff proof, 8 disclosures |
| Defense Day Checklist | [FINAL_DEMO_CHECKLIST.md](file:///d:/Vifarm_App/FINAL_DEMO_CHECKLIST.md) | Minute-by-minute live defense runbook & fallback plan |
| Demo Dataset Manifest | [DEMO_DATA_MANIFEST.json](file:///d:/Vifarm_App/DEMO_DATA_MANIFEST.json) | 10 verified permitted MP4s (SHA-256, duration, license, expected results) |
| Student Learning Roadmap | [STUDENT_LEARNING_ROADMAP.md](file:///d:/Vifarm_App/STUDENT_LEARNING_ROADMAP.md) | Vietnamese 11-topic technical roadmap & 4-day study plan |
| Code Walkthrough (Synced) | [CODE_WALKTHROUGH.md](file:///d:/Vifarm_App/CODE_WALKTHROUGH.md) | Research + frozen `9eac795` file paths & verified line numbers |
| Defense Q&A (Synced) | [DEFENSE_QA.md](file:///d:/Vifarm_App/DEFENSE_QA.md) | 4-part defense Q&A covering Research, Integration, Production & Limitations |
| AI Contribution Log | [AI_CONTRIBUTION_LOG.md](file:///d:/Vifarm_App/AI_CONTRIBUTION_LOG.md) | Full phase-by-phase Agent vs. Student transparency log |
| Windows Ops Script | [scripts/vifarm_demo_ops.ps1](file:///d:/Vifarm_App/scripts/vifarm_demo_ops.ps1) | One-command doctor, start-admin, isolated worker, stop, rollback, seed/cleanup |
| Demo Seed & Cleanup Script | [scripts/defense_demo_seed.py](file:///d:/Vifarm_App/scripts/defense_demo_seed.py) | Isolated `V2_SHADOW` seed & zero-diff cleanup (0 hardcoded credentials) |
| Release Candidate APK | [app-release-rc-vf-v2-009-r1.apk](file:///d:/Vifarm_App/apps/mobile-flutter/build/app/outputs/flutter-apk/app-release-rc-vf-v2-009-r1.apk) | Verified RC binary (`99a2ab74...`) |
| Final QA Archive | [VF_V2_009_R2_FINAL_QA_BUNDLE_20261219.zip](file:///d:/Vifarm_App/VF_V2_009_R2_FINAL_QA_BUNDLE_20261219.zip) | Consolidated R2 evidence bundle (`55` files, `5.01 MB`, `0` secrets) |
