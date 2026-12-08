# Follow Rules diff / Publish / rollback

Baseline: `firestore.published.rules` is the complete content supplied by the user as Published for **mytiktokclone-f9789 / (default)**. It is not copied from the unsafe root repository policy. The original file is immutable in this task; UTF-8, no BOM. No deployment has been performed.

## Changes confined to Social Graph / public Feed

1. Add `profiles/{userId}/following/{targetId}` and `profiles/{userId}/followers/{actorId}`. Parent `allow read` did not cover these paths. The Flutter and legacy Android sources use these paths, not `users/...` or root `/following`.
2. Reads: signed-in owner, or a signed-in viewer when BOTH existing users/profiles documents are non-private. Missing private flags retain the existing model's public-profile default; either flag `true` blocks outsiders. Being a follower does not grant access to a private graph or video. No new PII document read grant is added.
3. Writes: active authenticated actor only; target account/profile must exist and not be banned; self/sentinel forbidden. Payload must be exactly `{userID: counterpartUid}`. `getAfter` validates the reciprocal document. Deletion requires reciprocal absence via `existsAfter`. One-sided writes, third-party impersonation and arbitrary metadata fail. Legacy one-sided edges can be repaired only into a consistent pair by their legitimate actor; no migration/delete is executed.
4. Counters: **no new write grant** to users/profiles. Flutter derives counts from authoritative relation documents. `syncFollowCounts` now returns server-query counts and never writes profiles. Repeated writes stay one deterministic edge; repeated unfollow stays zero. Stored legacy counters are not backfilled and must not be treated as authoritative by older clients/Admin views. Retire/update sequential legacy Android clients before rollout: their two independent writes are intentionally rejected.
5. Public-video read branch: approved AND explicit public AND active. Owner/staff access and all video mutation/moderation/copyright branches stay unchanged. This closes direct hidden/inactive/deleted/missing-flag public reads; current Flutter queries already prove these predicates. Old content without these explicit fields is not silently approved or migrated.
6. Root `/following/{id}`: no supported source client uses it as graph. Preserve documents and existing read access; deny client writes. Do not invent ownership fields for an unverified legacy schema. This hotfix does not certify unrelated baseline security permissions.

## Rule lookup budget

Each social create/update uses at most 6 explicit document access calls per write before caching (actor exists/get, target profile exists, target user exists/get, mirror getAfter), 12 across the 2-write transaction: within 10 per write / 20 per multi-document request. Owner reads short-circuit without parent lookups; public graph readers require at most 4 exists/get calls. No unrestricted profile counter writes are used to avoid these limits. Real Android SDK transactions and concurrent/idempotent cases were tested on the official Emulator.

## Files and evidence

- Original / rollback: [firestore.published.rules](firestore.published.rules).
- Complete candidate to Publish: [firestore.follow-hotfix.rules](firestore.follow-hotfix.rules).
- Full baseline vs candidate Emulator suite: [86 results](docs/system-qa/evidence/follow-hotfix/rules-results.json).
- Actual Flutter repositories and Follow UI through FlutterFire SDK on Android, two local Auth Emulator users: [SDK log](docs/system-qa/evidence/follow-hotfix/android-sdk-emulator.log). This is not production acceptance. The initial SDK runner reused the main appId and Flutter cleanup uninstalled ViFarm; reinstall currently needs device approval. The runner now requires a separate com.example.vifarm_follow_qa host and --no-uninstall. Isolated rerun is NOT RUN; see [incident/report](docs/system-qa/FOLLOW_SYSTEM_HOTFIX_REPORT.md).
- Hashes: [rules manifest](docs/system-qa/evidence/follow-hotfix/rules-manifest.json).

## Publish manually — Admin approval required

1. Open Firebase Console → **mytiktokclone-f9789** → **Firestore Database** → select **(default)** → **Rules**.
2. Export/copy the currently Published editor content with timestamp/version as a separate backup. Compare it to `firestore.published.rules`; if Console changed since the supplied snapshot, STOP and merge/retest instead of overwriting new work.
3. Review the diff below, especially graph privacy, retiring sequential legacy clients, root-write closure and strict public-video fields. Do not use root `firestore.rules` or the old fragment fixtures.
4. After Admin approval, replace the editor with the ENTIRE `firestore.follow-hotfix.rules` file. Use Rules Playground for quick sanity checks, then **Publish**. Emulator verification already covers the complete candidate, not just a pasted fragment.
5. Record Publish time/version and confirm back to the developer. Rules propagation must complete; close/reopen the app to restart denied listeners. No Index deploy, DB reset or Blaze upgrade is needed for this patch. Existing recency-index fallback remains a separate concern.
6. Provide two authorized test accounts and the exact allowed Follow write scope. Only then run F01–F20 on the newly installed app against real Firebase and collect server-source reads. Never use Admin SDK as evidence for client rights.

## Rollback

If the reviewed rollout causes regression: restore the exact pre-Publish backup/version through the same Console Rules editor and Publish it; record the restored version. `firestore.published.rules` is the rollback snapshot only if it still matches that pre-Publish backup. This restores the prior policy, including the known Follow denial; it is not a data repair. New relation pairs are preserved, no collection or users are deleted. If a prior APK backup is available, client APK rollback requires reinstalling that saved APK with `adb install -r`, never clearing app data. Stop test writes and provide the failing path/code for a scoped follow-up.

## Exact unified diff

```diff
--- firestore.published.rules
+++ firestore.follow-hotfix.rules
@@ -22,6 +22,26 @@
 
     function isAdminOrModerator() {
       return hasStaffRole(['admin', 'moderator']);
+    }
+
+    // Social graph: relation documents are authoritative; never write profile counters.
+    function activeFollower() {
+      return isSignedIn() &&
+        exists(/databases/$(database)/documents/users/$(request.auth.uid)) &&
+        get(/databases/$(database)/documents/users/$(request.auth.uid)).data.get('status', 'active') != 'banned';
+    }
+
+    function canReadConnections(userId) {
+      return isSignedIn() && (isOwner(userId) || (
+        exists(/databases/$(database)/documents/users/$(userId)) &&
+        exists(/databases/$(database)/documents/profiles/$(userId)) &&
+        get(/databases/$(database)/documents/users/$(userId)).data.get('isPrivate', false) == false &&
+        get(/databases/$(database)/documents/profiles/$(userId)).data.get('isPrivate', false) == false
+      ));
+    }
+
+    function validFollowData(data, uid) {
+      return data.keys().hasOnly(['userID']) && data.userID == uid;
     }
 
     // 1. Users collection - protect PII (email, phone, birthdate)
@@ -97,7 +117,8 @@
     // 3. Videos collection — strict moderation & copyright isolation
     match /videos/{videoId} {
       allow read: if
-        (resource.data.moderationStatus == 'approved' && resource.data.get('isPublic', true) == true) ||
+        (resource.data.moderationStatus == 'approved' && resource.data.get('isPublic', false) == true &&
+          resource.data.get('status', '') == 'active') ||
         isOwner(resource.data.authorId) ||
         isAdminOrModerator();
 
@@ -202,6 +223,33 @@
     match /profiles/{userId} {
       allow read: if true;
 
+      // Parent read permission does not apply to these subcollections.
+      match /following/{targetId} {
+        allow get, list: if canReadConnections(userId);
+        allow create, update: if activeFollower() && isOwner(userId) &&
+          targetId != userId && targetId != 'dump' && userId != 'dump' &&
+          exists(/databases/$(database)/documents/profiles/$(targetId)) &&
+          exists(/databases/$(database)/documents/users/$(targetId)) &&
+          get(/databases/$(database)/documents/users/$(targetId)).data.get('status', 'active') != 'banned' &&
+          validFollowData(request.resource.data, targetId) &&
+          validFollowData(getAfter(/databases/$(database)/documents/profiles/$(targetId)/followers/$(userId)).data, userId);
+        allow delete: if activeFollower() && isOwner(userId) &&
+          !existsAfter(/databases/$(database)/documents/profiles/$(targetId)/followers/$(userId));
+      }
+
+      match /followers/{actorId} {
+        allow get, list: if canReadConnections(userId);
+        allow create, update: if activeFollower() && isOwner(actorId) &&
+          actorId != userId && actorId != 'dump' && userId != 'dump' &&
+          exists(/databases/$(database)/documents/profiles/$(userId)) &&
+          exists(/databases/$(database)/documents/users/$(userId)) &&
+          get(/databases/$(database)/documents/users/$(userId)).data.get('status', 'active') != 'banned' &&
+          validFollowData(request.resource.data, actorId) &&
+          validFollowData(getAfter(/databases/$(database)/documents/profiles/$(actorId)/following/$(userId)).data, userId);
+        allow delete: if activeFollower() && isOwner(actorId) &&
+          !existsAfter(/databases/$(database)/documents/profiles/$(actorId)/following/$(userId));
+      }
+
       match /watched_videos/{videoId} {
         allow read, delete: if isOwner(userId);
         allow create, update: if isOwner(userId) &&
@@ -433,7 +481,9 @@
     // 19. Following relationship
     match /following/{id} {
       allow read: if true;
-      allow write: if isSignedIn();
+      // No supported client uses this legacy root as the social graph.
+      // Preserve documents/reads; stop arbitrary authenticated writes.
+      allow write: if false;
     }
 
     // 20. Copyright Analysis & Moderation (Server/Admin only)
```
