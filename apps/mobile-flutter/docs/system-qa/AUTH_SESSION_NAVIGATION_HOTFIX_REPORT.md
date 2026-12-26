# Auth, session and navigation hotfix ? 2026-12-05

This is a scoped implementation and verification report, not production acceptance. Firebase project remains `mytiktokclone-f9789`, Firestore `(default)`, Spark. CloudinaryMediaService is unchanged. Transaction backend and private media remain BLOCKED. No Rules/Indexes deployment, production migration, account deletion, app uninstall, data clear, Word edit or Git commit/push/merge was performed.

## Version and Published policy verification

HEAD: `1b6c583efc876bca4da4321e6089a10ff900ff4c`. Existing extensive uncommitted work was inspected and preserved. The named reports and Rules files exist under `apps/mobile-flutter`; root `firebase.json` still targets a different repository policy and must not be used for deployment of this candidate.

Initially installed APK SHA256 `f944c68022b3e4b78d78a40d6f1f5854c58a4d27f49c125ca5054b5c05905a51` matched the previous delivered debug APK. Thus the old-APK hypothesis was checked, not assumed. Package `com.example.toptop_flutter`, version `1.0.0+1`, debug. Final APK/build/install identity is recorded in [manifest](evidence/auth-session/manifest.json). Android: Xiaomi 24069RA21C, API 36, wireless ADB authorized.

`firestore.published.rules` remains the unmodified user-supplied Console snapshot, SHA256 `492df2bd5c905ac3eb1af2861cfe421cfba83135110b7844cc9def8e9a5f8c87`. `firestore.follow-hotfix.rules` remains unchanged, SHA256 `73d66fa63b2b54c3e23c974d3eaa821913900088ce46c00b89c33ee14ca830e8`. The live-current Published version has not been independently fetched; there is no authenticated Firebase CLI configuration on this machine and no Admin confirmation was received. This is a deployment/drift-verification blocker, not missing source Rules. The proposed complete policy is **firestore.auth-session-hotfix.rules**, built from the supplied snapshot plus the reviewed Follow patch and the narrowly scoped additions below. Do not assume either candidate is deployed.

## Findings and actual failures

| Reported issue | Confirmed findings | Limits of production diagnosis |
|---|---|---|
| Login permission-denied | Original Google/new-email bootstrap writes `profiles/{uid}`; supplied Published policy has no create/update grant at that document. Old Google flow may create `users/{uid}` then fail creating profile, leaving a valid Firebase identity and partial bootstrap. Existing email flow checked only account status and never required a usable profile. | Existing-account email `users/{uid}` reads are allowed by the supplied policy. A fresh login denial at this exact operation was not captured; do not call every Firestore exception an Authentication failure. |
| Navigator `!keyReservation.contains(key)` | Auth redirect and each login/signup/Google screen independently redirected to home. Guest actions used mixed go/push and dropped their return location. Broad public-prefix checks also admitted reserved create/edit routes. These concrete hazards were removed. | Original full assertion stack is unavailable. The precise origin of that earlier assertion remains unconfirmed; no random key substitutions or error suppression were used. |
| Address book cannot load | Actual schema is `users/{uid}/addresses/{addressId}`. Neither supplied policy nor Follow-only patch grants its get/list/CRUD. Existing repository also atomically writes `users/{uid}.addressBookUpdatedAt/defaultDeliveryAddressId`, outside the original owner whitelist. | Authorized production CRUD awaits reviewed Publish and a permitted test account/write scope. |
| Profile appears deleted | Old app treated raw Firebase identity as usable session before profile bootstrap finished; email never verified missing profiles. Guest/profile/loading/error distinctions were incomplete. | Final own-profile and server-bootstrap evidence must be read separately from guest screenshots; permission failures are never converted to missing documents. |
| Apparent guest can add cart | In the inspected baseline, product UI and CartNotifier already contain guest checks. However they used raw Auth identity even after the login UI reported Firestore bootstrap failure. That permits an identity with failed bootstrap to look logged-out to the user yet pass buying guards. Empty/stale UID checks and direct repository identity validation were also incomplete. | A truly null-Firebase-user successful production cart write was not reproduced. Do not invent that root cause. New guards reject both guests and sessions that are not ready. |
| Bootstrap loop discovered in intermediate APK | Android exposed an introduced async dependency defect: watching an autoDispose account stream after awaiting identity restoration repeatedly recreated it and issued server bootstrap reads. Captured intermediate log has 356 step-06 read-start entries before stopping the app. | App was force-stopped without clearing data to halt reads. This intermediate APK is not accepted. Dependencies are now registered synchronously, with a regression proving one status subscription and at most two initial bootstraps. Final Android stability evidence is separate below. |

Initial Android logs also showed DNS `UNAVAILABLE` / `UnknownHostException` for Firestore. This was a connectivity failure, not evidence of invalid credentials. Later runtime captured a user-initiated email login with AUTH-STEP-02 followed by signed-in server reads and completed bootstrap; the agent did not enter or extract credentials. The intermediate loop prevented treating that run as successful session/navigation acceptance.

There are separate denied public-video telemetry writes in the intermediate runtime log (`videos/{videoId}`, watch count). These are not login/profile denials. Existing public-video telemetry rights were not broadened to conceal them.

## Authentication and session contract

There is one canonical identity stream: core `authStateProvider` uses FirebaseAuth `idTokenChanges`, re-exported by the Auth feature. Raw identity is used to bootstrap; all normal personal screens/actions consume `currentUserProvider`, which yields a User only when the current UID matches a completed, non-error session.

| Contract state | Representation and behavior |
|---|---|
| Initializing | Auth AsyncLoading; no private UID/query synthesized |
| Guest | Restored Auth identity null; guest Profile has login/signup actions |
| Authenticating | AuthNotifier busy; repeated submissions rejected before SDK invocation |
| Profile loading | Session AsyncLoading; raw Auth identity is not sufficient for cart or personal actions |
| Authenticated ready | Server-read account and profile parsed successfully for the same current UID |
| Profile initialization required | Distinct `profile-required`; no automatic creation after permission/network errors; explicit Complete profile action for legacy missing records |
| Access denied | Firestore code preserved as `permission-denied`, not null/missing profile |
| Disabled account | Server account status banned prevents ready session; email login retains existing sign-out behavior |
| Session error | Invalid data, unavailable/timeout or account change is reported separately; retry invalidates the real session query |

`users/{uid}` is the account/PII/role/status record; `profiles/{uid}` supplies public display data. Neither collection is substituted for the other. Document path UID is authoritative; no empty/default/guest UID is used to access private data. Graph remains `profiles/A/following/B = {userID:B}` and `profiles/B/followers/A = {userID:A}`. Counts derive from those relations, not legacy stored counters. `public_profiles` and root `/following` are not substituted as the graph source.

Bootstrap reads account/profile with `Source.server` and a bounded wait, checks banned status and parses schema. New signups use a transaction that reads both documents before creating only those actually missing. Existing records, role and status are never overwritten. Google uses `additionalUserInfo.isNewUser`; legacy missing profiles require an explicit initialization action. Concurrent initialization is idempotent. Failure does not delete the Firebase identity or reset the database.

Diagnostics AUTH-STEP-01 through AUTH-STEP-12 cover credential entry, OAuth/email completion, UID/readiness, account/profile reads, role/status, initialization, dependencies, completion and router redirect. They include project, signed-in state, operation, masked path, code and caller file/line. No passwords, OAuth/ID tokens or credentials are logged. Step 09 is conditional; step 12 is emitted by the router only when it actually redirects a ready auth/session route.

Session dependencies are registered before any await. Account role/status stream is autoDisposed when no longer needed; irrelevant account metadata changes do not trigger bootstrap. Account switch/sign-out invalidates private providers and late results cannot establish readiness for another UID. Cart providers recreate by ready UID and caches remain `cart_<uid>`; no guest cart migration or server-cart deletion occurs. Notification read timestamps now use UID-specific keys, retaining the old unassigned cache without attaching it to an account. Chat, notifications, presence, orders, addresses and Follow listeners depend on the same ready account or canonical session lifecycle.

## Navigation and guard implementation

GoRouter remains a stable provider instance. RouterNotifier listens to identity, session and AuthNotifier progress; auth screens no longer issue success redirects independently. Existing Page keys remain scoped through `state.pageKey`; no random keys or shared GlobalKeys were introduced.

The shared `requestAuthentication` helper replaces the route tree once, stores an internal `from` location and ignores repeated requests on auth/session routes. Successful bootstrap redirects to that location; cancellation and Android Back use PopScope to return to a public source (or home for a protected deep link). External return URLs and auth/session redirect loops are rejected. The router clears protected content after sign-out; public guest My Profile is allowed.

Public paths are matched precisely: product/store/journal/video/user details are distinct from reserved create/edit/management paths. `/cart`, `/checkout`, `/addresses`, `/orders`, graph lists, uploads, chat and seller routes require a ready session. Admin routes additionally check the server-read role; Firestore remains authoritative, not that UI check. Seller ownership/store status checks in existing repositories and Rules are preserved. The transaction backend remains disabled for unsafe production order creation.

Existing action entry points for Follow/Like/comments/chat/saved content/upload/profile/cart/quotes use the shared session identity and guarded routes. Follow Feed requires ready Follow session; the two public feeds remain accessible under their public query predicates. Guest Follow-tab taps request login. CartNotifier rejects null/empty/mismatched/disposed identities before edits; FirestoreCartRepository independently validates its UID against current Firebase identity before private reads, cache access and transaction writes. Direct SDK cart/foreign-address attacks are tested against Rules, not just hidden UI.

## Focused permission matrix

This table describes the supplied Published snapshot and proposed candidate. It is not a claim that current Console contents are known. Runtime results are scoped to the captures; other operations remain NOT RUN/BLOCKED in production.

| Actor / state | Actual path / operation / constraints | Supplied Published condition | Candidate condition | Evidence / runtime |
|---|---|---|---|---|
| Signed-in owner bootstrap | `users/{uid}` get, Source.server | Signed-in read | Unchanged | SDK read allowed; final restoration evidence pending |
| Guest | `users/{uid}` get | Denied | Unchanged | Emulator denies private account reads under baseline |
| New owner | `users/{uid}` create | Owner UID, role user, status active, field whitelist | Unchanged | Atomic new bootstrap PASS Emulator |
| Owner/public viewer | `profiles/{uid}` get | Public document read | Unchanged | Permission errors remain errors in client |
| New owner | `profiles/{uid}` create, zero legacy counters | No grant | Own UID, account active/not banned after transaction, bounded public fields, zero counters, empty birthdate | PASS allowed; foreign/guest/forged-counter create denied |
| Owner | `profiles/{uid}` update | No grant | Bounded display-field diff only, same UID, no role/status/counter changes, no publishing a new birthdate | PASS owner bio / legacy optional fields; foreign writes denied |
| Account A | `profiles/A/following/B`, mirror `profiles/B/followers/A`, create/update/delete | No nested grant | Reviewed exact-payload, actor, no-self and reciprocal getAfter/existsAfter conditions | 86 full-policy contracts retained; production F01-F20 pending |
| Owner/public signed viewer | Graph list limit 50 | No nested grant | Owner or both privacy aliases public | Private graph denial retained |
| Owner A | `users/A/addresses` list/get | No grant | Owner only | Emulator PASS; guest production route prompts login |
| Owner A | `users/A/addresses/{id}` CRUD | No grant | Owner only, validated UID/id/text/phone/location/times; default flag agrees with parent pointer | Positive/negative SDK Emulator PASS |
| Owner A | `users/A` address metadata update | Outside owner field whitelist | Only timestamp/pointer fields; pointer targets own post-write default address or null | Atomic default/delete PASS; role smuggling/foreign pointer denied |
| Guest / user B | Address A get/list/CRUD | Denied | Denied | Direct SDK negative tests PASS; no public PII access added |
| Owner A | `carts/A` get/write | Owner only | Unchanged | Direct owner SDK allowed; guest/foreign denied; guest Android route redirects |
| Guest/public viewer | `videos` list with public=true, approved, active | Approved and public branch | Reviewed Follow patch requires all explicit predicates | Secure public query PASS Emulator; playback/audio acceptance pending |
| Seller A | Other store B update | Owner/staff branch | Unchanged | Direct foreign seller mutation denied |

Existing broad account/public-profile/analytics permissions outside the scoped additions are not certified safe. This patch does not claim whole-database security. Public profile birthdate remains immutable under the new owner update grant; legacy mirroring of birthdate into public profiles is not enabled by this candidate. No existing PII is migrated or deleted.

## Rules candidate and exact changes

Complete file: `C:\Users\kaito\Downloads\DACN\Vifarm_App\apps\mobile-flutter\firestore.auth-session-hotfix.rules`.

The previous Follow candidate is kept intact. New additions are limited to owner profile creation/display updates, private addresses and owner address-book metadata. Address phone is normalized before storage. Default flags and parent pointer must agree in the same atomic write. No counter-write grant, arbitrary profile ownership change, role/status escalation, public address access or unrestricted database write is introduced. Legacy profile optional display fields may remain absent; no migration is required merely to edit bio. Parent document matches do not cover child collections, and no overlapping recursive grant bypasses the graph/address checks.

Full original-to-candidate diff is included at the end and in [rules.diff](evidence/auth-session/rules.diff). Rules hash is bound to the Emulator results in [manifest](evidence/auth-session/manifest.json).

## Files changed in this task

Exact source paths and SHA256 values are recorded in [changed-source.json](evidence/auth-session/changed-source.json). The list excludes pre-existing unrelated work.

- Auth repository/provider, new session model/screen: server bootstrap, safe diagnostics, typed failures, retry/initialization and duplicate-submission guard.
- Core Firebase provider, app, router and auth_navigation helper: canonical identity, stable redirect authority, precise route policy, return/cancel/back behavior.
- Login, signup and choice screens: remove independent success redirects and preserve source on method switches.
- Profile screen/provider and guest placeholder: guest UI, explicit error/retry, ready Follow lifecycle.
- Cart notifier/repository and existing product/cart entry points: account/UID guard and single login navigation, no automatic purchase or guest cart assignment.
- Existing chat/presence/notification/order/address providers and login entry points: account lifecycle/caches and private query guards. Order business logic and transaction gate remain unchanged.
- Address screen/repository: permission-specific error, owner lifecycle and phone normalization. No delivery feature expansion.
- Feed provider/screen/avatar/action buttons: ready-session private Follow Feed and shared guest login entry, existing avatar ring behavior preserved.
- Tests: new Auth/session/navigation regressions, new complete-policy SDK contracts, old Follow suite parameterized to run the new candidate as well. Existing tests were retained; their injected identity seam was updated where Follow now requires a ready account.

## Verification

| Layer | Final result | Evidence |
|---|---|---|
| Flutter unit/widget/repository suite | 250 PASS, 6 SKIP | [log](evidence/auth-session/flutter-test.log); 233 baseline preserved, 17 targeted cases added |
| Analyze | 0 errors, 0 warnings, 113 infos; nonzero exit due info | [log](evidence/auth-session/flutter-analyze.log); info count increased from 95, not misreported as clean exit |
| Debug APK | Build PASS | [log](evidence/auth-session/flutter-build.log) |
| Complete candidate Follow/regression policy | 86 PASS | [results](evidence/auth-session/follow-regression/rules-results.json), [log](evidence/auth-session/emulator.log) |
| Auth/Profile/Address complete candidate | 34 PASS | [hash-bound results](evidence/auth-session/rules-results.json) |
| Bootstrap loop regression | PASS | [log](evidence/auth-session/bootstrap-regression.log); status subscription must remain one, bounded bootstrap count |
| New Android SDK integration run | NOT RUN | Existing unsafe main-appId target was not executed; QA host isolation guard remains in place |
| Manual Android | See final runtime subsection | No production account/password entered by the agent; no test Follow/order/address writes without scope |

All Rules assertions use normal authenticated/unauthenticated client SDKs against local demo Firestore Emulator. Privileged fixture seeding is confined to the Emulator; it is not evidence of client authorization. The original 86 checks also ran against the unchanged Follow candidate earlier in this task. For the combined policy, the only intended regression-matrix outcome change is the owner's address list becoming allowed; third-party access remains denied.

Positive coverage includes new atomic account/profile creation, own server reads, owner/legacy profile edits, address list/CRUD/default-pointer transactions, own cart, paired Follow/Unfollow and derived count/public-video queries. Negative coverage includes guest writes, foreign profile/cart/address/store access, forged UID, role/metadata/counter mutation, one-sided graph/default changes, malformed/oversized fields, negative/forged counters, self-follow, private graph and unauthorized videos. No tests were deleted or newly skipped.

## Admin steps, rollback and remaining blockers

1. In Firebase Console choose `mytiktokclone-f9789` > Firestore Database > `(default)` > Rules. Save current content, version and Publish time. Confirm whether it matches the supplied snapshot, the old Follow candidate, or a different policy.
2. If it differs, reconcile that exact current policy before deployment and retest the merged full file. Do not overwrite newer Console changes blindly.
3. Review the complete new candidate and exact diff below. After Admin approval only, paste the entire `firestore.auth-session-hotfix.rules` and Publish. Do not publish the root local `firestore.rules`; do not deploy Indexes or upgrade Blaze.
4. Send actual Publish version/time confirmation and approve two test identities with allowed mutual Follow/address operations. Sign in directly on the phone; do not send tokens/passwords.
5. Run credential-method/new-account/cancel/wrong-password/offline/account-switch checks, own/foreign address and cart lifecycle checks, and F01-F20 with server acknowledgements and final-APK screenshots. Never use Admin SDK or cache alone as proof.
6. Roll back by Publishing the exact predeployment backup/version. The archived original is a rollback source only if it matches that saved policy. Stop test writes; preserve all relation/address/cart records. No database reset or migration is part of rollback.

Remaining blockers: latest Published policy/version confirmation; Admin review/Publish; authorized A/B write scope; Google/new-account production verification; original full Navigator assertion stack if it recurs; complete playback/audio/gesture regression and private-media/transaction backend limitations. The old birthdate-to-public-profile mirror flow is not granted by this scoped policy. No claim that all auth-related features are fully stable is made.

## Final Android runtime and status

FINAL_RUNTIME_PLACEHOLDER

## Exact diff from supplied Published snapshot

```diff
--- firestore.published.rules
+++ firestore.auth-session-hotfix.rules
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
@@ -35,7 +55,17 @@
           'userId', 'role', 'status', 'username', 'avatarUrl', 'email', 'phone',
           'birthdate', 'isPrivate', 'followers', 'following', 'likes', 'createdAt'
         ]);
+      function validAddressPointer() {
+        let id = request.resource.data.get('defaultDeliveryAddressId', null);
+        return id == null || (id is string && id.size() > 0 && id.size() <= 1500 && id.matches('^[^/]+$') &&
+          getAfter(/databases/$(database)/documents/users/$(userId)/addresses/$(id)).data.userId == userId &&
+          getAfter(/databases/$(database)/documents/users/$(userId)/addresses/$(id)).data.isDefault == true);
+      }
       allow update: if
+        (isOwner(userId) && request.resource.data.diff(resource.data).affectedKeys().hasOnly([
+          'addressBookUpdatedAt', 'defaultDeliveryAddressId'
+        ]) && request.resource.data.addressBookUpdatedAt is int &&
+          request.resource.data.addressBookUpdatedAt >= 0 && validAddressPointer()) ||
         (isOwner(userId) && request.resource.data.diff(resource.data).affectedKeys().hasOnly([
           'username', 'avatarUrl', 'email', 'phone', 'birthdate', 'isPrivate'
         ])) ||
@@ -48,6 +78,32 @@
           request.resource.data.diff(resource.data).affectedKeys().hasOnly(['status']) &&
           request.resource.data.status in ['active', 'warned', 'banned']);
       allow delete: if isAdmin() && !isOwner(userId);
+
+      match /addresses/{addressId} {
+        function validAddress() {
+          let d = request.resource.data;
+          return d.keys().hasOnly(['id', 'userId', 'recipientName', 'phone', 'province',
+            'district', 'ward', 'detailAddress', 'isDefault', 'latitude', 'longitude', 'createdAt', 'updatedAt']) &&
+            d.id == addressId && d.userId == userId &&
+            d.recipientName is string && d.recipientName.size() > 0 && d.recipientName.size() <= 120 &&
+            d.phone is string && d.phone.matches('^[+]?[0-9]{9,15}$') &&
+            d.province is string && d.province.size() > 0 && d.province.size() <= 120 &&
+            d.district is string && d.district.size() <= 120 &&
+            d.ward is string && d.ward.size() > 0 && d.ward.size() <= 120 &&
+            d.detailAddress is string && d.detailAddress.size() > 0 && d.detailAddress.size() <= 500 &&
+            d.isDefault is bool && d.createdAt is int && d.createdAt >= 0 &&
+            d.updatedAt is int && d.updatedAt >= d.createdAt &&
+            (d.get('latitude', null) == null || (d.latitude is number && d.latitude >= -90 && d.latitude <= 90)) &&
+            (d.get('longitude', null) == null || (d.longitude is number && d.longitude >= -180 && d.longitude <= 180)) &&
+            (d.isDefault == (getAfter(/databases/$(database)/documents/users/$(userId)).data.get('defaultDeliveryAddressId', null) == addressId));
+        }
+        allow get, list: if isOwner(userId);
+        allow create: if isOwner(userId) && validAddress();
+        allow update: if isOwner(userId) && validAddress() &&
+          request.resource.data.createdAt == resource.data.createdAt;
+        allow delete: if isOwner(userId) &&
+          getAfter(/databases/$(database)/documents/users/$(userId)).data.get('defaultDeliveryAddressId', null) != addressId;
+      }
 
       match /saved_techniques/{videoId} {
         allow read, write: if isOwner(userId);
@@ -97,7 +153,8 @@
     // 3. Videos collection — strict moderation & copyright isolation
     match /videos/{videoId} {
       allow read: if
-        (resource.data.moderationStatus == 'approved' && resource.data.get('isPublic', true) == true) ||
+        (resource.data.moderationStatus == 'approved' && resource.data.get('isPublic', false) == true &&
+          resource.data.get('status', '') == 'active') ||
         isOwner(resource.data.authorId) ||
         isAdminOrModerator();
 
@@ -201,6 +258,54 @@
 
     match /profiles/{userId} {
       allow read: if true;
+      function validProfile() {
+        let d = request.resource.data;
+        return d.get('userId', userId) == userId && d.username is string && d.username.size() > 0 &&
+          d.username.size() <= 80 && d.get('fullname', '') is string && d.get('fullname', '').size() <= 160 &&
+          d.get('avatar', '') is string && d.get('avatar', '').size() <= 2048 &&
+          d.get('avatarUrl', '') is string && d.get('avatarUrl', '').size() <= 2048 &&
+          d.get('bio', '') is string && d.get('bio', '').size() <= 1000 && d.get('isPrivate', false) is bool &&
+          d.get('searchPrefixes', []) is list && d.get('searchPrefixes', []).size() <= 1000;
+      }
+      allow create: if isOwner(userId) &&
+        getAfter(/databases/$(database)/documents/users/$(userId)).data.get('status', 'active') != 'banned' && validProfile() &&
+        request.resource.data.keys().hasOnly(['userId', 'username', 'fullname', 'avatar',
+          'bio', 'followers', 'following', 'likes', 'isPrivate', 'birthdate', 'searchPrefixes']) &&
+        request.resource.data.userId == userId &&
+        request.resource.data.followers == 0 && request.resource.data.following == 0 &&
+        request.resource.data.likes == 0 && request.resource.data.get('birthdate', '') == '';
+      allow update: if isOwner(userId) && activeFollower() && validProfile() &&
+        request.resource.data.diff(resource.data).affectedKeys().hasOnly([
+          'username', 'fullname', 'avatar', 'avatarUrl', 'bio', 'isPrivate', 'searchPrefixes', 'birthdate'
+        ]) && request.resource.data.get('birthdate', '') == resource.data.get('birthdate', '');
+
+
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
 
       match /watched_videos/{videoId} {
         allow read, delete: if isOwner(userId);
@@ -433,7 +538,9 @@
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
