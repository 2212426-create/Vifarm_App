## Current closure — 2026-12-25: approved ownership3 complete, main-app source improvements

This is the current status and supersedes earlier OFF/0-of-3/publication-blocked checkpoints below; those remain historical evidence. The host publisher receipt is DEPLOYED_VERIFIED for mytiktokclone-f9789. Shipping base Ruleset17e6e843-2e85-4c42-8fa4-e562c3ea1597/hash69199addccffcbc2d4bf0d609bd6713f1330efb79004567ed6591857712538c1 led to active Ruleset7401d20b-67a8-42a2-9984-875d5327d420, candidate hash6c9fe948f82b8b44c5d50f1a4218593e817ce027f6d532242dcfc86d8c1af042. Compatible rollback remains173637db923379ba429504aee4a5dbe2b372b6c655aa3a34dbbbf8980234d2e8. VerifiedAt2026-12-25T11:03:05.191Z; release updateTime11:03:02.278814Z. Three real compiler tests,0 ERROR/0 new WARNING; four inherited warnings. Two policy attempts=create Ruleset + activate release;0 business database writes by publisher. Approved group-only diff/shipping preservation/semantic baseline/no-policy-drift guards retained. Publisher was not rerun by this agent. Fresh two snapshots establish key-order serialization defect; historic hash-only snapshot cannot prove every historic difference was representational.

After verified receipt, main feature enabled with existing validation/transaction/Rules checks. Exactly3/3 approved UI operations completed with existing Seller/Buyer UIDs: Seller create group TkSKNZo8nyrYY83APCdW (owner Seller/revision0); Seller transfer once (owner Buyer/revision1); Buyer close. createdBy remains Seller, exactly two original members, zero message documents, one transfer. Both browsers reloaded: Seller lost owner controls; Buyer received them and successfully closed the group. Final reload both shows closed read-only state with no sending. Invariant hash outside owner/revision/closed unchanged: bb8dfb660c995b4e74a57fc625b18efdf743a386ae4fe62ba239de8aa2fcbd7f. Create preview lastMessage is metadata, not a message document. No second group/message/denied production write/compensation. Evidence: approved-owner3-execution.json, approved-owner3-results.json, stage-server snapshots and profile-read-owner3-* under .tooling/chrome-acceptance.

Main-app changes: group creation paths now explicitly initialize ownerId/revision; Inbox create icon has tooltip. Recipient picker uses public canonical profile, fullname plus @username and disables missing profiles; this last label improvement has source/compile verification, not a repeated live transfer. Buyer fullname12345 and usernamehihi refer to the same verified UID, not a wrong-account incident.

F33 Nearby now reuses existing UID-aware30-document cursor pager instead of silently stopping at200 products. Both tabs use geometric radius across province borders and only valid coordinates; no fake0 distance. Manual-origin distance explicitly says distance from region center; GPS says distance from current location. Store/product failures have Retry and product continuation distinguishes incomplete scans. Store address uses theme text color in dark mode. No coordinate/fixture/index/backend change. Pure distance/label regression PASS. Edge UI with real Open-Meteo Lâm Đồng manual weather and product empty state at20km PASS; no positive-radius/GPS/page2 E2E claim.

F30 corrupt notification snapshots now produce errors instead of fake empty success; absent data remains empty. Parser retains target/read state and sorts newest first. Stream/read writes recheck UID; read validates ID and rechecks after session renewal. Loading/error retry no longer shows stale refresh as success, and unknown actions get generic text. Pure parser regression PASS; Chrome Seller loaded existing notification list read-only without tapping any tile. No read-state write, Outbox activation or delivery claim. Existing routing/access checks retained.

Final selected analyzer:0 ERROR,0 WARNING,16 INFO brace-style diagnostics. CLI ends1 because external Dart telemetry timestamp write is denied; do not report clean CLI exit. Format applied successfully before the same telemetry error. Both official Flutter Tools reloadSources returned Success after final source formatting. Pure current Dart VM regressions executed successfully; Flutter widget execution remains BLOCKED by SDK cache lockfile. No SDK replacement or extra environment. Admin Dashboard source already masks failed totals instead of0, so no speculative Admin source edit was made.

The complete current33-row/eight-column matrix is VIFARM_F01_F33_CURRENT_MATRIX.md, with exact report requirements also in main-first-f01-f33-current-matrix.json. Implemented-but-unaccepted paths are distinguished from proven missing source, environment blockers and deliberate media deferrals. No outstanding whole F-code is labeled unimplemented without evidence.

Budgets: ownership3/3 now exhausted; old21 package closed; biography2/2 closed and original nông dân/full profile hash0159315ed6fc1b26ab305a68c4e15394b3abc7d1e47477dcce9fe28f05e634c2 preserved as accepted; social/journal8/13 unchanged and not reusable; video opens2/2 exhausted. No new write package executed/proposed as necessary here. Old products/stock89kg, hidden test SKUs1kg each/cart5kg250000/default address/orders/direct9 messages/old closed group3 messages/journals remain outside new writes. No fresh full protected-data audit was run merely to repeat prior evidence. Outbox OFF; delivery not PASS. No policy outside approved candidate, IAM/billing/index/SDK/algorithm/dataset/Word/media upload/worker/replay/Android/APK/commit/push. lib/main.dart and retained sessions kept.

Next independent work: continue source-led account/search/knowledge/Admin/notification lifecycle fixes only when a concrete defect is established. Notification route/read mutation acceptance would need its own exact target/budget approval; GPS acceptance requires actual permission/coordinates. Media-dependent F31/F32 remain BLOCKED live; do not rescan the same five videos or reuse old allowances. No additional production write is authorized by this checkpoint.


---

## Historical checkpoints (not current status)

# F12 ownership contract review - not deployed

This replaces the earlier proposal to change createdBy. That proposal is withdrawn: creation provenance must remain immutable.

## Field meanings and source coverage

| Use | Finding and change |
|---|---|
| Creation | CreateGroupBottomSheet and legacy helper set createdBy. Preserve it as the initial creator. |
| Management UI, member badge/header, add/remove/close | Use central groupOwnerId: ownerId when present; otherwise legacy createdBy. |
| Membership changes | Retain current owner, not historical creator. Original creator may leave after transfer. |
| Read/send, Inbox, unread/seenBy | Governed by memberIds and open/closed state; transfer changes no member or message. |
| History/audit/createdAt | Preserve sender, actor, original creator and all existing content. |
| Inventory/private export/offline planning | Keep creator, current owner and revision independently; validate current-owner membership. Pure offline tests PASS; no migration executed. |

Only transferred groups acquire ownerId and ownershipRevision. The transaction checks session, expected owner, exact membership set, expected revision, open group and recipient membership. Revision prevents stale replay after A -> B -> A. Existing groups need no migration. Rules verify recipient account status/lifecycle without granting the client access to private account records.

## Exact reviewed artifacts

Base last verified by shipping deployment: projects/mytiktokclone-f9789/rulesets/17e6e843-2e85-4c42-8fa4-e562c3ea1597.

Base SHA256: `69199addccffcbc2d4bf0d609bd6713f1330efb79004567ed6591857712538c1`

Candidate SHA256: `6c9fe948f82b8b44c5d50f1a4218593e817ce027f6d532242dcfc86d8c1af042`

Compatible rollback SHA256: `173637db923379ba429504aee4a5dbe2b372b6c655aa3a34dbbbf8980234d2e8`

Standalone policies, exact diff and security evidence: .tooling/chrome-acceptance/group-ownership-review/. No repository/deployed Rules file changed. Policy bytes outside the chats block match the shipping base. The supplied host preflight verifies the active release and exact base hash; see the current verification below.

## Exact policy diff summary

Within match /chats/{chatId} only:

```text
function currentOwner() {
  return resource.data.get('ownerId', resource.data.createdBy);
}
```

- validMembers retains currentOwner instead of the original creator.
- Creation permits omitted fields (legacy), or ownerId equal to authenticated creator and integer ownershipRevision0. Forged owner/initial revision denied.
- Existing management/self-leave branches compare currentOwner; their allowed field lists remain unchanged.
- Add this transfer-only OR branch under existing isMember() && activeGroup():

```text
(request.auth.uid == currentOwner() && validMembers() &&
  request.resource.data.diff(resource.data).affectedKeys()
    .hasOnly(['ownerId', 'ownershipRevision']) &&
  request.resource.data.ownerId is string &&
  request.resource.data.ownerId != currentOwner() &&
  request.resource.data.ownerId in resource.data.memberIds &&
  get(/databases/$(database)/documents/users/$(request.resource.data.ownerId))
    .data.get('status', 'active') in ['active', 'warned'] &&
  get(/databases/$(database)/documents/users/$(request.resource.data.ownerId))
    .data.get('lifecycleState', 'active') == 'active' &&
  request.resource.data.memberIds == resource.data.memberIds &&
  resource.data.get('ownershipRevision', 0) is int &&
  resource.data.get('ownershipRevision', 0) >= 0 &&
  request.resource.data.ownershipRevision is int &&
  request.resource.data.ownershipRevision ==
    resource.data.get('ownershipRevision', 0) + 1)
```

No branch can change createdBy. No new public account reads, role/member grants, message mutation, shipping or other collection changes.

## Actual verification

Candidate: PASS Firestore Emulator, isolated demo-vifarm-group-owner namespace. Fourteen focused conditions PASS: owner to valid member; ordinary member denied; outsider/unauthenticated denied; closed denied; left/removed recipient denied; banned recipient denied; unrelated fields/provenance immutable; revision/self-transfer denied; old/new-owner admin rights; creator can leave; membership governs reads/send; legacy/forged creation; two simultaneous transfers commit once; round-trip stale replay denied.

Compatible rollback: three additional conditions PASS: freeze transfers while keeping current-owner admin rights; preserve creator/history and revoke removed-creator reads; legacy owner behavior remains valid.

Two pure Node audit/planner tests and pure Dart ownership-model checks PASS. Related Flutter source/tests analyzed with no errors or warnings. Widget execution remains BLOCKED by SDK cache lockfile; no widget PASS claim. Source compiles through official Flutter Tools on both retained browser runtimes. Production ownership writes0; policy writes0; feature flag OFF.

Real Firebase Rules API preflight: PASS from the supplied Windows host result, superseding the earlier local ADC blocker. Active Ruleset remains projects/mytiktokclone-f9789/rulesets/17e6e843-2e85-4c42-8fa4-e562c3ea1597 with base SHA256 69199addccffcbc2d4bf0d609bd6713f1330efb79004567ed6591857712538c1. Candidate and compatible rollback compile without ERROR. All four WARNINGs already existed in the shipping baseline: unused validProjection (442), invalid function name getAfter (443), invalid variable name request (444,445); none is introduced in the changed group block. Two nonpersistent Rules test requests; zero policy/database writes; releaseUnchanged=true.

All nine group metadata documents were covered, with zero existing ownerId/ownershipRevision fields. Metadata fingerprint: 9a1676f3bb950bd65b5f5ada3f5c37f5a8faf22704e34480fc56baec12dfae7f. Local candidate and compatible rollback bytes were rehashed and match the stated SHA256 values. Normal group-name/avatar/member/closed updates, pin and read-state branches have restricted affectedKeys and cannot modify ownership fields. Explicit invalid/null ownerId never falls back to createdBy: Map.get defaults only when the key is absent. createdBy remains immutable. Read/send remain membership-based. This is a preflight PASS, not production deployment or transfer acceptance.

## Separate preflight/deploy approval and safe rollback

Host command, reads and non-persistent compiler tests only:

```powershell
node .\scripts\inspect_vifarm_group_owner_rules_readonly.cjs mytiktokclone-f9789
```

It verifies active release/base hash, candidate/rollback hashes and security evidence; saves current Rules/release; reads ownership metadata only (no transcript), stopping if existing ownerId/revision fields require compatibility review; compiles both policies with Rules :test; verifies release unchanged. No apply mode, Ruleset creation or PATCH.

After a passing preflight and explicit approval: recheck active release and hashes immediately before publication, preserve backup, publish only reviewed policy, and verify active bytes. No UI feature enablement or live transfer without its separate authorization.

Rollback must preserve completed ownership changes. Disable the UI feature and publish the reviewed compatible rollback policy only while our candidate is still active. That policy retains ownerId-based authority and removes the transfer branch. Verify active bytes and leave data intact; stop if another release is active. Do not blindly restore the creator-only shipping base after any transfer, because that would silently return admin rights to the initial creator. Any later return to the old base requires a separately reviewed compatibility/data decision.

## Conditional policy publication authorization — 2026-12-25

The user subsequently authorized publication of the exact candidate SHA256 above, conditional on fresh project/release/base/hash/compiler/diff/ownership-metadata checks and no drift. Live group creation/transfer acceptance remains separately unapproved. The feature flag remains OFF.

Prepared scripts/publish_vifarm_group_owner_rules.cjs: fixed hashes/project/endpoints, group-only diff, prior14+3 security evidence, fresh owner metadata, real nonpersistent compilation of base/candidate/rollback with no new warnings, complete bounded Ruleset search/reuse, creation-intent persistence, release updateTime checks before publication, supported PATCH schema, and active source verification afterward. No automatic retry or rollback; no Firestore data, RTDB, Storage, IAM or index write. A compatible rollback is allowed only while the approved candidate remains active without release drift.

Seven focused offline publication tests PASS: candidate reuse, create once, release drift, compiler failure, hash mismatch, lost creation ACK and compatible rollback. Actual apply attempt in this environment STOPPED at credentials with EACCES to OAuth, before compiler requests or policy writes. The previous host preflight PASS is preserved; it does not replace the script's fresh checks at publication time.

Required Windows host command from the repository root:

```powershell
node .\scripts\publish_vifarm_group_owner_rules.cjs mytiktokclone-f9789 --apply-approved
```

No production policy deployment success is claimed until the host returns a verified receipt. Minimum separate live acceptance proposal:3 operations, documented in VIFARM_GROUP_OWNERSHIP_ACCEPTANCE_SCOPE.md.

### Ownership drift: exact demonstrated cause and historical limit

Host observation10:33:36Z verifies mytiktokclone-f9789; active shipping Ruleset17e6e843-2e85-4c42-8fa4-e562c3ea1597/hash69199addccffcbc2d4bf0d609bd6713f1330efb79004567ed6591857712538c1. Candidate6c9fe948f82b8b44c5d50f1a4218593e817ce027f6d532242dcfc86d8c1af042 and compatible rollback173637db923379ba429504aee4a5dbe2b372b6c655aa3a34dbbbf8980234d2e8 unchanged. True compiler both PASS,0 ERROR,0 new WARNING; inherited4 warnings unchanged. Release unchanged across observation;2 nonpersistent compiler tests,0 policy/data writes by inspector. Candidate is NOT active.

Both metadata reads cover exactly9 documents, no ownerId/ownershipRevision present. Document order, createTime/updateTime and all five masked ownership fields are equal for every document. Only fields-key ordering differs in6szjXvmjq922qlnyXcRI,WSqNMuTfSexLWVkpm5nu,ZPJNTELCql5esfHHA4Bm,l3NMqG0pMaeDsME60zY3. Other5 documents have no representation difference. No new/deleted group or creator/member/closed/owner/revision value change. Raw JSON hashes5046a774a7e74e72ba03d4af1bfd533d87f76c81287a19af5b395d458baeff7f versus8997297dc7d6875ba2bb9693782d65430c8f62dae401c6fc635e5f618e5d3c66 differ solely due key order in this observed pair. Old9a1676... preflight has only a hash, so its historical semantic equality cannot be proved. Do not claim broader historical drift was disproved.

### Publisher fix without running publication

New scripts/group_owner_metadata.cjs canonicalizes sorted document IDs/object fields and Firestore typed Values. Int64 numeric/string encoding normalized without precision loss; actual integer/double/string/null types retained; absent/null/empty remain distinct. Array/member ordering remains significant. Nanosecond timestamp strings preserved. Retains raw JSON and raw hash, complete canonical masked-snapshot hash and separate ownership hash. Both observed snapshots have full canonical hash28a943513d28fcdc8dab2599a81d5e2513cf027c610b371d47fc754201babcb2 and typed ownership hashb1a448a0e00bc24814f80c57b4745dd4b7c41a0cc7f17b8ed3fb0c4117c332b9. These are new typed encodings; they do not change Rules bytes or rewrite stored data.

Publisher derives verified current baseline from the supplied raw two-read host evidence, bound to project/release/compiler/hashes. That exact semantic state is pinned so a later diagnostic cannot silently rebase ownership. Every owner/revision/creator/member/closed/type/presence/document-set change still stops before policy writes. Transport timestamps are classified separately and retained in full evidence. Every fresh publisher metadata read saves its own raw snapshot and fingerprints, including failed preflight. Existing policy release/updateTime/hash/compiler/diff/reuse/creation-intent/PATCH/rollback guards retained. Exact diff: group-ownership-review/publisher-canonical-fix.diff, plus new helper file. No candidate/rollback content edit. Production publisher NOT executed in any mode this turn; only offline mocked regression.

PASS28 directly related offline regression conditions include key/doc ordering, nanosecond transport timestamp classification, all ownership fields, new/deleted docs, absent/null/empty, numeric type/precision, pinned-baseline rebasing denial, actual Ruleset/timestamp drift stops, candidate reuse, create-once, lost ACK, compiler/hash stops and compatible rollback. No emulator/broad QA/business replay. Ready for a future host-controlled publication only after fresh base/hash/compiler/semantic ownership/release checks inside the corrected script; one future command: node .\scripts\publish_vifarm_group_owner_rules.cjs mytiktokclone-f9789 --apply-approved. Not executed this turn. Feature OFF; conditional group scope0/3, no group created.
