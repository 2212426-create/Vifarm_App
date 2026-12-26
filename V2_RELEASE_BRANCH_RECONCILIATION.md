# V2 Release Branch Reconciliation Report (VF-V2-009-R1 — WP1)

> **Date (UTC):** `2026-12-18`
> **Upstream Base Verified:** `origin/master` = `261cc3749dccbd3cae0107672b51394cd0bc72ef`
> **Release Candidate Branch:** `rc/copyright-v2-release` = `7ef66ff` (2 commits ahead of `origin/master`: `f912c96` Copyright V2 + `7ef66ff` Android Gradle toolchain restore; clean worktree `.worktrees/rc-copyright-v2`)
> **Master Merge Status:** **NOT MERGED** (strictly awaiting review & approval)
> **User Uncommitted Changes:** **100% PRESERVED** on main workspace (`feat/copyright-v2-integration`)

---

## 1. Upstream `origin/master` History Verification

Running `git fetch origin` confirmed `origin/master` is at `261cc37`, incorporating:
- `08de1fc` — PR #26 (`feat/copyright-firebase-integration`, `24df311`, merged `2026-12-05T05:01:59Z`) — Copyright V1 Firebase, Flutter & Admin Web integration.
- `a459d17` — PR #27 (`feat/agri-recsys`, `706bcd9`) — Teammate Agriculture RecSys (strictly out of scope; **0 RecSys files modified**).
- `f27d9e8` & `261cc37` — PR #28 & PR #29 (`Trug-Kin/fix/vifarm-mobile-integration`) — Teammate Flutter mobile stabilization, `publicVideoFeedQuery`, `status == 'active'` tombstone & `isPublic == true` public query alignment.

---

## 2. Clean Release Candidate Branch & Preservation of User Working Tree

To avoid any risk to the user's pre-existing uncommitted files in `d:\Vifarm_App` (`apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart` + 3 desktop plugin registrants), `rc/copyright-v2-release` was created from `origin/master` (`261cc37`) in an isolated Git worktree (`.worktrees/rc-copyright-v2`, excluded via `.git/info/exclude`).

### Exact File Scope Committed on `rc/copyright-v2-release` (`f912c96`, 18 files)
- **Worker Copyright V2 (`services/video-fingerprint/`, 9 files — V1 `config.py` and `pipeline.py` UNTOUCHED):**
  - `v2_config.py`, `v2_matcher.py`, `firebase_adapter.py`, `firebase_worker.py`, `video_fingerprint_worker.py`, `server.py`, `run_shadow_evaluation.py`, `tests/test_v2_e2e_matrix.py`, `tests/test_protected_source_coverage.py`
- **Admin Web Inspector V2 & WP4 Coverage Warnings (`apps/admin-web/`, 6 files):**
  - `src/components/CopyrightEvidenceV2Panel.tsx`, `src/components/ModerationInspectorModal.tsx`, `src/lib/copyrightCoordinator.ts`, `src/lib/firebaseModeration.ts`, `src/pages/Moderation.tsx`, `src/types.ts`
- **Reconciled Production Firestore Rules & Security Suites (`firebase/`, 3 files):**
  - `firebase/firestore.rules` (reconciled 1,246-line production ruleset — see Section 3)
  - `firebase/tests/test_security_rules.py`, `firebase/tests/test_production_rules_v2.py`
- **Verified Zero Teammate/RecSys Business-Logic Edits:**
  - `git diff --name-only origin/master -- services/recsys apps/mobile-flutter/lib` returned **empty (`""`)**.
  - **Android Build Toolchain Fix (`7ef66ff`, 2 build files ONLY):** PR #28/#29 on `origin/master` inadvertently downgraded `gradle-wrapper.properties` (`9.3.1 -> 9.1.0`) and `settings.gradle.kts` (`AGP 9.1.1 -> 8.11.1`, `Kotlin 2.4.10 -> 2.2.20`), breaking `flutter build apk --release` on the project's Flutter SDK. Restored those 3 exact version lines from PR #26 (`24df311`) with zero Dart/UI/logic edits.

---

## 3. Three-Way Firestore Rules Reconciliation

All three Firestore Rules sources were audited byte-for-byte (LF-normalized):

| Source | Lines | LF Bytes | LF SHA-256 | Notes |
|---|---:|---:|---|---|
| 1. `origin/master:firebase/firestore.rules` (`261cc37`) | 683 | 34,786 | `c0f49b177ccecf0b155b005809b45de6d2282e586addf264230451bc7b26138f` | Includes PR #28/#29 mobile rules (`isPublic==true && status=='active'`), lacks Dec 14 live additions & V2 rules |
| 2. `feat/copyright-v2-integration:firebase/firestore.rules` (`d46fc9f`) | 540 | 25,729 | `21a996a6ddec370d1b95d1365c61ad3eeb3694f1413bb535e5cadf0f3c2467a8` | Older pre-PR #28/#29 base + 10-line wildcard V2 rules — **MUST NOT overwrite production** |
| 3. **Live Production `mytiktokclone-f9789` Ruleset `80fef021`** (`2026-12-14T03:10:03Z`) | **1,217** | **77,125** | **`8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`** | Most complete live production ruleset (`upload_drafts`, `addresses`, `store_verifications`, `commerce_audit`, `social_events`, `username_keys`, `video_view_events`, strict `videos` 3-filter read) |
| **Reconciled RC `firebase/firestore.rules` (`f912c96`)** | **1,246** | **78,510** | **`632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4`** | **100% of live production 1,217 lines preserved untouched + 29 narrowed Copyright V2 lines** (see `V2_PRODUCTION_RULES_REVIEW.md`) |

---

## 4. Public Video Query Verification (All 5 Surfaces on `rc/copyright-v2-release`)

Every non-admin public `videos` query in `rc/copyright-v2-release` (`f912c96`, inheriting `origin/master` PR #28/#29) was verified against the live production 3-filter rule (`moderationStatus == 'approved' && isPublic == true && status == 'active'`):

| Surface | File & Lines (`rc/copyright-v2-release`) | Verified Query Constraints | Status |
|---|---|---|---|
| **Shared Helper** | `apps/mobile-flutter/lib/features/video_feed/repositories/video_feed_query.dart:6-15` | `.where('isPublic', isEqualTo: true)` + `.where('moderationStatus', isEqualTo: 'approved')` + `.where('status', isEqualTo: 'active')` | **COMPLIANT** |
| **1. Feed** | `apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart:307` | Calls `publicVideoFeedQuery(...)` (all 3 filters) | **COMPLIANT** |
| **2. Following** | `apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart:318` | Calls `publicVideoFeedQuery(authorIds: ...)` (all 3 filters + `authorId whereIn`) | **COMPLIANT** |
| **3. Profile (Other User)** | `apps/mobile-flutter/lib/features/profile/repositories/profile_repository.dart:177-184` | `.where('authorId', isEqualTo: uid)` + `.where('isPublic', isEqualTo: true)` + `.where('moderationStatus', isEqualTo: 'approved')` + `.where('status', isEqualTo: 'active')` | **COMPLIANT** |
| **4. Search** | `apps/mobile-flutter/lib/features/search/repositories/search_repository.dart:99-102` | `.where('isPublic', isEqualTo: true)` + `.where('status', isEqualTo: 'active')` + `.where('moderationStatus', isEqualTo: 'approved')` | **COMPLIANT** |
| **5. Hashtag** | `apps/mobile-flutter/lib/features/hashtags/layouts/hashtag_screen.dart:29` | Calls `publicVideoFeedQuery(firestore, ordered: false)` (all 3 filters) | **COMPLIANT** |
