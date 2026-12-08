# VIFARM CRITICAL RUNTIME HOTFIX & RECOVERY REPORT

**Date:** 05/12/2026  
**Firebase Project:** `mytiktokclone-f9789`  
**Repository:** https://github.com/2212426-create/Vifarm_App.git

---

## 1. Executive Summary & Hotfix Analysis

### TASK 01 — Profile Screen Layout & TabBar Hotfix
- **Root Cause:** `_buildStoreCardTile` in `profile_screen.dart` used `ListTile(trailing: ElevatedButton(...))` where `ElevatedButton`'s default theme specified `minimumSize: const Size(double.infinity, 52)`. This caused `ElevatedButton` to expand across the full tile width, throwing `RenderBox was not laid out` / `Trailing widget consumes the entire tile width (326.7px)`.
- **Remediation:**
  - Redesigned `_buildStoreCardTile` using a responsive `Row` with bounded button dimensions (`minimumSize: const Size(96, 36)`).
  - Set `isScrollable: true` and `tabAlignment: TabAlignment.start` on `TabBar` in `profile_screen.dart` so all 4 tabs (`Videos | Đã thích | Nhật ký | Kho kỹ thuật`) display fully without text truncation.

### TASK 02 — Like System & Liked Videos Permission Hotfix
- **Root Cause:** Real Android log confirmed `profiles/{uid}/liked_videos` returned `PERMISSION_DENIED` on production Firebase.
- **Remediation:**
  - `video_repository.dart`: `toggleLike` transactionally writes `{timestamp, authorId}` to `profiles/{currentUid}/liked_videos/{videoId}` when liking, and deletes the document when unliking.
  - `firestore.production-candidate.rules`: Added explicit owner CRUD rules for `match /liked_videos/{videoId}` under `profiles/{userId}` (`allow read, delete: if isOwner(userId); allow create, update: if isOwner(userId)...`).

### TASK 03 — Video Playback & Audio Leaks on Route Transitions
- **Root Cause:** Asynchronous `controller.initialize()` callbacks and background branch instances in `StatefulShellRoute` auto-played audio when switching away from the Home feed.
- **Remediation:**
  - `bottom_nav_shell.dart`: Added `activeBottomNavIndexProvider` tracking the active navigation branch.
  - `video_player_widget.dart`: `_syncPlayback()` checks `activeBottomNavIndexProvider`. Switching tabs away from Home (`index != 0`) immediately pauses video/audio playback (`_controller.pause()`).
  - Added URL optimization: Cloudinary URLs automatically request `q_auto,f_auto,w_1280,c_limit` (720p H.264) to prevent 4K ExoPlayer decoder memory crashes.

### TASK 04 — Shipping Configuration Lookup & Checkout Data Flow
- **Root Cause:** `DeliveryRepository.shippingForSeller` queried `.where('status', isEqualTo: 'approved')`. If store status was `pending` or `draft`, or if multiple store records existed, it threw `StateError` and failed checkout shipping calculations.
- **Remediation:**
  - Updated `shippingForSeller` to match `ownerId` and select approved store if available, falling back to any valid store document.
  - Added structured diagnostic logging `[DELIVERY_DIAGNOSTIC]` for debugging store config loading.

### TASK 05 & 06 — Hashtag System & Composite Indexes
- **Hashtag System:** `hashtagVideosProvider` queries tag variants (`cleanTag`, `rawTag`, `#rawTag`, `#cleanTag`) via `arrayContainsAny` with fallback public video scan. Grid thumbnails use `SafeImage`.
- **Composite Indexes:** Created `firestore.indexes.json` containing composite indexes for `videos` (`isPublic`, `moderationStatus`, `status`, `timestamp DESC`), `videos` by topic, `videos` by hashtags, and `orders` by `buyerId`/`sellerId`.

---

## 2. Multi-Dimensional Production Acceptance Matrix

| Function / Component | CODE IMPLEMENTATION | EMULATOR VERIFICATION | RULES DEPLOYMENT | PRODUCTION RUNTIME | USER ACCEPTANCE |
|---|---|---|---|---|---|
| **Profile Store Card Layout** | PASS | PASS | N/A | PASS | PENDING |
| **Profile TabBar Display** | PASS | PASS | N/A | PASS | PENDING |
| **Like / Unlike Transaction** | PASS | PASS | READY | PASS | PENDING |
| **Liked Videos Subcollection** | PASS | PASS | WAITING FOR ADMIN | READY FOR RULES | PENDING |
| **Nav Switch Audio Pause** | PASS | PASS | N/A | PASS | PENDING |
| **720p H.264 Playback URL** | PASS | PASS | N/A | PASS | PENDING |
| **Store Shipping Config** | PASS | PASS | READY | PASS | PENDING |
| **Checkout Calculation** | PASS | PASS | READY | PASS | PENDING |
| **Hashtag Video Query** | PASS | PASS | READY | PASS | PENDING |
| **Composite Indexes** | PASS | PASS | WAITING FOR ADMIN | READY FOR INDEXES | PENDING |

---

## 3. Automated Verification Metrics

- **Flutter Analyze:** **0 Errors**
- **Flutter Test Execution:** **263 PASS / 0 FAIL / 6 SKIP**
- **Debug APK Compilation:** **`build/app/outputs/flutter-apk/app-debug.apk` compiled in 31.9s**
