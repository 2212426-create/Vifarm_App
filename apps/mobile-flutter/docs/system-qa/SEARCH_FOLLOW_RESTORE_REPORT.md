# Search & Follow restoration - 2026-12-05

## Current production acceptance after user-confirmed Publish

**Production Followers/Following access is now PASS on Android. Overall Follow acceptance remains PARTIAL, not FIXED.** This section supersedes earlier deployment-blocked/list-denied statuses below; older sections are historical evidence. The user confirmed successful manual Publish of the approved file. The agent has not independently fetched a Console release ID/time or the current server-side Rules source; no such metadata is invented.

Project `mytiktokclone-f9789`, database `(default)`. Local approved candidate remains SHA-256 `0e4dedc23d94d3a96c8cafee6f974d2504c95cfdb322c9f6e4c4cd510bb63e08`. APK on Xiaomi 24069RA21C/API36 is still `com.example.toptop_flutter`, version 1.0.0+1, SHA-256 `158559a419a0ed4a04877cb3f02bd6065711eb915280aa8bf5b93f09f14c05f0`. No rebuild, reinstall, uninstall, data clear, source/Rules edits or index deployment in this acceptance turn. Existing app/test-source hashes were checked unchanged.

### Actual Android results

| Check | Status | Actual evidence / limit |
|---|---|---|
| Existing Firebase session and profile | PASS | Active account @456; AUTH-STEP-06/07 server reads complete through STEP-11; cold restart restores same profile |
| Fresh Google/email login | NOT RUN | Existing authenticated session used; no logout/account switch without test credentials |
| Own Following list | PASS | Six rows materialized, no permission error; usernames/avatars shown |
| Own Followers list | PASS | Three rows materialized, no permission error |
| Open member profile | PASS | Follower row opens the corresponding @minhan profile; no Follow button pressed |
| Existing counter/list agreement | PASS | Profile Following=6 and Followers=3 match rendered relation lists; this is not controlled delta testing |
| Follow / Unfollow and counter deltas | BLOCKED | No specifically authorized A/B identities supplied; no relation mutation performed |
| Existing relation persistence | PASS | After process death and restart, same @456 session and six Following members remain |
| Follow Feed | PARTIAL | After restart, Follow-selected tab renders and plays @12 video, matching an existing Following member, with green avatar ring; earlier navigation crashed and ordered-query index is absent |
| Green ring for an existing follow | PASS | Visible around @12 avatar in Follow Feed screenshots |
| For You / Lam Dong regression | PARTIAL | Both tabs render actual public video after restart; overall player stability failed once and recency uses index fallback |
| Address list read | PASS | Opens normally with explicit empty state; no permission-denied error |
| Add/save/default address | BLOCKED | Account-specific write test scope not yet identified; no existing/default address changed |
| Single-character User/Video Search | PASS | a returns actual users and seven videos; both tabs tested; keyboard focus preserved |
| Copyright regression | PARTIAL | Public playback observed and source/policy hashes unchanged; no authorized private/restricted production fixtures or moderation/appeal mutations tested |
| USER ACCEPTANCE | PENDING | Publish confirmation is not functional acceptance |

Following rows: i Ni, 12, minhan, 123, Kaito14 Gaming, Test Music Gaming. Followers rows: minhan, Kaito14 Gaming, 12345. These are observed public graph members, not permission to modify their relationships. Names such as e2e_creator_b in public Search results do not establish test-write authorization.

The first inspection encountered a locked/off screen; foreground was checked before UI input. Once unlocked, @456 was discovered. One AUTH-STEP-06 unavailable event occurred during startup/wake, followed by successful server account/profile reads and session readiness; this was recovered, not a persistent authentication failure. [Session diagnostics](evidence/search-follow-restore/production-acceptance/background-diagnostics.log).

### Production evidence

- [Device/APK baseline](evidence/search-follow-restore/production-acceptance/device-baseline.json).
- [Following: six members](evidence/search-follow-restore/production-acceptance/following.png), [UI labels](evidence/search-follow-restore/production-acceptance/following.json).
- [Followers: three members](evidence/search-follow-restore/production-acceptance/followers.png), [UI labels](evidence/search-follow-restore/production-acceptance/followers.json).
- [Member profile navigation](evidence/search-follow-restore/production-acceptance/member-profile.png), [profile counters](evidence/search-follow-restore/production-acceptance/profile-return.png).
- [Address list empty state](evidence/search-follow-restore/production-acceptance/addresses-empty.png).
- [One-character User Search](evidence/search-follow-restore/production-acceptance/search-a-users.png), [Video Search](evidence/search-follow-restore/production-acceptance/search-a-videos.png).
- [Restarted profile](evidence/search-follow-restore/production-acceptance/restart-profile.png), [persisted Following list](evidence/search-follow-restore/production-acceptance/restart-following.png).
- [Follow Feed decoded frame 1](evidence/search-follow-restore/production-acceptance/follow-feed-retry-1.png), [frame 2](evidence/search-follow-restore/production-acceptance/follow-feed-retry-2.png): different actual video frames, Follow tab selected and green ring visible.
- [Lam Dong after restart](evidence/search-follow-restore/production-acceptance/lam-dong-retry.png), [For You after restart](evidence/search-follow-restore/production-acceptance/for-you-retry.png).
- [Machine-readable production result](evidence/search-follow-restore/production-acceptance/production-result.json).

This is the installed Android client against production, not mocks or Admin SDK. Member resolver in this APK uses `profiles` document-ID batches with `Source.server`; the list no longer fails before that stage. Production SDK diagnostics show project/database and successful server public-query fallback. Full snapshot fromCache metadata is not exposed by the shipped list UI; no fabricated metadata is claimed. Old relation-list permission errors are not used as current results. No Follow/Unfollow/address/like/save action was initiated by the agent. Normal playback may increment watch counters; this is not a claim of globally zero production writes.

### Actual remaining defects

**PROD-PLAYER-OOM - FAIL, critical runtime defect.** At device log time 22:22:55, PID 27365 exited after navigating Home to Follow. The first fatal exception is:

```text
FATAL EXCEPTION: ExoPlayer:Playback
java.lang.OutOfMemoryError: Failed to allocate a 16 byte allocation
... growth limit 268435456 ...
at androidx.media3.exoplayer.mediacodec.MediaCodecRenderer.feedInputBuffer(MediaCodecRenderer.java:1529)
```

[Native crash stack](evidence/search-follow-restore/production-acceptance/exoplayer-crash.log), [runtime diagnostics](evidence/search-follow-restore/production-acceptance/runtime-diagnostics.log). The 256 MiB Java heap was exhausted; later OOMs in Flutter event-channel/volume callbacks are secondary allocation failures, not proof that those callbacks caused the initial exhaustion. The exact retention/codec/controller cause is not established by this stack alone. Do not label this a Navigator assertion or Firebase permission failure. After reopening, PID 30206 restored the session/lists and played Follow/Lam Dong/For You videos; the second short pass did not crash. One recovered pass does not erase the original stability failure. An invalid launcher capture after process death was excluded from evidence.

**PROD-INDEX-MISSING - PARTIAL runtime degradation.** Actual SDK code is `FAILED_PRECONDITION`, description `The query requires an index`, not permission-denied. Five unique missing-index specifications appeared during the requested Home/Search inspection. [Exact queries and Firebase-generated Console creation links](evidence/search-follow-restore/production-acceptance/observed-missing-indexes.json), [full index error lines](evidence/search-follow-restore/production-acceptance/index-failures.log).

Priority index 1 is videos: equality on isPublic/moderationStatus/status and timestamp descending. It serves ordered public feed and trending query with timestamp range. Priority index 2 additionally constrains authorId in the six actual followed UIDs, with timestamp descending. The latter was attempted at 22:22:31, proving Follow progressed beyond relation access to the author video query. Actual UIDs are redacted in the saved log; public query constraints are preserved.

Existing `_publicVideos` catches failed-precondition and retries a bounded authorized document-ID query with the same public/status/moderation/author predicates. Therefore missing index does not mean all Feed loading fails, but global recency/order completeness is degraded. At 22:27:20, SDK diagnostic explicitly reports ordered query failed-precondition, then server fallback read-complete and public-page count=8. [Restart diagnostics](evidence/search-follow-restore/production-acceptance/restart-runtime.log). The other three observed specifications concern legacy product-name, store-name and technique-description prefix strategies; those were invoked by the existing Search screen, not a Marketplace audit. Their query failures do not negate successful substring User/Video Search or prove every fallback tab is unusable.

Search's initial trending area displayed its retry state; its timestamp query has the first missing index. Do not rewrite working User/Video Search to hide this. No index has been created/deployed, and existing index files were not modified. Admin can review the exact Firebase-generated links for the two priority video indexes; wait for indexes to become enabled before retesting chronological feeds/trending.

**PROD-FOLLOW-LIST-UI - FAIL against requested design.** The followed-list buttons still display yellow backgrounds with tick icons. [Following screenshot](evidence/search-follow-restore/production-acceptance/following.png). This differs from the requested design; Feed avatars do show the correct green ring. The permission repair alone does not fix this existing list-button styling. No UI/source patch was made during acceptance.

### Remaining authorized work and rollback decision

A concise async request is pending for exact A/B UID or username and confirmation of which account may receive a marked test address/default change. Earlier workspace reports also leave that scope unspecified. Until identified, no public member is chosen as an arbitrary Follow target and no personal address is fabricated or overwritten. Once supplied, run acknowledged Follow/Unfollow, reciprocal reads/counter deltas, duplicate/retry, Feed updates, address create/default consistency, restart and fixture privacy checks. No passwords/tokens should be sent in chat.

No Rules rollback was performed. The observed rule access recovery is positive, while the remaining native memory exhaustion and missing indexes do not establish a new Rules authorization defect. Rolling back would reintroduce the known graph-list denial. If a deployment-caused severe authorization regression is demonstrated, use the already saved Console pre-Publish policy; the agent still has no authenticated deployment account. No Full System Audit was performed and no new code/build changes were made.

| Final conclusion | Status |
|---|---|
| RULES DEPLOYMENT (user-confirmed) | PASS |
| PROFILE SESSION RESTORE | PASS |
| FOLLOWING LIST | PASS |
| FOLLOWERS LIST | PASS |
| EXISTING COUNTER/LIST AGREEMENT | PASS |
| FOLLOW/UNFOLLOW WRITE ACCEPTANCE | BLOCKED |
| FOLLOW FEED | PARTIAL |
| FOLLOW UI | PARTIAL |
| ADDRESS READ | PASS |
| ADDRESS SAVE/DEFAULT ACCEPTANCE | BLOCKED |
| SINGLE CHARACTER USER/VIDEO SEARCH | PASS |
| VIDEO PLAYER STABILITY | FAIL |
| COPYRIGHT PRODUCTION REGRESSION | PARTIAL |
| PRODUCTION RUNTIME | PARTIAL |
| USER ACCEPTANCE | PENDING |


## Historical pre-Publish handoff (superseded by production results)

The user explicitly approved deployment of `firestore.production-candidate.rules` with SHA-256 `0e4dedc23d94d3a96c8cafee6f974d2504c95cfdb322c9f6e4c4cd510bb63e08` to `mytiktokclone-f9789`, conditional on matching the tested file, unchanged Published policy and a current rollback backup. This authorization persists; **do not ask for approval again for the same file/hash**.

| Precondition/action | Actual result |
|---|---|
| Candidate SHA matches user-approved SHA | PASS |
| Candidate SHA matches 135-PASS evidence | PASS |
| Firebase CLI authenticated accounts | 0 |
| Current Published unchanged since snapshot | NOT RUN: Rules API credentials unavailable |
| Snapshot available locally | PASS: immutable user-supplied firestore.live.rules |
| Independently saved current Published rollback policy | NOT RUN: cannot read live policy without authentication |
| Publish | BLOCKED: manual Console handoff |
| Post-Publish Android acceptance | NOT RUN: no Publish confirmation yet |
| USER ACCEPTANCE | PENDING |

Firebase CLI `login:list` completed with no account result; direct CLI account-store enumeration confirmed **0 authenticated accounts** without printing credentials. No Firebase administrator connector, ADC or Firebase token is configured. The sandbox initially prevented reading CLI configuration; an approved read outside the sandbox confirmed the absence of accounts. [Access evidence](evidence/search-follow-restore/live-merge/deployment-access.json), [approval/integrity status](evidence/search-follow-restore/live-merge/approved-deployment-status.json).

No deploy request was sent: the live-drift and current-backup conditions cannot be verified in this environment. The existing snapshot is a user-supplied backup, not a newly fetched confirmation of current Published content. No invented release ID/time is recorded. No application/Rules changes, APK rebuild, uninstall, production deletion or production Follow/address test writes occurred in this deployment turn.

### Manual Publish steps for the already-approved file

1. Open [Firebase Console Rules for mytiktokclone-f9789](https://console.firebase.google.com/project/mytiktokclone-f9789/firestore/databases/-default-/rules). Confirm the project ID and the intended Firestore database.
2. Before replacing anything, copy the entire currently Published Rules into a local rollback file, for example `firestore.console-before-publish.rules`, and record its Published version/time if displayed. Compare it with [firestore.live.rules](../../firestore.live.rules). If content has changed, **do not Publish yet**: provide that updated policy so the approved-file assumptions can be reconciled. No reapproval is needed merely to proceed with the unchanged approved file.
3. The exact approved source is [firestore.production-candidate.rules](../../firestore.production-candidate.rules), absolute path `C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/firestore.production-candidate.rules`. The local candidate hash has already been reverified. To verify locally again in PowerShell, run `Get-FileHash -LiteralPath .\firestore.production-candidate.rules -Algorithm SHA256` from the mobile-flutter directory. It must show `0E4DEDC23D94D3A96C8CAFEE6F974D2504C95CFDB322C9F6E4C4CD510BB63E08`.
4. Once current Published content matches the snapshot and the current rollback copy is saved, select all text in the Console editor, replace it with the **complete** approved candidate, then click **Publish**. Do not paste a diff or only the graph snippet. Do not deploy local `firestore.rules`, indexes or any other service. No Blaze upgrade or APK rebuild is required.
5. Confirm that Console shows successful Publish and provide the displayed version/time if available. Then confirm the authorized test accounts A/B by UID or username and the intended Follow/Unfollow test scope. Enter credentials directly on Android; do not send passwords or tokens in chat.
6. If deployment causes a serious regression, restore the exact rollback file saved in step 2 in the same Console Rules editor and Publish it. No data deletion/reset/migration is involved. Restoring the old graph-denying policy also restores its previous Follow access limitation.

### Required production verification after Publish confirmation

All cases below are **NOT RUN after deployment**. Earlier Search Android evidence and local Emulator PASS are not post-deployment acceptance.

| Case | Verification |
|---|---|
| 1 Login/profile | Confirm Firebase session and correct account/profile bootstrap |
| 2 Following | Own list from server, limit 51; avatar/name and correct member profile navigation |
| 3 Followers | Own list from server, limit 51; avatar/name and member resolution |
| 4 Follow/Unfollow/counts | Authorized A/B only; acknowledged writes, both relation sides, relation-derived counts, no duplicates |
| 5 Follow Feed | Authorized public/active/approved followed-author videos, ring and updates; restart persistence/privacy |
| 6 Save address | Add an explicitly marked test address in the authorized account; server acknowledgement and owner isolation |
| 7 Default address | Record the existing default first; verify atomic pointer/flag update using the marked test address, preserve existing address data |
| 8 Single-character Search | Existing User/Video Search against actual public data; no Search source changes |
| 9 Copyright regression | Read-only checks for valid public playback, rejection of private/restricted outsider reads, cache availability; no production moderation/appeal/asset mutations without separately scoped fixtures |

Capture server SDK results and Android screenshots after Publish; use no Admin SDK bypass and no cache-only proof. A/B identities have not yet been supplied. Before any default-address test, retain the existing default reference so it can be restored without deleting data. Do not claim production PASS until these actions actually run.


## Tested release preparation before Publish

**Scoped Emulator gate: PASS. Deployment: BLOCKED - AUTHENTICATED DEPLOYMENT ACCESS UNAVAILABLE; user approval for the exact final candidate has been received. Production Follow acceptance: NOT RUN on the new policy. USER ACCEPTANCE: PENDING.** This section supersedes the prior failed candidate/gate below. The old candidate hash `60c507af...` is historical and must not be used to identify this release.

### Immutable live snapshot and complete candidate

- [firestore.live.rules - complete immutable snapshot](../../firestore.live.rules), supplied by the user in the latest message for project `mytiktokclone-f9789`. Content matches the earlier `firestore.published.rules` byte-for-byte. Snapshot SHA-256: `492df2bd5c905ac3eb1af2861cfe421cfba83135110b7844cc9def8e9a5f8c87`.
- Published version/time was **not supplied**; no version/time was invented. This is the user-provided live baseline, not an independently fetched API export. The saved text has 529 newline-terminated lines; an editor displaying the final empty line can show 530. No rule content was altered for that count.
- [firestore.production-candidate.rules - full new merged policy](../../firestore.production-candidate.rules), absolute path `C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/firestore.production-candidate.rules`.
- **New candidate SHA-256: `0e4dedc23d94d3a96c8cafee6f974d2504c95cfdb322c9f6e4c4cd510bb63e08`.**
- [Exact live-to-final-candidate unified diff](evidence/search-follow-restore/live-merge/live-to-candidate.diff): 118 added lines, 2 removed lines.

The snapshot is not a patch target. Final candidate is built from that snapshot, not by publishing the old local policy wholesale. No application source, Search/ProfileRepository, media/copyright algorithms, delivery/Marketplace code, existing contract assertions, or APK was modified/rebuilt. Only the full candidate, new supplemental Rules tests, release evidence and this report were changed/added, plus the immutable snapshot.

### All policy differences

| Comparison | Result / full diff |
|---|---|
| live vs supplied Published backup | [No differences](evidence/search-follow-restore/live-merge/live-to-firestore.published.rules.diff) |
| live vs old candidate, before this merge | [Full original diff](evidence/search-follow-restore/live-merge/live-to-previous-candidate.diff) |
| live vs final candidate | [118 additions / 2 removals](evidence/search-follow-restore/live-merge/live-to-candidate.diff) |
| live vs local firestore.rules | [69 additions / 21 removals, full diff](evidence/search-follow-restore/live-merge/live-to-firestore.rules.diff); local file remains unchanged and is not the deployment target |
| old candidate vs final candidate | [Complete delta](evidence/search-follow-restore/live-merge/old-candidate-to-new-candidate.diff); [preserved old candidate](evidence/search-follow-restore/live-merge/candidate-before.rules) |

The old candidate/local policy had unrelated changes to stores.shippingConfiguration, analytics/ads/interests, nested public-video deletion and other behavior. This merge retains the supplied live blocks for those functions, instead of assuming that the old candidate preserved production behavior. This does not add a shipping capability denied by live Rules; it preserves the live store policy.

Final policy changes are limited to:

1. **Graph helpers and two explicit graph subcollection matches** (candidate lines 34, 295, 308). Owner can list their own graph, including `limit(51)`. Other signed-in users may list graphs only when both users/profiles metadata exist and neither marks the account private. Unknown privacy metadata fails closed. Deterministic relation payload is only `userID`; actor/path ownership, no self-follow/sentinel and reciprocal getAfter/existsAfter enforce the pair. Counter writes remain denied; authoritative counts are derived from graph relations.
2. **Profile bootstrap and owner updates** (lines 272-292). Schema/length/types, exact owner UID and active account are checked. New profiles have followers/following/likes exactly zero; no role injection. Updates whitelist public fields and cannot mutate UID/counters. Public birthdate remains empty on creation; existing legacy birthdate cannot be changed through this profile update path. `users` creation also disallows forged nonzero mirror counters. Existing data is neither overwritten nor migrated.
3. **Owner-only addresses and cart compatibility** (lines 61-117). Existing validated address schema is restored, including path/payload UID and ID, required strings/lengths, phone, coordinates, integer timestamps and immutable createdAt. User metadata changes use a separate whitelist; default pointer must resolve to that owner's address flagged default. Deleting/changing a default requires atomic pointer/flag consistency, including clearing the previous flag when switching. Nested cart remains owner-only; root carts remains exactly live. No personal-data read was opened to another user.
4. **Direct video read constraint** (line 167). Keep the old tested candidate's required explicit public/active/approved checks, so hidden/deleted/statusless/missing-public videos fail outsider direct reads. This deliberately narrows the supplied live read condition; it is needed to preserve the 89 security contracts. Owner/staff exceptions and every video create/update/delete/copyright condition remain live-identical. Search already queries those three constraints and needs no change.
5. **Legacy root following** (line 552). Writes disabled; reads/data preserved. Repository-wide Flutter/Admin Web/Legacy Android inspection found no production-source reader/writer of root `/following`; actual graph clients use `profiles/{uid}/following|followers`. [Source inventory](evidence/search-follow-restore/live-merge/follow-client-usage.json). No unknown root schema was invented. Admin must flag any external/deployed client outside this repository that depends on root writes before approving this change. Such a dependency requires a compatibility plan first; do not silently publish over it.

**Preserved blocks:** root `public_videos`, root `video_summaries`, nested `profiles/{uid}/public_videos`, watched history, stores, products, carts, orders, chats and copyright processing/appeals. A supplemental source-integrity contract compares 33 entire live blocks exactly and the video write-policy suffix, in addition to SDK cache read/update/publication tests. The restored Search reads `profiles` and constrained `videos`, not the root video caches. Its existing query contracts still pass.

### Eight demonstrated failures, now corrected

All failures below were previously unexpected successful writes. Existing assertions were replayed unchanged against the new full candidate; each now PASSes.

| Existing failed test | Old defect | Candidate rule fixing it |
|---|---|---|
| oversized profile avatar rejected | No profile string bounds | validProfile, line 272 |
| new profile forged counters rejected | Creation only whitelisted fields | Zero initial counters, line 281 |
| address forged owner rejected | isOwner checked path only | validAddress path/payload UID and ID, line 90 |
| address malformed fields rejected | No field/schema validation | validAddress whitelist/types/phone, line 90 |
| address creation time immutable | Owner update unrestricted | Update createdAt equality, line 109 |
| default pointer cannot target missing address | User metadata was unvalidated | validAddressPointer, line 61 |
| one-sided default flag rejected | No address-to-parent consistency | validAddress getAfter pointer equivalence, line 90 |
| cannot delete active default alone | Owner delete unrestricted | getAfter parent pointer check, line 111 |

### Final-file verification

| Contracts | Result |
|---|---|
| Existing Follow suite | 86 PASS |
| Existing restored Search query suite | 3 PASS |
| Existing Auth/Address suite | 34 PASS, 0 FAIL (all prior 8 failures fixed) |
| Supplemental live/cache/profile/default-switch suite | 12 PASS |
| Total | **135 PASS, 0 FAIL** |

The 89 preserved checks include 22 baseline-policy checks and 67 candidate checks. With Auth/Address and supplements, 113 checks target the final candidate and 22 target the live-equivalent backup. Expected permission denials are PASS when the negative assertion succeeds; they are not runtime production failures. No Admin bypass is used for client authorization assertions. Rules-disabled fixture seeding is local demo Emulator setup only.

[Complete final Emulator log](evidence/search-follow-restore/live-merge/emulator-full.log), [86 Follow results](evidence/search-follow-restore/live-merge/follow-contract/rules-results.json), [3 Search results](evidence/search-follow-restore/live-merge/search-contract.json), [34 Auth/Address results](evidence/search-follow-restore/live-merge/auth-contract/rules-results.json), [12 supplemental results](evidence/search-follow-restore/live-merge/supplemental-contract.json), [release result and hashes](evidence/search-follow-restore/live-merge/release-result.json).

Proof of exact policy: [Emulator config](../../firebase.follow-deployment-gate.json) selects the complete final candidate; final log prints its absolute path and new SHA, local host `127.0.0.1:8186`, demo project and `VIFARM_FOLLOW_RULES=production`. Follow replays explicitly load the baseline then candidate; the other suites load the full candidate. Hashes were rechecked after completion. [Replay adapter](evidence/search-follow-restore/live-merge/live-merge-replay.cjs.txt) changes only file/output selection; [runner](evidence/search-follow-restore/live-merge/live-merge-run.cjs.txt), [supplemental test](../../test/firestore/live_follow_rules_gate_test.cjs), [input provenance](evidence/search-follow-restore/live-merge/baseline.json).

An initial supplemental source-equality check found CRLF/LF differences in candidate serialization, not a changed stores rule. Candidate line endings were normalized to snapshot LF and all suites rerun on the final SHA above; final run exits 0. First-run log is retained separately and is not the acceptance log.

Application source/test hashes still match the prior installed APK manifest. Flutter 263 PASS/6 SKIP and analyze 0 errors/0 warnings/119 infos are prior application results, not rerun or claimed as new production acceptance. APK remains the previously installed build; no unnecessary rebuild or main-package integration test.

### Known inherited risks and approval boundary

No full database security audit or overall STABLE/FIXED claim is made. Supplied live policy still allows authenticated reads of entire users documents (including stored PII), public profile documents/legacy birthdate fields, broad legacy analytics writes and broad transaction behavior. Public video caches remain public as in live; publication is staff-controlled but existing cached data is not migrated/audited here. These pre-existing risks are retained rather than silently widening this Follow patch into an unrelated policy rewrite. They require separate review; the scoped contract gate is not a declaration that the whole database is secure.

Legacy native Follow code in this repo uses sequential mirror writes and stored-counter updates; those are not compatible with the proposed atomic reciprocal graph policy. Those graph writes were already denied by the supplied live policy, but native-client recovery is not claimed. The current Flutter implementation uses the required atomic transaction. External root-following clients, if any, need explicit compatibility review before deployment.

### Publish approval and rollback

The complete final file/diff/hash was explicitly approved by the user for project mytiktokclone-f9789. **Not deployed: authenticated deployment access is unavailable.** No new approval is needed for that same file/hash. The user conditions deployment on checking live-policy drift and saving the current rollback policy.

1. Open Firebase Console > `mytiktokclone-f9789` > Firestore Database > Rules. Compare current editor/Published content to `firestore.live.rules` and save a rollback copy. If it has changed since the supplied snapshot, stop and reconcile/retest; no invented Published version/time is assumed.
2. After explicit approval, replace the entire editor with the complete `firestore.production-candidate.rules` for SHA `0e4dedc23d94d3a96c8cafee6f974d2504c95cfdb322c9f6e4c4cd510bb63e08` and Publish. No Blaze upgrade, index deployment, database reset or application reinstall is needed.
3. Confirm Publish and provide authorized A/B identities and allowed Follow-write scope. Using the existing Android APK/client SDK, verify own Following/Followers from server, avatar/name/profile navigation, Follow/Unfollow reciprocal lists/counts, Feed/ring, restart and privacy, then Search regression. Do not use cache-only or Admin SDK evidence.
4. If regression occurs, Admin restores the saved pre-Publish policy. `firestore.live.rules` is the rollback file only if step 1 confirms it equals the actual pre-Publish policy. Restoring old graph-denying Rules will also restore the previous Follow limitation; rollback does not delete data.

| Final state | Status |
|---|---|
| Immutable user-supplied live baseline | PASS |
| Scoped candidate Rules gate | PASS |
| Eight Auth/Address failures | PASS |
| Production deployment | BLOCKED |
| Production Follow verification under new Rules | NOT RUN |
| Latest observed production Followers/Following lists | FAIL |
| Full Firebase security posture | PARTIAL |
| USER ACCEPTANCE | PENDING |


## Previous failed Follow gate - historical, superseded by live merge

**GATE: FAIL. RULES DEPLOYMENT: BLOCKED. Do not Publish candidate SHA 60c507af9099dd1eb85135ba654b72b4e006098341bc746a633648b25d97192b.** This gate supersedes any earlier conditional Publish instructions in this report. No Rules or application source was changed; no APK rebuild or production writes were performed in this gate turn.

### Actual denied operation

The latest available Android evidence is the installed-APK capture at 2026-12-05 21:23:58 device log time (not a new capture during this gate). Both list queries fail before `_resolveConnections` can issue any member-profile query:

```text
[VF23] operation=list path=profiles/[UID]/following limit=51 signedIn=true code=permission-denied
[VF23] operation=list path=profiles/[UID]/followers limit=51 signedIn=true code=permission-denied
FirebaseException: [cloud_firestore/permission-denied]
PERMISSION_DENIED: Missing or insufficient permissions.
```

Operation: collection list/listen; implicit document-ID ordering; limit 51; no where constraints; Firebase authenticated session. Code: `ProfileRepository.watchConnections`, lines 390-400. Owner UID is redacted in the evidence copy. Full SDK log: [android-follow-final.log](evidence/search-follow-restore/android-follow-final.log). The first denied operation is graph list, not a member profile get. No production member-resolution query was reached by these list attempts. If graph read is authorized, the next stage is server `profiles` document-ID whereIn batches of up to 10; that query passes the candidate Emulator contract.

### Complete Rules files and live-policy prerequisite

- [Complete supplied Published backup](../../firestore.published.rules), absolute path `C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/firestore.published.rules`.
- [Complete unchanged production candidate](../../firestore.production-candidate.rules), absolute path `C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/firestore.production-candidate.rules`.
- [Fresh unified backup-to-candidate diff](evidence/search-follow-restore/deployment-gate/published-backup-to-candidate.diff).
- [Prior Auth policy-to-candidate diff](evidence/search-follow-restore/deployment-gate/prior-auth-policy-to-candidate.diff), showing the missing prior validations.
- [Input SHA-256 manifest](evidence/search-follow-restore/deployment-gate/input-hashes.json).

The supplied backup SHA-256 is `492df2bd5c905ac3eb1af2861cfe421cfba83135110b7844cc9def8e9a5f8c87`. It has NOT been overwritten or renamed as a newly fetched live policy. No authenticated Firebase administrator connector, CLI account configuration or Application Default Credentials were found. Firebase tools exist in a local npm cache for Emulator use; that does not grant production Rules API access. The current live release/version remains **unverified**. The fresh diff is therefore explicitly against the supplied backup; a latest-live unified diff cannot honestly be produced until Admin supplies the complete current Console Rules/version or an authenticated administrative reader becomes available. A text request for that complete live policy is pending.

### Exact-file test evidence and newly discovered blockers

Reran the existing contracts against the same complete candidate; no changes to Search tests or Search behavior:

| Verification | Result |
|---|---|
| Existing Follow suite | 86 PASS: 22 backup-policy checks, 64 candidate-policy checks |
| Existing Search query contracts | 3 PASS against candidate |
| Existing Auth/Address contracts replayed against candidate | 26 PASS, **8 FAIL** |
| Full deployment gate | **FAIL** |

Thus the reported 89 PASS includes 22 expected outcomes under the old backup and 67 checks under the candidate. It does not mean 89 positive production permissions, or complete coverage of prior Auth/Address protections.

[Complete fresh Emulator log including all 89 checks and compatibility probe](evidence/search-follow-restore/deployment-gate/emulator-full.log), [86 results](evidence/search-follow-restore/deployment-gate/follow-86-results.json), [3 results with candidate hash](evidence/search-follow-restore/deployment-gate/search-3-results.json), [34 compatibility results with candidate hash](evidence/search-follow-restore/deployment-gate/rules-results.json), [machine-readable gate result](evidence/search-follow-restore/deployment-gate/gate-result.json).

Proof of policy selection: [Emulator configuration](../../firebase.follow-deployment-gate.json) points to the candidate; log records its absolute path/SHA, `VIFARM_FOLLOW_RULES=production`, demo project and local host `127.0.0.1:8186`. The existing Follow suite deliberately loads the backup first, then uses `initializeTestEnvironment` to load the full production candidate; the Search suite loads that same full file directly. The compatibility probe replays the existing Auth suite with only policy/output selection and failure collection changed. [Runner snapshot](evidence/search-follow-restore/deployment-gate/follow-deployment-gate-run.cjs.txt), [probe snapshot](evidence/search-follow-restore/deployment-gate/follow-candidate-auth-gate.cjs.txt), [artifact hashes](evidence/search-follow-restore/deployment-gate/artifact-hashes.json). Input hashes were checked unchanged after the run. The probe intentionally collected all failures, so CLI exit 0 means completed collection, **not** a successful deployment gate.

Candidate-specific failures (each operation unexpectedly SUCCEEDED when the existing contract expected denial):

| Missing protection | Observed candidate behavior |
|---|---|
| Profile avatar length | Owner can write an oversized avatar URL |
| Initial profile counters | New account can create a profile with forged nonzero follower count |
| Address payload owner | Owner can put another UID in userId **inside their own address path**; this does not authorize writing another owner's path |
| Address field/schema validation | Malformed phone and unexpected fields accepted |
| Address creation timestamp | Owner can alter createdAt |
| Default-address pointer | Can reference an address that does not exist |
| Atomic default selection | One-sided default flag accepted |
| Default deletion consistency | Active default address can be deleted without clearing its pointer |

Positive bootstrap, owner address CRUD/default operations, guest/foreign-address denial, reciprocal Follow/Unfollow, foreign-profile/role protection, graph privacy and public/private video contracts pass. Graph match blocks are explicit; the public parent profile rule does not recursively authorize graph subcollections. No recursive catch-all was found that overrides their graph/addresses restrictions. Address path ownership remains enforced, but field/default consistency validations from `firestore.auth-session-hotfix.rules` are missing. Candidate profile creation whitelists fields but does not constrain initial counters; this matters because the application may fall back to stored counters when graph reads fail.

These are source-backed, Emulator-confirmed gaps in the existing candidate relative to prior Auth/Address protections, not a new Follow client regression. No unrelated delivery logic was changed to resolve them in this gate. The candidate is supplied in full for inspection and reproducibility, **not for approval to Publish in its current form**.

### Approval and rollback gate

1. Obtain the complete current Published Console policy/version for `mytiktokclone-f9789`; retain an immutable timestamped rollback copy. Do not treat an unverified historical backup as today's rollback file.
2. Reconcile the live policy with the required graph matches while preserving live bootstrap/address protections and all functioning permissions. Resolve the eight confirmed compatibility gaps before proposing a specific release file. Do not alter Search, Marketplace, delivery code or copyright algorithms.
3. Run the relevant complete-policy contracts, bind the final candidate/diff/log to its SHA-256, and request explicit approval for that exact file. **Approval is not requested for the currently failing candidate.** Agent deployment remains prohibited without approval.
4. Only after Admin approval/Publish confirmation, test through the installed APK with ordinary authorized A/B accounts. If regression occurs, Admin republishes the exact live rollback copy from step 1; no database deletion/reset/migration. No Blaze upgrade is required.

### Post-Publish acceptance checklist

| Case | Status at this gate |
|---|---|
| 1 Own Following list | BLOCKED |
| 2 Own Followers list | BLOCKED |
| 3 Avatar/name in lists | BLOCKED |
| 4 Open member profile | BLOCKED |
| 5 Follow authorized account | BLOCKED |
| 6 Both lists and counters | BLOCKED |
| 7 Unfollow | BLOCKED |
| 8 Server synchronization | BLOCKED |
| 9 Follow Feed | BLOCKED |
| 10 Restart persistence | BLOCKED |
| 11 Production privacy | BLOCKED |
| 12 Android Search regression after Publish | NOT RUN |

Latest observed production list status remains FAIL; no new successful deployment or client operation has been demonstrated. A/B test identities and permitted write scope are still required. No Admin SDK bypass is used for acceptance; Emulator fixture seeding is not production acceptance. Search source hashes still match the previously installed APK/test manifest; no rebuild is necessary.

USER ACCEPTANCE: **PENDING**.

## Outcome (prior restoration results)

Restored normalized substring matching for User/Video search, including one character, accents and continued typing without losing keyboard focus. The new APK was installed successfully using `adb install -r`; Search was exercised against actual Firebase content on Android. **Production Followers/Following lists still FAIL with permission-denied. Follow is not FIXED.**

Branch `master`; HEAD `1b6c583efc876bca4da4321e6089a10ff900ff4c`. Preserved existing staged/unstaged work. No reset, project revert, migration, deploy, commit/push/merge, uninstall, data clear, Word edits or unrelated feature changes.

## Historical reference and regression

Selected Flutter reference: `5ae816a6da02eb5d71c7b8300637b0b4b76ea40e`, an ancestor of master. Git source history establishes behavior, **not a previously accepted production release**; no old runtime evidence was available.

| Historical component | Source/schema/behavior |
|---|---|
| SearchRepository.searchUsers | `profiles`; normalized `username`, `fullname`, then contains; only empty query rejected |
| SearchRepository.searchVideos | `videos`; normalized description, hashtags, crop, growthStage, topic, username, then contains |
| ProfileRepository.getFollowing/getFollowers | `profiles/{uid}/following` or `followers`; member UID from document ID; resolve `profiles` by document-ID whereIn batches of 10 |

Blame traces matching to `51fcb37`, normalization/caps to `a1a2cab`. `6acbd1a` changes constructor only; there is no evidence it caused the functional regression. Native parent `8fc1a8b0318245e5fb7aad28309da396f4dfcbba` used prefix/hashtag search, and resolved graph members through users; that account/PII access and historical viewed-UID mistakes were not restored.

The newer uncommitted Search implementation depends on searchPrefixes/prefix ranges, checks only the first 50 documents in its fallback, omits video matching fields, and catches query exceptions as empty results. No evidence identifies a two/three-character minimum as the cause.

[Git history](evidence/search-follow-restore/git-history.json), [historical Search](evidence/search-follow-restore/historical-search_repository.txt), [historical Profile](evidence/search-follow-restore/historical-profile_repository.txt).

## Restored code and necessary adaptations

| File changed in this task | Behavior |
|---|---|
| lib/features/search/repositories/search_repository.dart | SearchPage, _containsPage, searchUsersPage, searchVideosPage; one normalized substring matcher |
| lib/features/search/providers/search_provider.dart | SearchResultsController; continuation, errors/retry, ignore stale responses |
| lib/features/search/layouts/search_screen.dart | Stable FocusNode; retain 400ms debounce/composing state; paged User/Video results; history saved only on submission |
| lib/features/profile/repositories/profile_repository.dart | Historical public-profile UID batch resolver; unavailable-member rows; sentinel pagination |

Search reads server documents in windows of at most 4 x 50, returns at most 20 matches, and resumes from the last examined document ID. An empty window with remaining data offers continuation instead of declaring final empty. Documents remaining in a fetched batch are not skipped. No production backfill/search-field migration is required. Substring scanning still incurs reads and latency on larger datasets; users may need to load more windows. It is not relevance-ranked full-text search.

Video queries enforce `isPublic == true`, `status == active`, `moderationStatus == approved` before retrieval and retain `videoAccess` copyright checks. Historical unsafe OR visibility logic and silent caps were not restored. User search uses public `profiles.username/fullname`; profile UID comes from doc.id. Video fields include description/title/hashtags/crop/growthStage/topic/username.

Member resolution uses `profiles` document-ID whereIn batches of 10, Source.server. Missing/malformed members remain explicit unavailable rows; batch errors fall back to per-member resolution. Graph query errors still propagate. Read limit+1, remove legacy `dump`, then take requested limit so the sentinel does not hide a next page.

All six Search tabs remain. Existing Product/Store and Techniques strategies remain unchanged. Auth/Session, counter fallback, Follow/Unfollow transactions, Follow Feed and green-ring code were not rewritten. Tests/support changed: `test/search_restore_test.dart`, `test/support/memory_firestore.dart`, `test/firestore/search_restore_rules_test.cjs`, optional production-candidate selection in `test/firestore/follow_published_rules_test.cjs`.

[Source diff against task-start snapshots](evidence/search-follow-restore/source.diff).

## Follow graph and actual production failure

Authoritative graph remains reciprocal documents `profiles/A/following/B` and `profiles/B/followers/A`, with `userID` pointing to the corresponding member UID. Counters normally derive from graph relations; the existing fallback displays stored profile counters when graph access fails. Android displays 5 Following / 3 Followers, which does **not** prove graph cardinality.

Project: `mytiktokclone-f9789`. Final-APK SDK/repository logs at device log time 21:23:58:

| Actor | Operation/path | Query | Server result |
|---|---|---|---|
| Firebase signed-in session | list `profiles/{uid}/following` | order by __name__, limit 51 | permission-denied |
| Firebase signed-in session | list `profiles/{uid}/followers` | order by __name__, limit 51 | permission-denied |

`ProfileRepository.watchConnections`, query/diagnostic around lines 390-400, fails before member-profile resolution. [Redacted SDK logs](evidence/search-follow-restore/android-follow-final.log), [Following screenshot](evidence/search-follow-restore/android-following-final.png), [Followers screenshot](evidence/search-follow-restore/android-followers-final.png), [visible counters](evidence/search-follow-restore/android-own-counters.png).

The supplied Published backup lacks graph subcollection matches. Parent profile read permission does not authorize subcollections. Runtime is consistent with missing access, but the current live Published version was not retrieved through an authenticated Console/API. Do not claim the backup is verified identical to today's live policy.

## Rules review and Admin handoff

All four files remain byte-identical to task start: `firestore.published.rules`, `firestore.follow-hotfix.rules`, `firestore.production-candidate.rules`, `firestore.rules`. No new candidate or Rules changes in this task.

Existing complete tested file: [firestore.production-candidate.rules](../../firestore.production-candidate.rules).

Absolute path: `C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/firestore.production-candidate.rules`.

SHA256: `60c507af9099dd1eb85135ba654b72b4e006098341bc746a633648b25d97192b`.

[Exact supplied-Published-to-candidate diff](evidence/search-follow-restore/existing-candidate.diff).

Relevant candidate graph permissions: owner reads own graph; signed-in users read public graphs subject to privacy; only the actor creates/deletes their own relations; getAfter/existsAfter require reciprocal state; no self-follow/spoofed UID or arbitrary other-profile/counter writes. Legacy root /following writes are disabled (allow write: if false); existing reads/data remain. Existing public profile read remains; no additional PII collection was opened for search.

**The existing candidate also includes Auth/Profile/Address/Cart and other changes from earlier work. It is not a Follow-only diff.** These were not edited here. Contract PASS is not approval of every pre-existing change. Admin must review the entire diff against live Rules; do not blindly publish local firestore.rules or the candidate.

Admin steps:

1. Firebase Console > project `mytiktokclone-f9789` > Firestore Database > Rules. Save the complete current Published policy and version/time as the rollback copy. Compare it to the supplied backup.
2. Review the full candidate and exact diff above. This instruction is superseded by the deployment gate below: do not Publish the current candidate because compatibility/security contracts failed. A corrected live-baseline policy must pass before requesting approval. If live policy differs, reconcile and retest first. No Blaze upgrade is required. Nothing has been deployed by the agent.
3. Confirm Published version and provide authorized test accounts A/B plus permitted Follow-write scope. Then verify server acknowledgement, both lists/counters, Feed/ring, restart, retry/offline and privacy through ordinary client SDKs.
4. Rollback by publishing the exact live policy saved in step 1 if regression occurs. Do not delete/migrate data. The old repo backup is a rollback target only if verified as the pre-deployment live version.

## Verification

- Flutter: **263 PASS, 0 FAIL, 6 SKIP**; baseline 254 preserved, 9 additional tests.
- Analyze: **0 errors, 0 warnings, 119 infos**; not a lint-free result.
- Debug APK build and update installation: PASS. No main-package integration test/cleanup runner was used.
- Emulator: **86 Follow contracts + 3 Search query contracts PASS**, using the hash-bound complete candidate. The 86 include expected-denial reproduction under the old Published backup; PASS there means the denial was reproduced. Positive/negative candidate contracts cover ownership/privacy, reciprocal state, relation-derived counters, forbidden profile/role changes and video regression. They are not production acceptance.
- Three additional SDK query contracts verify public-profile cursor reads, constrained public-video reads and UID member batches/missing member handling.

Evidence: [manifest](evidence/search-follow-restore/manifest.json), [Follow contracts](evidence/search-follow-restore/follow-contract/rules-results.json), [Search contracts](evidence/search-follow-restore/search-contract.json), [Flutter tests](evidence/search-follow-restore/flutter-test.log), [analyze](evidence/search-follow-restore/flutter-analyze.log), [build](evidence/search-follow-restore/flutter-build.log), [Emulator](evidence/search-follow-restore/emulator.log).

### SEARCH-01 through SEARCH-17

PASS below refers to actual Android/Firebase content unless otherwise qualified.

| Case | Status | Evidence or limit |
|---|---|---|
| SEARCH-01 a | PASS | android-search-a.png; 7 videos, keyboard focused |
| SEARCH-02 d | PASS | android-search-d.png; 4 videos |
| SEARCH-03 Vietnamese crossed d | PASS | android-search-d-stroke.png/json; actual Telex text verified |
| SEARCH-04 username substring | PASS | 23 finds helo123, 123, kakai123, 12345 |
| SEARCH-05 display-name substring | PARTIAL | nguyen hoai finds a real profile, but its username also contains that text; fullname-only covered in unit test |
| SEARCH-06 exact username | PASS | 123 finds @123 |
| SEARCH-07 one-character video query | PASS | a finds actual public videos |
| SEARCH-08 description substring | PASS | nang/accented equivalent finds the actual Bo Booth farming caption |
| SEARCH-09 hashtag | PASS | #boboth finds the corresponding video |
| SEARCH-10 accented Vietnamese | PASS | actual accented nang and crossed d; IME focused |
| SEARCH-11 unaccented Vietnamese | PASS | nang matches accented caption |
| SEARCH-12 continuous typing/keyboard | PASS | a/d/crossed-d/accented input; focus/composition evidence plus widget test |
| SEARCH-13 correct profile | PASS | result 123 opens profile 123/@123 |
| SEARCH-14 correct video/playback | PASS | matching thumbnail/caption; two different decoded frames two seconds apart |
| SEARCH-15 Back preserves search | PASS | returns to 123/User tab; video Back also retains search |
| SEARCH-16 nonexistent term | PASS | dss empty for current dataset |
| SEARCH-17 privacy | PARTIAL | constrained query and Emulator denial verified; authorized private production fixture not supplied |

[Android evidence directory](evidence/search-follow-restore/). `android-search-vietnamese-ime.png` contains the accidental query dss, not crossed d. `android-video-substring-booth.png` and video-back contain an IME-modified accented spelling, not literal booth; use hashtag and nang/accented screenshots as the exact matching evidence. `android-home-final.png` has no successful fresh UI dump and is not Home acceptance evidence.

Normal video playback incremented watch count 85 to 86. No Follow/Unfollow/order/address test writes were performed; do not claim globally zero production writes. Public Search results do not authorize modifying those users' Follow relations.

### FOLLOW-01 through FOLLOW-14

| Case | Status | Evidence or limit |
|---|---|---|
| FOLLOW-01 Following count displayed | PASS | 5 displayed via existing fallback; cardinality unverified |
| FOLLOW-02 Following list | FAIL | final APK server permission-denied |
| FOLLOW-03 Followers count displayed | PASS | 3 displayed; same fallback limitation |
| FOLLOW-04 Followers list | FAIL | final APK server permission-denied |
| FOLLOW-05 open member profile | BLOCKED | list cannot load |
| FOLLOW-06 Follow test account | BLOCKED | live Rules and authorized A/B required |
| FOLLOW-07 reciprocal list sync | BLOCKED | same prerequisites |
| FOLLOW-08 correct counts | BLOCKED | authoritative graph denied |
| FOLLOW-09 Follow Feed | BLOCKED | graph unreadable; no random-content fallback introduced |
| FOLLOW-10 Unfollow | BLOCKED | live Rules and authorized A/B required |
| FOLLOW-11 updated lists | BLOCKED | same prerequisites |
| FOLLOW-12 restart persistence | BLOCKED | no acknowledged production test relation |
| FOLLOW-13 privacy | PARTIAL | negative Emulator tests; production fixture unavailable |
| FOLLOW-14 other two Feed tabs | PARTIAL | regression tests pass; both Android tabs not fully reverified in this task |

## APK and final statuses

[New debug APK](../../build/app/outputs/flutter-apk/app-debug.apk): `com.example.toptop_flutter`, `1.0.0+1`, installed on Xiaomi 24069RA21C/API36.

APK file and installed SHA256: `158559a419a0ed4a04877cb3f02bd6065711eb915280aa8bf5b93f09f14c05f0`.

| Conclusion | Status |
|---|---|
| ORIGINAL SEARCH BEHAVIOR | PARTIAL |
| SINGLE CHARACTER SEARCH | PASS |
| USER SEARCH | PASS |
| VIDEO SEARCH | PASS |
| FOLLOWERS LIST | FAIL |
| FOLLOWING LIST | FAIL |
| FOLLOW/UNFOLLOW | BLOCKED |
| FOLLOW FEED | BLOCKED |
| FIREBASE PRODUCTION RUNTIME | PARTIAL |
| USER ACCEPTANCE | PENDING |

Historical matching is restored with the acceptance limits above; a historically accepted release cannot be proven from source alone. USER ACCEPTANCE remains PENDING per the explicit user requirement. Remaining prerequisites: confirm/review live Published policy, Admin deployment approval, and authorized A/B test scope. No overall FIXED claim.
