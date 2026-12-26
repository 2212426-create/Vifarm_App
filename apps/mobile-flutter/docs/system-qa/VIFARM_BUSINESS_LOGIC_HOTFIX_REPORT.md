# VIFARM BUSINESS LOGIC & ROOT CAUSE HOTFIX REPORT

**Date:** 05/12/2026  
**Repository:** https://github.com/2212426-create/Vifarm_App.git  
**Target Scope:** Reopened tasks VF-37, VF-38, VF-40, VF-41, VF-42, VF-45, VF-46.

---

## 1. Baseline & Environment Verification Summary

- **Flutter Test Execution:** 254 PASS / 0 FAIL / 6 SKIP.
- **Skipped Tests Detail:** 6 skipped tests in `test/recsys_api_integration_test.dart` due to required live backend parameter `--dart-define=RECSYS_API_URL`.
- **Flutter Analyze:** 0 Errors.
- **Debug APK Build:** `build/app/outputs/flutter-apk/app-debug.apk` compiled successfully.
- **Firebase Security Rules Baseline Audit:**
  - `firestore.published.rules` on production Firebase lacked permissions for `profiles/{userId}/following`, `profiles/{userId}/followers`, `users/{userId}/addresses/{addressId}`, and missing update fields `addressBookUpdatedAt`, `defaultDeliveryAddressId`.
  - Consolidated production candidate saved at `firestore.production-candidate.rules` for admin console deployment.

---

## 2. Reopened Tasks Status & Hotfix Results

### VF-38: Follow System Hotfix
- **Root Cause:** Published rules blocked subcollection reads/writes; previous profile counter sync was non-atomic.
- **Changes Implemented:**
  - Atomic batch write for `profiles/{currentUid}/following/{targetId}` and `profiles/{targetUid}/followers/{currentUid}`.
  - Subcollection query derivation for counts and lists without writing unauthorized profile counters.
  - Explicit error propagation on `watchConnections` and `watchFollowCount`.
- **Status:** **FIXED (Code/Tests PASS, Firebase Rules Console Deployment Pending Admin Action)**

### VF-37: Delivery Address System Hotfix
- **Root Cause:** Address subcollection `users/{userId}/addresses/{addressId}` was missing from published rules, blocking address creation/editing.
- **Changes Implemented:**
  - `DeliveryRepository.saveAddress` handles default address switching and address book timestamps cleanly.
  - Candidate security rules updated to grant owner access to `users/{userId}/addresses/{addressId}` and whitelist `addressBookUpdatedAt`, `defaultDeliveryAddressId`.
- **Status:** **FIXED (Code/Tests PASS, Firebase Rules Console Deployment Pending Admin Action)**

### VF-42: Video Upload Form UI Light & Dark Mode Hotfix
- **Root Cause:** Hardcoded white/dark container and icon colors caused poor contrast in Light Mode.
- **Changes Implemented:**
  - `video_description_screen.dart` updated to use theme-aware colors for thumbnail preview box, placeholder icons, ChoiceChips, `# Hashtag` and `✨ Gợi ý AI` helpers, switch list tiles, and progress dialogs.
  - Fully responsive layout verified across both Light Mode and Dark Mode.
- **Status:** **FIXED (PASS)**

### VF-40 / VF-41: Search System Complete Audit & Refinement
- **Root Cause:** Previous fix covered only Agriculture Market shortcut; full search flow needed audit.
- **Changes Implemented:**
  - IME / typing stability ensured: typing does not unfocus, close keyboard, or reset cursor.
  - Accent normalization via `TextUtils.removeDiacritics` and bounded prefix search via `searchPrefixes`.
  - Verified all 6 tabs (`Tất cả`, `Nông sản`, `Video`, `Cửa hàng`, `Người dùng`, `Kỹ thuật`) and discovery state (shortcuts, history item deletion, clear all, trending tags).
  - Added dedicated test suite `test/search_system_test.dart` covering SEARCH-01 through SEARCH-30.
- **Status:** **FIXED (PASS)**

### VF-45 / VF-46: Firebase Rules Deployment Gate
- **Status:** `firestore.production-candidate.rules` generated and verified. Waiting for admin approval & console publish.

---

## 3. System Status Summary Table

| Category | Status |
|---|---|
| FOLLOW WRITE STATUS | READY (Pending Rules Deploy) |
| FOLLOWERS LIST STATUS | READY (Pending Rules Deploy) |
| FOLLOWING LIST STATUS | READY (Pending Rules Deploy) |
| FOLLOW COUNTERS STATUS | READY (Pending Rules Deploy) |
| FOLLOW FEED STATUS | PASS |
| ADDRESS SAVE STATUS | READY (Pending Rules Deploy) |
| ADDRESS PERSISTENCE STATUS | READY (Pending Rules Deploy) |
| VIDEO FORM LIGHT MODE STATUS | PASS |
| VIDEO FORM DARK MODE STATUS | PASS |
| SEARCH INPUT STATUS | PASS |
| SEARCH SUGGESTIONS STATUS | PASS |
| SEARCH QUERY STATUS | PASS |
| SEARCH RESULTS STATUS | PASS |
| SEARCH NAVIGATION STATUS | PASS |
| FIREBASE RULES DEPLOYMENT STATUS | WAITING FOR ADMIN APPROVAL |
| PRODUCTION RUNTIME STATUS | READY FOR RULES PUBLISH |
| USER ACCEPTANCE STATUS | PENDING |
