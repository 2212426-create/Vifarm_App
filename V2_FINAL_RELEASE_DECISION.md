# V2 Final Release Decision (VF-V2-009-R2 — WP8)

> **Decision Date (UTC):** `2026-12-18` (`2026-12-19` UTC+7)
> **Release Candidate Branch / Commit:** `rc/copyright-v2-release` @ `9eac795d030fd25a033d84006f190a723df6c9bb` (pushed to `origin/rc/copyright-v2-release`; NOT merged to `master`)
> **Deployed Live Production Ruleset:** `projects/mytiktokclone-f9789/rulesets/64d1c281-bc86-4f9e-88ec-34e078cbc57a` (`1,246` lines, LF SHA-256 `632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4`)
> **Frozen Algorithm Version:** `vf-hybrid-local-v2.0-frozen-rc1` (`configHash: 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90`)
> **Default Safe Worker Mode:** **`V2_SHADOW`** (restored to initial `UNSET` after smoke test; never auto-switches to `V2_ASSISTED_REVIEW`)

---

## 1. Four-Axis Final Release Classification (Per VF-V2-009-R2 WP8)

| Axis | Official Classification | Rationale & Verified Evidence |
|---|---|---|
| **A. Research** | **`RESEARCH_COMPLETE_WITH_LIMITATIONS`** | Frozen local-global algorithm (`vf-hybrid-local-v2.0-frozen-rc1`) evaluated under `LOCKED_CONFIG_FINAL_TEST_AFTER_DATA_BUGFIX` with exact research-to-service parity (`86×116`, max diff `0.0000000000`) and full R1 leakage/checksum reconciliation (`VF_V2_004_FINAL_BENCHMARK_REPORT.md`, `V2_RESEARCH_INTEGRITY_RECONCILIATION.md`). Limitations transparently disclosed (1 FPS ~2s sensitivity, no audio fingerprinting, domain/sample-size bounds). |
| **B. Application Integration** | **`PASS`** | Minimal `+29`-line narrowed Firestore Rules deployed byte-exact to live `mytiktokclone-f9789` (`64d1c281`, `0` drift, rollback `80fef021` preserved); **13/13** live isolated production smoke tests (`SMK-01..SMK-13`) **PASS** including real Cloudinary short-insert & multi-source localization, live Auto-Hold exact-only policy, live client-auth Appeal & Replace (`assetVersion 1→2`), live zero-code `V1_ONLY` rollback, live Rules enforcement (`403`/`200`), and live Admin Web Copyright Inspector (NO `?demo=1`, 8 real screenshots); **42/42** full production Rules tests + **53/53** Emulator Security tests + **4/4** Isolation & Coverage unit tests **PASS**; **11-collection post-cleanup diff = `0` unauthorized changes (`PASS_ZERO_UNAUTHORIZED_CHANGES`)**; RC APK verified against live production on LDPlayer Emulator (`emulator-5554`, `8/12` core navigation/feed/search/hashtag/profile flows verified; physical handset remains `DEVICE_TEST_PENDING`). |
| **C. Academic Demo Readiness** | **`DEMO_READY`** | System is end-to-end demonstrable on real Firebase (`mytiktokclone-f9789`) + real Cloudinary + live Admin Web Inspector (side-by-side playback, synced segment seek, dual timeline, WP4 coverage warning, Appeal history, Worker offline/rollback) + installed RC APK (`app-release-rc-vf-v2-009-r1.apk`), with full reproducible runbook (`V2_DEMO_GUIDE.md`) and clean pushed branch `rc/copyright-v2-release` ready for PR review before the 24/12/2026 defense. |
| **D. Production Readiness** | **`CONDITIONAL_NOT_FULLY_PRODUCTION_READY`** | **Explicitly NOT certified as fully production-ready** due to disclosed non-negotiable production gaps below (zero cost constraint / Spark plan & pending physical handset sign-off). |

---

## 2. Mandatory Disclosed Limitations & Safety Guarantees

1. **Cloudinary Media Binary Privacy Unresolved on Spark Plan (Blocker for Full Public Production Certification):**
   - Firestore metadata for `pending_review`, `rejected`, and `copyright_restricted` videos is strictly blocked (`HTTP 403`).
   - However, raw Cloudinary `type=upload` video and thumbnail URLs remain publicly readable (`HTTP 206`/`200`) if the exact URL is known (`V2_MEDIA_PRIVACY_SPIKE_REPORT.md`, `V2_MEDIA_PRIVACY_RESULTS.csv`). Full private media delivery requires a server-side authenticated URL broker or Blaze-plan Firebase Storage signed URLs.
2. **Two Existing Production Protected Sources >60s Not Indexed (`unsupported`):**
   - Live production `protected_sources` `1796719243583` (`72.40s`) and `1796726846775` (`135.23s`) exceed the 60s extraction cap. Fault isolation prevents Worker crashes and explicitly marks them `unsupported` (`protectedInMatcher = false`) with Admin Web warning banners (`V2_PROTECTED_SOURCE_COVERAGE.csv`), rather than silently truncating or falsely claiming full protection.
3. **V2 Decision-Support Only (Never Auto-Concludes Infringement):**
   - Every V2 result is strictly `candidate_only`. Auto-Hold remains exclusively Exact SHA-256 meeting all V1 ownership/license criteria. Verified live in `SMK-03`, `SMK-04`, `SMK-05`, `SMK-06`, `SMK-07`.
4. **Frozen Algorithm Unchanged:**
   - Zero changes to frozen parameters, thresholds, sampling rate (`1 FPS`), or DINOv2 ViT-S/14 weights (`b938bf1b...`) across VF-V2-004 → VF-V2-009-R2 (`V2_CONFIG_HASH = 0f999393581233f14a80b1192c9692d12dcd5535dd102befde37ef7e3b516f90`).
5. **Physical Android Handset Verification (`DEVICE_TEST_PENDING`):**
   - RC APK `app-release-rc-vf-v2-009-r1.apk` (`99a2ab74...`) was tested on **LDPlayer Emulator (`emulator-5554`, Android 14)** because no physical Android phone was connected via ADB. LDPlayer results are separated strictly from physical device verification in `V2_REAL_DEVICE_TEST_RESULTS.csv` (including 2 honest non-fatal pre-existing logcat items: `telemetry-write permission-denied` and RTDB presence warning).

---

## 3. Release Hygiene & Next Actions

- **Branch Pushed (NOT Merged):** `origin/rc/copyright-v2-release` @ `9eac795d030fd25a033d84006f190a723df6c9bb` (24 files changed vs `origin/master` `261cc37`, 0 RecSys changes, 0 student practice edits).
- **Pull Request Creation:** Open PR against `master` via `https://github.com/2212426-create/Vifarm_App/pull/new/rc/copyright-v2-release` (`gh` CLI was not logged in locally, so PR was not auto-created).
- **Scope Freeze:** Per VF-V2-009-R2 Section 12, stop further feature expansion and proceed to final defense preparation (24/12/2026); run physical Android handset spot-check when a real phone is attached via ADB.
