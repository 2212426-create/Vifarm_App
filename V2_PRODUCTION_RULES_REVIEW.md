# V2 Production Firestore Rules Review (VF-V2-009-R1 — WP2)

> **Project:** `mytiktokclone-f9789`
> **Live Re-Fetch Run ID:** `vf_v2_009_r1_20261218T162634Z`
> **Deployment Status:** **NOT DEPLOYED — AWAITING EXPLICIT USER APPROVAL**

---

## 1. Live Production Ruleset Verification & Drift Check

Re-fetching `https://firebaserules.googleapis.com/v1/projects/mytiktokclone-f9789/releases` right before preparing this review confirmed **ZERO drift** since Phase 1:

| Property | Phase 1 Value | R1 Re-Fetch Value (`vf_v2_009_r1_20261218T162634Z`) | Status |
|---|---|---|---|
| Release Name | `projects/mytiktokclone-f9789/releases/cloud.firestore` | `projects/mytiktokclone-f9789/releases/cloud.firestore` | MATCH |
| Active Ruleset ID | `80fef021-3324-4059-ae3d-5fa910467960` | `80fef021-3324-4059-ae3d-5fa910467960` | MATCH |
| Ruleset `createTime` / `updateTime` | `2026-12-14T03:10:01Z` / `2026-12-14T03:10:03Z` | `2026-12-14T03:10:01Z` / `2026-12-14T03:10:03Z` | UNCHANGED |
| Line Count | `1,217` | `1,217` | UNCHANGED |
| LF-Normalized SHA-256 | `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6` | `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6` | **ZERO DRIFT** |
| Rollback Backup Saved | `logs/vf_v2_009/live_production_firestore.rules` | `logs/vf_v2_009_r1/live_production_firestore_backup_vf_v2_009_r1_20261218T162634Z.rules` | VERIFIED |

---

## 2. Hardening Applied in R1 (Narrowing `system_config` Permissions)

Phase 1 proposed a broad wildcard `match /system_config/{docId} { allow read: if isAdminOrModerator(); allow write: if isAdmin(); }`. Per **WP2**, this has been hardened to eliminate wildcard exposure and strictly protect Worker-managed heartbeat/status fields:

1. **Zero Wildcard Exposure (`system_config`):** Replaced `match /system_config/{docId}` with two explicit single-document paths:
   - `match /system_config/copyright_worker` (Admin mode override)
   - `match /system_config/copyright_worker_status` (Worker-managed heartbeat/health)
   Any other document under `system_config/*` is **DENIED by default** even for Admins (`PROD-WILD-01`, `PROD-WILD-02`).
2. **Strict Mode & Key Allowlist on `system_config/copyright_worker`:**
   - Only `isAdmin()` (active, non-banned `role == 'admin'`) may `create` or `update`.
   - `affectedKeys().hasOnly(['processingMode', 'updatedBy', 'updatedByUid', 'updatedAtMs'])` — blocks injecting any heartbeat/status/unknown fields (`PROD-CFG-04`).
   - `processingMode in ['V1_ONLY', 'V2_SHADOW', 'V2_ASSISTED_REVIEW']` — blocks invalid/unknown modes (`PROD-CFG-03`).
   - `updatedByUid == request.auth.uid && updatedAtMs is int` — prevents actor spoofing (`PROD-CFG-05`).
   - `allow delete: if false;` — prevents accidental deletion (`PROD-CFG-09`).
3. **Worker-Managed Heartbeat Protection (`system_config/copyright_worker_status`):**
   - `allow read: if isAdminOrModerator();`
   - `allow write: if false;` — **even Admin clients cannot modify or delete** Worker heartbeat/status; ONLY the backend Worker (via IAM Admin SDK) writes it (`PROD-HB-03`, `PROD-HB-04`).
4. **Overlap & Wildcard Audit on All 1,217 Base Lines:**
   - Scanned all 1,217 lines of Ruleset `80fef021` for `system_config`, `copyright_evidence`, `{allPaths=**}`, or `{document=**}`: **0 matches / 0 overlapping rules** (the only recursive wildcard in base rules is scoped inside `match /user_interests/{userId} { match /{allSubcollections=**} ... }`).

---

## 3. Exact Minimal Additive Diff (+29 Lines, 0 Base Lines Deleted/Modified)

Base: `logs/vf_v2_009_r1/live_production_firestore_backup_vf_v2_009_r1_20261218T162634Z.rules` (LF SHA-256 `8167d19e4fa27fbe03d607ca6e9092963f99ca1e6b8eeb08c098383985c42dc6`, `1,217` lines)
Proposed: `logs/vf_v2_009_r1/proposed_production_firestore_r1.rules` (LF SHA-256 `632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4`, `1,246` lines)

```diff
--- live_production_firestore.rules (ruleset 80fef021, 1217 lines)
+++ proposed_production_firestore_r1.rules (+29 lines narrowed Copyright V2)
@@ -1111,6 +1111,35 @@
       allow read: if isAdminOrModerator() || (isSignedIn() && resource.data.get('authorId', '') == request.auth.uid);
       allow write: if false;
     }
+    // Copyright V2 versioned evidence (Admin/Moderator read-only; Worker writes via Admin SDK)
+    match /copyright_evidence_v2/{evidenceId} {
+      allow read: if isAdminOrModerator();
+      allow write: if false;
+    }
+    // Copyright Worker mode override (narrowed to single doc, Admin-only, strict 3-mode allowlist; protects worker-managed heartbeat)
+    match /system_config/copyright_worker {
+      allow read: if isAdminOrModerator();
+      allow create: if isAdmin() &&
+        request.resource.data.keys().hasOnly([
+          'processingMode', 'updatedBy', 'updatedByUid', 'updatedAtMs'
+        ]) &&
+        request.resource.data.processingMode in ['V1_ONLY', 'V2_SHADOW', 'V2_ASSISTED_REVIEW'] &&
+        request.resource.data.updatedByUid == request.auth.uid &&
+        request.resource.data.updatedAtMs is int;
+      allow update: if isAdmin() &&
+        request.resource.data.diff(resource.data).affectedKeys().hasOnly([
+          'processingMode', 'updatedBy', 'updatedByUid', 'updatedAtMs'
+        ]) &&
+        request.resource.data.processingMode in ['V1_ONLY', 'V2_SHADOW', 'V2_ASSISTED_REVIEW'] &&
+        request.resource.data.updatedByUid == request.auth.uid &&
+        request.resource.data.updatedAtMs is int;
+      allow delete: if false;
+    }
+    // Copyright Worker live heartbeat & health snapshot (Admin/Moderator read-only; Worker Admin SDK writes only)
+    match /system_config/copyright_worker_status {
+      allow read: if isAdminOrModerator();
+      allow write: if false;
+    }
 
     // 21. Copyright Appeals & Immutable Moderation Audit Logs (WP3/WP4)
     match /copyright_appeals/{appealId} {
```

---

## 4. Security Verification on FULL 1,246-Line Proposed Production Ruleset

Executed `firebase/tests/test_production_rules_v2.py` directly against `logs/vf_v2_009_r1/proposed_production_firestore_r1.rules` in Firebase Auth + Firestore Emulators (`firebase-tools@13.35.1`, JDK 21):

- **Run ID:** `vf_v2_009_r1_20261218T163135Z`
- **Raw CSV:** `V2_PRODUCTION_SECURITY_RESULTS.csv` (archived copy: `logs/vf_v2_009_r1/production_security_vf_v2_009_r1_20261218T163135Z.csv`)
- **Result:** **`42/42 PASS, 0 FAIL`**

| Category | Gates | Passed | Key Assertions Verified |
|---|---:|---:|---|
| `prod.videos` & `prod.queries` (`PROD-VID-01..11`) | 11 | **11/11** | 3-filter feed query ALLOW; 2-filter/1-filter DENY; private/deleted/pending/restricted isolation; tombstone delete policy |
| `prod.results/protected/audit` (`PROD-CORE-01..06`) | 6 | **6/6** | Live `analysis_results` admin/mod-only read; `protected_sources` admin write; immutable `moderation_audit_logs` |
| `v2.evidence` (`PROD-V2-01..08`) | 8 | **8/8** | Guest/uploader/other/banned-admin DENY; active mod/admin read ALLOW; client write/delete DENY |
| `v2.system_config` (`PROD-CFG-01..11`) | 11 | **11/11** | User/mod write DENY; invalid mode DENY; heartbeat field injection DENY; spoofed UID DENY; valid `V1_ONLY`/`V2_SHADOW`/`V2_ASSISTED_REVIEW` ALLOW; delete DENY |
| `v2.heartbeat` & `v2.no_wildcard` (`PROD-HB-01..04`, `PROD-WILD-01..02`) | 6 | **6/6** | Worker status read-only for staff, write DENY even for admin; arbitrary `system_config/*` DENY even for admin |
| **Total** | **42** | **42/42 PASS** | **0 FAIL, 0 rules loosened** |
