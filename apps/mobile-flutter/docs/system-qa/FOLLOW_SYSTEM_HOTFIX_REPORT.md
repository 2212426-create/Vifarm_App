# Follow system hotfix — Published Rules baseline

**Chưa FIXED production. RULES DEPLOYMENT: BLOCKED — WAITING FOR ADMIN APPROVAL / PUBLISH CONFIRMATION.** Published Rules đã được người dùng cung cấp và đã được dùng để tái hiện/sửa lỗi; không còn blocker thiếu Rules. Chưa có xác nhận Publish hoặc hai tài khoản production test được phép ghi.

## Nguyên nhân thực tế

HEAD `1b6c583efc876bca4da4321e6089a10ff900ff4c`. Working tree vốn có staged/unstaged/untracked changes; không reset/revert/commit/push/merge. Chỉ thay 4 file Dart liên quan Follow, bổ sung test/Rules/tài liệu và SDK integration_test. Không tiếp tục Delivery/Marketplace/AI, không sửa Word, Firebase project hoặc CloudinaryMediaService.

Published snapshot gốc nằm tại [firestore.published.rules](../../firestore.published.rules), lưu toàn bộ nội dung người dùng cung cấp, UTF-8 không BOM. File có 529 dòng theo `splitlines()`; số dòng hiển thị trong Console có thể tính thêm dòng cuối. SHA256 `492DF2BD5C905AC3EB1AF2861CFE421CFBA83135110B7844CC9DEF8E9A5F8C87`. Đây là snapshot người dùng xác nhận, không giả là bản được API quản trị tải độc lập/version mới nhất.

**Lỗi chính là thiếu nested match dưới `profiles`, không phải dưới `users`:**

| Thao tác hiện tại | Path / query | Published trước sửa | Thành phần đầu tiên thất bại |
|---|---|---|---|
| Follow state / vòng xanh | `profiles/A/following/B`, document listener/get | Không có match | get quan hệ bị permission-denied |
| Following list | `profiles/A/following`, listener, limit 50; không where, mặc định document-ID order | Không có match | list quan hệ, trước khi hydrate `profiles/B` |
| Followers list | `profiles/B/followers`, cùng dạng query | Không có match | list quan hệ |
| Follow transaction | get `profiles/B` → get `profiles/A/following/B` → set hai mirror | Parent profiles read được; subcollection không được | get following, trước commit |
| Unfollow transaction | Cùng hai read → delete hai mirror | Tương tự | get following, trước commit |
| Counter hiện tại | Đếm tài liệu quan hệ, loại sentinel `dump` | List không được phép | Query quan hệ; không phải lỗi ghi counter hiện tại |
| Follow Feed | Auth A → `profiles/A/following` → author IDs → video query | Bị chặn từ nguồn IDs | list following; không phải Cloudinary/player |
| Counter write kiểu cũ | `users/A.following`, `profiles/B.followers` | Users whitelist không cho counter; profiles không có write grant | Bị từ chối; không mở whitelist để né lỗi |

`allow read` của `profiles/{userId}` không áp dụng cho subcollection. Root `/following/{id}` cũng không bao phủ `profiles/A/following/B`. Emulator với nguyên bản Published đã tái hiện các denial này, khác với root `firestore.rules` local có read graph rộng. Không dùng root file local để ghi đè production.

## Schema và các client

- Nguồn chính thức Flutter: `profiles/{UID}`; A Follow B tạo `profiles/A/following/B = {userID: B}` và `profiles/B/followers/A = {userID: A}`. Document ID là counterpart UID; không lấy UID từ username hoặc tin vào field legacy bị sai.
- `ProfileRepository._setFollow` dùng một transaction, actor phải khớp Auth UID, khóa thao tác đang pending. Sau server ACK mới trả thành công. Retry dùng cùng document ID. Unfollow lặp không giảm một counter lưu sẵn nào.
- Profile, Search, Follow lists và Feed dùng `relationshipStatusProvider`/FollowButton hoặc FeedAuthorAvatar chung. Vòng xanh và dấu cộng hiện có được giữ; avatar mở hồ sơ, không dùng avatar để Unfollow.
- `followers`/`following` trong users/profiles là **counter legacy, không còn authoritative**. UI Flutter dùng relation count streams; `syncFollowCounts` trả count từ `Source.server`, không ghi chéo hồ sơ. Không tạo counter âm hoặc tăng nhiều lần do retry.
- Legacy Android cũng dùng nested **profiles**, nhưng ghi hai phía bằng hai `.set()`/`.delete()` độc lập và ghi counter sau đó. Cách này không được hotfix cho phép: cần cập nhật/retire client legacy trước rollout; không nới Rules để chấp nhận one-sided writes.
- Admin Web `Users.tsx`/`UserModal.tsx` vẫn đọc counter legacy. Các số đó không được coi là count authoritative; client Admin/legacy cần chuyển sang relation aggregation được cấp quyền hoặc trusted aggregator. Không backfill/migration production trong đợt này, không cấp quyền sửa profile người khác để đồng bộ UI cũ.
- Không tìm thấy supported Flutter/Admin/Legacy source dùng root `/following` như nguồn graph. Candidate khóa client write ở root, giữ nguyên tài liệu và quyền read cũ; không đoán ownership field và không xóa dữ liệu legacy.

[Bản đồ đọc/ghi với file và dòng](evidence/follow-hotfix/follow-source-references.json). [Các file Dart thay đổi, hash và dòng symbol](evidence/follow-hotfix/changed-source.json).

Đã tìm riêng các call-site `.collection('following')` trên mã Flutter/Admin/Legacy và services, loại build/dependency folders: [context từng call-site](evidence/follow-hotfix/following-collection-call-sites.json). Không có service call-site hoặc supported root `/following` writer được tìm thấy. Đây là tra cứu Social Graph, không phải một đợt kiểm toán Database mới.

## Bản Rules hoàn chỉnh

Candidate: [firestore.follow-hotfix.rules](../../firestore.follow-hotfix.rules), 579 dòng. SHA256 `73D66FA63B2B54C3E23C974D3EAA821913900088CE46C00B89C33EE14CA830E8`. [Manifest](evidence/follow-hotfix/rules-manifest.json).

Thay đổi giới hạn ở:

1. Helper Social Graph và match Followers/Following dưới đúng `profiles/{userId}`. Owner đọc graph của mình; viewer đã đăng nhập chỉ đọc graph public khi cả users/profiles đều không private. Một flag private đủ chặn outsider. Quyền PII document không được mở thêm.
2. Actor đang active mới ghi. Không Follow chính mình/sentinel; target account/profile phải tồn tại và không banned. Payload đúng một field `userID`, khớp path. `getAfter` kiểm mirror khi create/update; `existsAfter` yêu cầu mirror không còn khi delete. One-sided, impersonation, metadata tùy ý bị chặn. Có thể sửa legacy edge một phía thành cặp đúng bằng transaction hợp lệ, không chạy sửa dữ liệu hàng loạt.
3. **Không thêm quyền counter write**. Count từ quan hệ được server xác nhận; max access budget 6 calls/write, 12 cho cặp 2 writes trước caching, trong giới hạn 10/20. Private graph không tự public chỉ để lấy count.
4. Public video read phải approved + explicit public + active; owner/staff vẫn có quyền của họ. Giữ nguyên mọi nhánh write/moderation/copyright. Flutter query đã có đủ public/approved/active và author-ID chunks tối đa 30. Không tự approve video cũ hoặc đổi privacy.
5. Root `/following` write bị khóa; các policy ngoài phạm vi được giữ nguyên, gồm cả những hạn chế/vấn đề baseline đã biết. Đây không phải chứng nhận an toàn toàn Database.

[FOLLOW_RULES_DIFF.md](../../FOLLOW_RULES_DIFF.md) có toàn bộ unified diff, giải thích từng quyền, lookup budget, hướng dẫn Publish và rollback. [Diff thuần](evidence/follow-hotfix/rules.diff). `firebase.json`, root `firestore.rules`, index files và alternate Rules không bị ghi đè. Emulator dùng riêng `firebase.follow-emulator.json`, project `demo-vifarm-follow`, Firestore 8186/Auth 9198.

## Sửa mã nguồn

| File | Nội dung |
|---|---|
| `lib/features/profile/repositories/profile_repository.dart` | Giữ cặp transaction; thêm diagnostic phân biệt read/commit và ACK; chặn sentinel/UID sai; server count refresh không ghi profile; một profile thiếu/hỏng chỉ thành row lỗi rõ, không làm mất các row hợp lệ |
| `lib/features/profile/providers/profile_provider.dart` | Chờ Auth restoration, theo `idTokenChanges`; đổi account/sign-out/refresh làm mới query; không trả stale list thành công khi signed-out |
| `lib/features/profile/layouts/follow_list_screen.dart` | Row riêng cho deleted/error profile, retry thật; phân biệt yêu cầu đăng nhập/quyền/kết nối; không biến relation permission-denied thành empty |
| `lib/features/video_feed/repositories/video_repository.dart` | Bỏ hard limit 300 authors; bỏ ID trùng/sentinel; mọi author được đưa qua nhóm tối đa 30, mỗi query limit 50 và giữ nguyên access predicates |

Follow list có tải thêm từng 50; counts không cắt theo page hiển thị. Feed vẫn là bounded first page tối đa 50 video sau merge, chưa phải archive cursor pagination toàn bộ lịch sử. Nhiều tác giả gây chi phí đọc tuyến tính theo số nhóm; không lấy toàn collection video. Không gọi bounded first-page test là đã nghiệm thu infinite pagination/quota ở production.

## Kiểm thử thực tế đã chạy

| Lớp | Kết quả / giới hạn | Bằng chứng |
|---|---|---|
| Nguyên bản Published và complete candidate | **86 PASS**: tái hiện denial cũ, positive/negative graph, privacy, idempotency/concurrency, direct bypass attacks và so sánh regression ngoài Follow | [Log](evidence/follow-hotfix/full-rules-emulator.log), [từng case](evidence/follow-hotfix/rules-results.json) |
| Android FlutterFire SDK + Repository thật, official Auth/Firestore Emulator | **1 integration scenario PASS**, gồm nhiều checkpoint: server-source mirrors/counts/feed, concurrent retry, fresh SDK session, denial impersonation/counter/private video, Unfollow lặp, actual avatar plus/ring và shared FollowButton | [SDK log](evidence/follow-hotfix/android-sdk-emulator.log), `integration_test/follow_firestore_test.dart` |
| Flutter full unit/widget | **233 PASS, 6 SKIP**, bảo toàn 228 baseline, thêm 5 regression có mục tiêu | [Log](evidence/follow-hotfix/flutter-test.log) |
| Analyze | **0 error, 0 warning, 95 info**, exit 1 do info | [Log](evidence/follow-hotfix/flutter-analyze.log) |
| Debug APK chính | **PASS build**, chưa khôi phục cài thành công trên thiết bị — xem sự cố bên dưới | [Build](evidence/follow-hotfix/flutter-build.log), [manifest](evidence/follow-hotfix/apk-manifest.json) |

Emulator suite chạy **toàn bộ** Published/candidate, không chỉ fixture 21+22 cũ. Các test gồm: direct guest batch write, A tạo/xóa thay B, self/sentinel, banned actor/target, mismatch metadata, one-sided create/delete, sửa role/email/counters trong cùng batch, count âm/tự tăng, private graph theo cả hai alias, private/hidden/pending/rejected/legacy video, repair one-sided edge, orphan cleanup, concurrent transactions. Các operation không liên quan được so sánh trước/sau với cùng fixture/outcome: cart ownership, user field whitelist/role escalation, profile read, group membership, order read, store read, moderator/creator rights, địa chỉ ngoài scope tiếp tục denied.

SDK test dùng hai Auth Emulator users và FlutterFire plugin thật trên Android, đúng Repository. Fixture setup đặc quyền chỉ ở **demo Emulator**; các assertion dùng client FirebaseAuth/Firestore chịu Rules. Các read xác minh mirror có `isFromCache=false`, count dùng Source.server. Không dùng Admin SDK/cache làm bằng chứng production. Video Emulator chỉ là metadata fixture, không phải video thật được phát trên Firebase production. Fresh SDK session không thay thế nghiệm thu force-stop/restart ứng dụng thật.

Năm test mới: Auth readiness/sign-out; row malformed/missing vẫn giữ row hợp lệ; server counts không ghi profile; self/sentinel/actor guard; 301 authors chia đúng 11 secure queries, không rơi tác giả. Sáu skipped tests cũ thuộc RecSys integration, không xóa/skip thêm test. SDK integration_test thêm 6 dependency dev/SDK, không nâng version dependency đang có; [pub get](evidence/follow-hotfix/pub-get.log).

## Sự cố QA cần báo rõ

Integration runner đã dùng cùng `applicationId` **com.example.toptop_flutter**. Flutter Tools phiên bản này mặc định `flutter test --uninstall=true` (`commands/test.dart:300–305`; cleanup trong `test/integration_test_device.dart:147–150`), nên đã gỡ ViFarm sau SDK test. Đây là sai sót cấu hình kiểm thử của agent, không phải lỗi Follow hay lỗi người dùng.

- `pm path` sau test xác nhận app không còn được cài. Không có lệnh xóa/migration Database production; mọi fixture write/clear chỉ ở demo Emulator. **Không khẳng định giữ được dữ liệu/cache/session/draft chỉ lưu trên máy**; có thể phải đăng nhập lại sau cài lại. Dữ liệu server không được dùng để che khuất tác động local này.
- APK chính đã build lại. Khôi phục cài qua ADB chưa thành công: Android PackageInstaller ghi `INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`. Đã dừng attempt đang chờ, không bypass sự từ chối của thiết bị. Cần người dùng cho phép cài lại hoặc tự cài [APK chính](../../build/app/outputs/flutter-apk/app-debug.apk).
- Runner hiện **fail-fast** nếu không có QA host riêng với `applicationId=com.example.vifarm_follow_qa`, đồng thời bắt buộc `--no-uninstall`. Không chạy test trên appId production nữa. Rerun trên host tách riêng **NOT RUN**, đang chờ thiết bị; không gộp kết quả cũ thành PASS của isolation mới.
- [Incident record](evidence/follow-hotfix/qa-install-incident.json). Không tạo ảnh Android mới giả khi app chính chưa được khôi phục. Script read-only mới đã dừng ở lỗi mở app, không coi là runtime PASS.

## F01–F20: production chưa được nghiệm thu

| Case | Official Emulator / SDK evidence | Firebase production sau Publish |
|---|---|---|
| F01 Follow A→B ACK | PASS SDK transaction và server reads | BLOCKED |
| F02 Following A có B | PASS SDK repository + server edge | BLOCKED |
| F03 Followers B có A | PASS SDK B + server mirror | BLOCKED |
| F04 Following count A | PASS server-derived count | BLOCKED |
| F05 Follower count B | PASS server-derived count | BLOCKED |
| F06 Feed có video public B | PASS SDK metadata query, không nghiệm thu playback fixture | BLOCKED |
| F07 Vòng xanh | PASS actual widget + SDK state trong Emulator | BLOCKED |
| F08 Retry/spam không trùng | PASS concurrent SDK/Rules cases | BLOCKED |
| F09 Restart giữ quan hệ | PARTIAL — fresh SDK session; chưa force-stop app production | BLOCKED |
| F10 Unfollow | PASS SDK ACK | BLOCKED |
| F11 Hai lists cập nhật | PASS repository/server edges | BLOCKED |
| F12 Hai counts đúng | PASS server-derived zero sau lặp | BLOCKED |
| F13 Feed cập nhật | PASS SDK empty sau Unfollow | BLOCKED |
| F14 Vòng xanh biến mất | PASS actual widget/shared button | BLOCKED |
| F15 Follow lại | PASS Rules / SDK widget | BLOCKED |
| F16 Account chưa Follow | PASS authorized empty + zero + empty feed | BLOCKED |
| F17 Mất mạng không ACK giả | PARTIAL — rollback unit/widget; SDK offline scenario NOT RUN | BLOCKED |
| F18 Third-party mutation bị chặn | PASS direct attacks + native SDK denial | BLOCKED |
| F19 Dành cho bạn | PASS exact full-policy public query; fresh production playback NOT RUN | BLOCKED |
| F20 Lâm Đồng | PARTIAL — cùng public policy, source filter không đổi; fresh production playback NOT RUN | BLOCKED |

Production denial trước sửa đã có trong [báo cáo baseline](SOCIAL_DELIVERY_REOPEN_REPORT.md) và log đã che UID. Không dùng lại ảnh APK trước hoặc UI Emulator làm ảnh nghiệm thu APK mới. Runtime project trước sửa là mytiktokclone-f9789/(default), Auth signed-in; direct get/list quan hệ bị từ chối. Với Rules chưa Publish và chưa có authorized A/B write scope, không thử Follow/Unfollow tài khoản cá nhân để dựng F01–F20.

## Publish / rollback / tiếp tục

1. Admin mở **Firebase Console → mytiktokclone-f9789 → Firestore Database → (default) → Rules**. Sao lưu nội dung Published/version/time hiện tại và so sánh với file gốc đã cung cấp. Nếu Console đã thay đổi, dừng để merge/retest.
2. Review [FOLLOW_RULES_DIFF.md](../../FOLLOW_RULES_DIFF.md), đặc biệt privacy aliases, counter deprecation, legacy sequential clients và strict public-video fields. Sau phê duyệt, paste **toàn bộ** [firestore.follow-hotfix.rules](../../firestore.follow-hotfix.rules) và **Publish**. Không paste root file local hoặc đoạn fixture.
3. Gửi xác nhận Publish time/version. Cài lại APK chính được cung cấp, đăng nhập lại nếu cần, mở lại app để restart listener. Cấp hai tài khoản test và phạm vi được phép ghi Follow/Unfollow.
4. Chạy F01–F20 với read xác minh từ server, hai tài khoản, restart/offline/UI. Nếu còn lỗi, ghi operation/path/code đầu tiên; không sửa Database khác theo phỏng đoán.
5. Rollback: Publish lại đúng backup pre-deploy/version. File gốc là rollback chỉ khi còn khớp backup đó. Không xóa relations; không reset data; old denial có thể quay lại. Các bước chi tiết và diff đầy đủ ở tài liệu đi kèm.

### Reproduce SDK test an toàn trong lần sau

Không chạy integration target trực tiếp bằng appId production. Chuẩn bị host riêng dưới `.dart_tool/follow_qa_host` bằng `flutter create --project-name vifarm_follow_qa --org com.example --platforms android .dart_tool/follow_qa_host`; xác minh Gradle applicationId đúng `com.example.vifarm_follow_qa`. Host pubspec dùng dependency `toptop_flutter: {path: ../..}` và SDK `integration_test`/`flutter_test`. Chạy pub get trong host. Runner copy đúng test harness từ repository và import Repository qua path dependency, không copy/mock logic production. Chỉ chạy trên thiết bị test được phép; thiết lập ADB reverse 8186/9198, NODE_PATH về tooling hiện có, FOLLOW_ANDROID_DEVICE. Sau đó `firebase emulators:exec --only firestore,auth --project demo-vifarm-follow --config firebase.follow-emulator.json "node test/firestore/run_follow_android_emulator.cjs"`. Runner dùng `--no-uninstall` và từ chối appId khác. Cấu hình tách riêng chưa được chạy lại, trạng thái NOT RUN.

## Kết luận

| Mục | Trạng thái |
|---|---|
| FOLLOW WRITE | BLOCKED — production chờ Publish/test scope |
| UNFOLLOW | BLOCKED |
| FOLLOWERS LIST | BLOCKED |
| FOLLOWING LIST | BLOCKED |
| FOLLOW COUNTERS | PARTIAL — derived counts đã kiểm thử, production/legacy consumer chưa nghiệm thu |
| FOLLOW FEED | BLOCKED |
| FOLLOW UI | PARTIAL — native SDK Emulator đã kiểm thử, production chưa |
| SECURITY TEST | PASS — phạm vi Social Graph/Feed và regression matrix trên complete candidate |
| RULES DEPLOYMENT | BLOCKED — WAITING FOR ADMIN APPROVAL / PUBLISH CONFIRMATION |
| PRODUCTION RUNTIME | BLOCKED — Publish, reinstall approval và authorized accounts |
| USER ACCEPTANCE | NOT RUN — chưa có xác nhận người dùng, không gán PASS |

Firebase Spark và CloudinaryMediaService được giữ nguyên; hash media service trong APK manifest. Không có Rules/Index deploy hoặc production migration trong đợt này. Đây là candidate đã kiểm thử cần Admin triển khai, **không phải kết luận Follow production đã FIXED**.

## Deployment readiness and app recovery ? 2026-12-05

This section supersedes earlier recovery/deployment status where applicable. No application source, Rules candidate, Word report, delivery feature or production data was changed during this review. HEAD remains `1b6c583efc876bca4da4321e6089a10ff900ff4c`; existing uncommitted work was preserved.

### APK recovery

The authorized wireless ADB connection reports Xiaomi `24069RA21C` / peridot as `device`. USB debugging reports disabled; the wireless connection remains authorized. Main package `com.example.toptop_flutter` is absent. The latest completed attempt used only `adb install -r build/app/outputs/flutter-apk/app-debug.apk` and returned:

```text
Performing Streamed Install
INSTALL_FAILED_USER_RESTRICTED: Install canceled by user
```

Recovery is **BLOCKED**, not successful. Device approval/security policy must be resolved by its owner. Unlock the phone, review the installation prompt and approve it. On Xiaomi, check Developer options > Install via USB if the device requires that permission; do not disable unrelated protection. Alternatively install the supplied APK manually through the device's approved installer. Report readiness before another ADB attempt. No uninstall, `pm clear`, factory reset, Auth deletion or database reset was performed in this review. Local data lost in the earlier cleanup incident cannot be claimed recovered without a backup. Firebase data has not been erased by this recovery attempt; restoring its display still requires installation, authentication and server reads.

Verified APK: `C:\Users\kaito\Downloads\DACN\Vifarm_App\apps\mobile-flutter\build\app\outputs\flutter-apk\app-debug.apk`.

- SHA256: `f944c68022b3e4b78d78a40d6f1f5854c58a4d27f49c125ca5054b5c05905a51`, 128,920,973 bytes; timestamp 2026-12-05 16:03:12 local.
- AAPT: `com.example.toptop_flutter`, `1.0.0+1`, debug/debuggable, minSDK 24, targetSDK 36.
- APK signature verification succeeded: Android Debug certificate SHA256 `2be1f7bbecf53e92dc528658a916832dbbe47cbd53226d32827abfebe2a28bc7`.
- APK bytes match the build evidence manifest. All four Follow source files match their recorded tested hashes. This establishes linkage to the previously built/tested artifact; it does not establish installed-binary identity or production acceptance. Installed APK hash and runtime checks remain NOT RUN because installation failed.

### Integration test isolation

Reviewed `test/firestore/run_follow_android_emulator.cjs`: it requires local Firestore/Auth Emulator endpoints and a dedicated host with literal `applicationId = "com.example.vifarm_follow_qa"`, then runs Flutter with `--no-uninstall`. The harness uses the demo project, not production. No uninstall command exists in the runner.

A safe guard invocation with the required local endpoint variables exited 1 at line 15 with `Safety stop: prepare isolated com.example.vifarm_follow_qa host; production app ID is forbidden`. It stopped before Emulator initialization, fixture writes or Flutter/device execution. Thus the guard is verified. The separate QA host does not yet exist; its build/install/runtime isolation remains **NOT RUN**, overall isolation **PARTIAL**. Do not invoke the integration target directly from the production application directory: the runner guard cannot protect arbitrary direct Flutter commands. No further SDK integration run was attempted on the main package.

### Exact Rules and evidence review

Raw-byte SHA256 was checked, avoiding newline normalization:

| Artifact | SHA256 | Review |
|---|---|---|
| `firestore.published.rules` | `492df2bd5c905ac3eb1af2861cfe421cfba83135110b7844cc9def8e9a5f8c87` | Matches immutable user-supplied Console snapshot and evidence manifest |
| `firestore.follow-hotfix.rules` | `73d66fa63b2b54c3e23c974d3eaa821913900088ce46c00b89c33ee14ca830e8` | Matches tested complete candidate and evidence manifest |

The current logical unified diff exactly matches archived `evidence/follow-hotfix/rules.diff`. All 86 archived outcomes are PASS: 9 Published-denial reproductions, 13 Published regression cases, 30 candidate cases and 34 candidate negative cases. No test was rerun or added merely to increase this number. Android SDK integration evidence remains one scenario against official **Emulators**, not Firebase production. The historical 233 PASS / 6 SKIP, analyze 0 errors / 0 warnings / 95 infos and successful debug build are retained; they were not rerun without source changes.

The four diff regions remain limited to graph helpers, the public-video read predicate, nested graph matches and disabling root `/following` client writes. Reviewed match declarations and their nesting: no recursive or alternate grant overlaps `profiles/{uid}/following/{targetUid}` or `profiles/{uid}/followers/{followerUid}`. Parent profile reads do not grant subcollection access. The recursive baseline match is confined to `user_interests`; it does not cover the graph. Root `/following/{id}` does not cover nested graph documents. Existing unrelated broad baseline permissions remain unchanged and are not certified safe by this review.

Graph writes require the correct active authenticated actor, exact counterpart `userID`, a valid target, no self/sentinel relation, and a reciprocal post-write state. Deletes require reciprocal absence. No profile-counter update permission is introduced: current Flutter counters derive from authoritative relation documents. Profile role/email/counter mutation attacks are denied by the tested candidate. Public video reads require approved, explicitly public and active, with existing owner/staff branches preserved. Strict fields can exclude legacy content; do not migrate or approve such content implicitly.

Live-current Published version is **not independently verified**. The supplied snapshot is available and reviewed; it is not missing. This machine has no authenticated Firebase CLI configuration, so no authenticated Rules API read was made. Admin must compare the current Console content/version with the snapshot before Publish. If it has changed, stop and reconcile/retest the changed complete policy. No deployment command was executed.

### Admin handoff

Complete tested file to Publish:

`C:\Users\kaito\Downloads\DACN\Vifarm_App\apps\mobile-flutter\firestore.follow-hotfix.rules`

Full exact diff and permission explanations: [FOLLOW_RULES_DIFF.md](../../FOLLOW_RULES_DIFF.md). Original snapshot: [firestore.published.rules](../../firestore.published.rules). Candidate: [firestore.follow-hotfix.rules](../../firestore.follow-hotfix.rules).

1. Open Firebase Console > project `mytiktokclone-f9789` > Firestore Database > `(default)` > Rules.
2. Save the current Published content and its version/time. Confirm it matches the reviewed original; otherwise stop for reconciliation.
3. Review the full diff, then paste the entire tested candidate above and Publish only after Admin approval. Do not use the root repository `firestore.rules` or its default deployment configuration.
4. Send Publish time/version confirmation. No Blaze upgrade or Index deployment is required by this Rules patch.
5. For rollback, Publish the exact pre-deployment backup/version. The archived original is suitable only if it matches that backup. Do not delete relations or reset data; the prior Follow denial may return.

Production testing additionally requires two authorized test accounts A/B and explicit permission to modify their mutual Follow relationship. Do not send passwords or tokens; sign in through the device's normal login. No production Follow/Unfollow writes were attempted without that scope. After confirmed Publish and app installation, run the existing F01?F20 matrix with server-source evidence, restart/offline checks, real public-video playback and current Android screenshots. No new Android acceptance images exist for this review because the main application cannot yet launch.

### Current status

| Item | Status | Basis / remaining action |
|---|---|---|
| APK RECOVERY | BLOCKED | Device installer rejects installation; owner approval required |
| APPLICATION ID ISOLATION | PARTIAL | Runner guard verified; dedicated QA host build/runtime NOT RUN |
| PUBLISHED RULES REVIEW | PARTIAL | Supplied complete snapshot/candidate reviewed; live version confirmation pending |
| RULES DEPLOYMENT | BLOCKED | Waiting for Admin review and Publish confirmation |
| FOLLOW WRITE | BLOCKED | Production post-Publish verification pending |
| UNFOLLOW | BLOCKED | Production post-Publish verification pending |
| FOLLOWERS LIST | BLOCKED | Production post-Publish verification pending |
| FOLLOWING LIST | BLOCKED | Production post-Publish verification pending |
| COUNTERS | PARTIAL | Derived counts tested on Emulator; production pending |
| FOLLOW FEED | BLOCKED | Production query/playback pending |
| SECURITY TEST | PASS | Archived complete-candidate 86 outcomes verified against matching hash; scoped coverage only |
| PRODUCTION RUNTIME | BLOCKED | Installation, Publish confirmation and authorized A/B scope required |
| REGRESSION | PARTIAL | Existing unit/widget/Rules evidence retained; fresh Android runtime NOT RUN |
| USER ACCEPTANCE | NOT RUN | No direct user acceptance confirmation |

Follow is not declared FIXED. Spark and CloudinaryMediaService are unchanged. Only this existing focused report was edited during the deployment/recovery review.
