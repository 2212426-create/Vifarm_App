# V2 Security Regression Report (VF-V2-009 — WP2)

> **Run ID (Latest Verification):** `vf_v2_009_20261218T161222Z`
> **Environment:** Firebase Auth + Firestore + Storage Emulators (`firebase-tools@13.35.1`, JDK 21, project `mytiktokclone-f9789`)
> **Suite Result:** **53/53 PASS, 0 FAIL** (`logs/vf_v2_009/security_rules_vf_v2_009_20261218T161222Z.csv`, synced to `FIREBASE_SECURITY_RESULTS.csv`)
> **Rules Integrity Statement:** ZERO Firestore Rules or Storage Rules were loosened to achieve PASS.

---

## 1. Finding R03 — `SEC-08D` (`isPublic == true` Policy Enforcement on `videos`)

### 1.1 Root Cause
In `firebase/firestore.rules` (line 100), read access for public videos was tightened from the legacy fallback `resource.data.get('isPublic', true) == true` to explicit `resource.data.isPublic == true`:

```javascript
// firebase/firestore.rules:99-102 (branch feat/copyright-v2-integration)
allow read: if
  (resource.data.moderationStatus == 'approved' && resource.data.isPublic == true) ||
  isOwner(resource.data.authorId) ||
  isAdminOrModerator();
```

Both `origin/master` (`261cc37`, PR #28/#29 `Trug-Kin/fix/vifarm-mobile-integration`) and **live production `mytiktokclone-f9789`** (Ruleset `80fef021-3324-4059-ae3d-5fa910467960`, updated `2026-12-14T03:10:03Z`, lines 408–412) enforce an even stricter policy requiring BOTH `isPublic == true` AND `status == 'active'`:

```javascript
// live_production_firestore.rules:408-412 & origin/master:firebase/firestore.rules
allow read: if
  (resource.data.moderationStatus == 'approved' && resource.data.get('isPublic', false) == true &&
    resource.data.get('status', '') == 'active') ||
  isOwner(resource.data.authorId) ||
  isAdminOrModerator();
```

As explicitly documented in `origin/master:apps/mobile-flutter/lib/features/video_feed/repositories/video_feed_query.dart`:
> *"Missing legacy access fields are deliberately not assumed public/approved."*

Therefore, the old `SEC-08D` test expectation (`ALLOW` for a non-admin query filtering ONLY `moderationStatus == 'approved'` without `isPublic == true`) was obsolete and contradicted the current security policy.

### 1.2 Full Client Query Audit (`videos` Collection)

Every non-admin Firestore query on `videos` across Flutter (`apps/mobile-flutter/lib/`) and Admin Web (`apps/admin-web/src/`) was audited:

| Surface / File | Query Scope | `feat/copyright-v2-integration` (`d46fc9f` + working tree) | `origin/master` (`261cc37`, PR #28/#29) | Compliance Verdict |
|---|---|---|---|---|
| **Feed (Approved)** `video_repository.dart:142` | Public feed | `.where('moderationStatus', isEqualTo: 'approved').where('isPublic', isEqualTo: true)` *(user uncommitted edit)* | `publicVideoFeedQuery`: `isPublic==true`, `moderationStatus=='approved'`, `status=='active'` | Compliant on working tree & `origin/master` |
| **Feed (For You)** `video_repository.dart:245` | Public feed | `.where('moderationStatus', isEqualTo: 'approved').where('isPublic', isEqualTo: true)` *(user uncommitted edit)* | `publicVideoFeedQuery`: `isPublic==true`, `moderationStatus=='approved'`, `status=='active'` | Compliant on working tree & `origin/master` |
| **Feed (Following)** `video_repository.dart:440` | Public following feed | Missing `.where('isPublic', isEqualTo: true)` on `d46fc9f` | Fixed via `publicVideoFeedQuery(authorIds: ...)` (`isPublic==true`, `status=='active'`) | **Gap on `d46fc9f`**, already fixed on `origin/master` |
| **Profile (Other User)** `profile_repository.dart:144-147` | Public user profile | Missing `.where('isPublic', isEqualTo: true)` on `d46fc9f` | Fixed: `isPublic==true`, `moderationStatus=='approved'`, `status=='active'` | **Gap on `d46fc9f`**, already fixed on `origin/master` |
| **Profile (Own Videos)** `profile_repository.dart:108,141,216` & `firebase_copyright_service.dart:190` | Owner dashboard | `.where('authorId', isEqualTo: uid)` | `.where('authorId', isEqualTo: uid)` | Compliant (`isOwner(resource.data.authorId)`) |
| **Search (Videos & Tags)** `search_repository.dart:42,89,120` | Public search | Missing `.where('isPublic', isEqualTo: true)` on `d46fc9f` | Fixed: `isPublic==true`, `status=='active'`, `moderationStatus=='approved'` | **Gap on `d46fc9f`**, already fixed on `origin/master` |
| **Hashtag List** `hashtag_screen.dart:15` | Public hashtag feed | Missing `.where('isPublic', isEqualTo: true)` on `d46fc9f` | Fixed via `hashtagVideosProvider` (`isPublic==true`, `status=='active'`) | **Gap on `d46fc9f`**, already fixed on `origin/master` |
| **Legacy Hashtag Fixer** `legacy_hashtag_fixer.dart:23` | Legacy migration | `.where('moderationStatus', isEqualTo: 'approved')` (caught by `try/catch`) | Legacy helper | Non-blocking legacy helper; cannot write other users' docs |
| **Single Doc Reads** `video_share_card.dart:73`, `saved_techniques_repository.dart:42`, `single_video_screen.dart:59` | Doc `get()` | `.doc(videoId).get()` | `.doc(videoId).get()` | Compliant (Rules enforce per-doc `read`) |
| **Admin Web** `Moderation.tsx:154`, `Dashboard.tsx:134`, `firebaseModeration.ts`, `Reports.tsx` | Staff moderation | `collection(db, 'videos')` | Unchanged | Compliant (`isAdminOrModerator()`) |

**Scope Decision (Zero Teammate Conflict):** Because `origin/master` (`261cc37`, PR #28/#29) already migrated all Flutter public queries (`Feed`, `Following`, `Profile`, `Search`, `Hashtag`) to the unified `isPublic == true && moderationStatus == 'approved' && status == 'active'` contract matching live production Rules, we did **NOT** create conflicting duplicate edits in `apps/mobile-flutter` on `feat/copyright-v2-integration` prior to branch reconciliation. When `feat/copyright-v2-integration` is rebased/merged with `origin/master` (post-review), all 4 Flutter public queries automatically inherit the production-compliant queries.

### 1.3 Regression Test Resolution (`firebase/tests/test_security_rules.py`)
- Updated **`SEC-08D`** expected behavior to **`DENY` (HTTP 403)** with clear rationale: a query filtering only `moderationStatus == 'approved'` (omitting `isPublic == true`) MUST be denied.
- Added **`SEC-08E`** regression test: seeds `videos/vid_approved_private_a` (`moderationStatus: 'approved'`, `isPublic: false`) and asserts that another authenticated user (`creator_b`) receives **`DENY` (HTTP 403)**.
- Verified **`SEC-08C`** (`moderationStatus == 'approved'` AND `isPublic == true`) continues to return **`ALLOW` (HTTP 200)**.

---

## 2. Finding R04 — `SEC-23` (Firebase Storage Rules & Upload Flow Audit)

### 2.1 Production Upload Architecture Audit
- **`apps/mobile-flutter/lib/core/constants/app_constants.dart:61-63`:**
  ```dart
  static const bool useFirebaseStorage = bool.fromEnvironment(
    'USE_FIREBASE_STORAGE',
    defaultValue: false,
  );
  ```
- **Live Firebase Project (`mytiktokclone-f9789`)** is on the **Spark Plan** (`storageAvailable: false`, `storageBucket: null`, verified by `firebase-doctor`).
- **Active Video Upload Flow:** `firebase_copyright_service.dart:58-78` and `:322-345` branch on `AppConstants.useFirebaseStorage`. With `false` (production default), 100% of video uploads and replacements go through **Cloudinary** (`UploadRepository.uploadVideoToCloudinary`, unsigned preset `dbxinpidm`/`toptopclone`).
- **Remaining Legacy `FirebaseStorage` References in Flutter:** `firebase_copyright_service.dart` (behind `if (AppConstants.useFirebaseStorage)` flag for future Blaze migration), `main_emulator.dart` (local Emulator QA only), and non-video legacy image helpers (`profile_repository.dart`, `product_repository.dart`, `store_repository.dart`, `create_group_bottom_sheet.dart`).

### 2.2 Root Cause of `SEC-23` HTTP 403 in Storage Emulator
Controlled Emulator diagnostics (`logs/vf_v2_009/diag_sec23.py` and `diag_sec23_v2.py`) proved that `firebase/storage.rules` (lines 13–26) was **NOT broken**:
1. The prior test called `POST http://127.0.0.1:9199/v0/b/{bucket}/o?name=videos/pending/{uid}/test.mp4` with raw bytes (non-resumable). In `firebase-tools@13.35.1` Storage Emulator, non-resumable POST to `/v0/b/.../o` does not populate `request.resource.size` / `request.resource.contentType`, causing `request.resource != null && request.resource.contentType.matches('video/.*')` to fail with HTTP 403.
2. Testing `/upload/storage/v1/b/{bucket}/o?uploadType=media` revealed that GCS v1 upload endpoints **bypass** Firebase Storage Rules in the Emulator (returning HTTP 200 even on forbidden `videos/public/evil.mp4`, which immediately failed `SEC-25` and caught the bypass!).
3. Using the real **Firebase Client SDK Resumable Upload Protocol** (`POST /v0/b/{bucket}/o?name=...` with `X-Goog-Upload-Protocol: resumable`, `X-Goog-Upload-Command: start`, `X-Goog-Upload-Header-Content-Type: video/mp4`, followed by `PUT X-Goog-Upload-URL` with `X-Goog-Upload-Command: upload, finalize`) enforces `firebase/storage.rules` accurately:
   - **`SEC-23`** (owner upload to `videos/pending/{uid}/test.mp4`): **ALLOW (HTTP 200)**
   - **`SEC-24`** (other user reading `videos/pending/{uid}/test.mp4`): **DENY (HTTP 403)**
   - **`SEC-25`** (client upload to `videos/public/evil.mp4`): **DENY (HTTP 403)**

### 2.3 Classification
- `SEC-23`, `SEC-24`, `SEC-25` are retained (NOT deleted, NOT skipped) and now execute against the genuine Firebase SDK Resumable Upload protocol in Storage Emulator, clearly tagged as **legacy/Blaze Storage rules** since Spark production currently uses Cloudinary (`useFirebaseStorage = false`).

---

## 3. Summary of Verified Security Gates (`vf_v2_009_20261218T161222Z`)

| Gate Group | Count | Result | Evidence |
|---|---:|---|---|
| `firestore.videos` & `firestore.queries` (`SEC-01`..`SEC-08E`) | 12 | **12/12 PASS** | `SEC-08C` ALLOW 200, `SEC-08D` DENY 403, `SEC-08E` DENY 403 |
| `firestore.jobs/results/fingerprints/summaries/queue/requests/compat/protected/admin` (`SEC-09`..`SEC-22`) | 14 | **14/14 PASS** | Strict server/admin write isolation |
| `storage.rules` (`SEC-23`..`SEC-25`) | 3 | **3/3 PASS** | Resumable upload protocol; zero rules loosened |
| `firestore.restricted/appeals/audit/replacement` (`SEC-26`..`SEC-38`) | 17 | **17/17 PASS** | Auto-Hold, Appeal, Replace (`assetVersion + 1`), Immutable Audit |
| `firestore.evidence_v2` & `firestore.system_config` (`SEC-V2-01`..`SEC-V2-07`) | 7 | **7/7 PASS** | Uploader/other user denied; Admin read-only evidence & mode switch |
| **Total** | **53** | **53/53 PASS (0 FAIL)** | `logs/vf_v2_009/security_rules_vf_v2_009_20261218T161222Z.csv` |
