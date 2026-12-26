# ViFarm — vận hành Web local

Giữ nguyên API 8081, private storage local, các origin đang đăng nhập và Outbox toàn cục OFF.
Không dùng tài liệu này để chạy backlog, tạo dữ liệu nghiệm thu hoặc thay nghiên cứu.

## RecSys

Chạy từ thư mục dự án bằng Windows host, không chạy trong sandbox đang bị chặn Google OAuth:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\start_vifarm_recsys.ps1 -AllowedOrigins "http://localhost:63686,http://localhost:61208,http://localhost:3000"
```

Service bind `127.0.0.1:8000`, dùng môi trường `.tooling/recsys-venv` hiện có,
xác thực Firebase, đọc metadata live bằng ADC và kiểm tra CORS chính xác.
Không tạo tunnel, upload/download media, thay dependency hoặc sửa cấu hình RTDB.
Quy trình fitting serving vẫn như source hiện hành; không nạp thay checkpoint nghiên cứu.

Kết quả `SERVING_AVAILABLE_MODEL_UNVERIFIED` chỉ chứng minh service/health/CORS.
Phải kiểm tra một request recommendation có Firebase ID token của phiên thật,
`model_used`, `is_cold_start` và `fallback_reason` trước khi kết luận model online.
Thiếu tương tác hợp lệ/hai nhãn thì không thêm dữ liệu giả hoặc nới điều kiện huấn luyện.

Sau khi service được xác minh, đặt endpoint local vào preference hiện có của từng origin
Flutter, rồi kiểm tra client dùng nguồn `SharedPreferences`. Preference này được ưu tiên
trước cấu hình tunnel dùng chung. Chưa thay global `server_config/recsys_url`.
Không đưa ID token vào Terminal, log hoặc báo cáo.

## Copyright worker

DINOv2 local đã nạp được từ `D:\ViFarm-Research\vf-data-006\models`, đúng hash khóa.
Chưa tìm được `coordinator.db` và cache đặc trưng Gallery gốc trong runtime đã kiểm tra.
Không tạo Gallery rỗng, bỏ nguồn hoặc chạy lại index để vượt blocker này.

Đã tìm theo metadata trên ổ D:, profile người dùng và các đường dẫn dự án cũ
`D:\Vifarm_App`, `D:\Study\DACN\Vifarm_App`, bản Downloads/DACN; năm ZIP ViFarm
trong Downloads không chứa DB/cache. Báo cáo gốc ghi Gallery 100 nguồn, manifest
`521bfa20896f4e6c441e5178a6c7f298b5fcad47202de4646ae5a5f92abb3ef4`.
Các vùng bị từ chối quyền đọc không được xem là rỗng. Một lệnh chỉ đọc trên host
để tìm lại với quyền KIN\kaito, gồm Recycle Bin của chính tài khoản đó:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\find_vifarm_worker_runtime_readonly.ps1
```

Lệnh chỉ liệt kê ứng viên và vùng không đọc được, không tạo/copy DB hoặc đọc media.
Nếu vẫn không có cache, cần khôi phục bản gốc từ nơi lưu trước đây; source và
checkpoint riêng lẻ không thay thế được Gallery. Preflight so khớp đủ ID/hash
100 nguồn, manifest và hash các feature blob trước khi cho phép sử dụng.

Khi đã xác định **runtime gốc đầy đủ**, dùng script sau cho preflight; thay đường dẫn
minh họa bằng đường dẫn thực, không tạo thư mục rỗng theo tên đó:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_firebase_worker_target.ps1 -ModelDir 'D:\ViFarm-Research\vf-data-006\models' -RuntimeDir '<runtime gốc đã xác minh>'
```

Không có `-Apply` thì chỉ chạy doctor: nạp model, kiểm tra gallery/cache và đọc trạng thái;
không enqueue, claim, fingerprint hoặc cập nhật nguồn tham chiếu production.

Sau này, khi người dùng tự upload một video và cho phép xử lý đúng request đó, cùng
script nhận `-RequestId '<videoId>_v<assetVersion>' -Apply`. Script tự nhận request thật,
kiểm tra owner/version/trạng thái trong transaction và tạo hoặc dùng job xác định theo
contract; không cần sửa database hoặc tạo job bằng tay. `-JobId` vẫn hỗ trợ job đã có.
Không dùng đồng thời hai loại ID. Một lượt chỉ xử lý đúng một job, không scan backlog.

Kho frozen được mở SQLite read-only; số nguồn phải khớp snapshot. Kho dynamic vẫn
được xét đủ theo chính sách cũ, bao gồm quyền miễn trừ. Cache thiếu/hỏng thì dừng
`REFERENCE_CACHE_REQUIRED`, không tự tải video tham chiếu hoặc loại bớt ứng viên.
Do đó không tuyên bố worker production READY khi chưa có kho cache gốc đầy đủ.
Sau một job thành công, đặc trưng đã trích của chính video được lưu local theo
job/version/hash. Khi Admin bật bảo vệ, lượt sau có thể đọc lại cache này, không
tải/trích lại video nguồn và không cập nhật kho tham chiếu toàn cục.

## Thông báo — đề xuất, chưa kích hoạt

Xem gói phạm vi mà không đọc Firebase hoặc ghi dữ liệu:

```powershell
node .\scripts\run_vifarm_notification_session.cjs .\.tooling\host-runtime\notification-session.proposed.json
```

Gói hiện tại: tối đa 60 phút, 20 sự kiện thật mới sau `READY`; actor Seller/Buyer/Admin
đã ghi trong scope, recipient chỉ hai tài khoản Seller/Buyer. Tối đa 20 notification
RTDB và 20 cập nhật trạng thái event nguồn. Không sửa audit, receipt, Auth, Rules,
media hay sáu thông báo legacy. Mark-read chỉ do người dùng thực hiện trong app.

Chỉ sau khi người dùng duyệt đúng scope hash, runner mới được chạy bằng tùy chọn
`--apply-approved <scopeSha256>`. Hash khóa cả scope và source runner. Mỗi scope được
dùng một lần; hết hạn/cap hoặc lỗi ACK thì dừng, không tự retry ghi.

Runner tái sử dụng `processEvents` với exact event ID; global Outbox vẫn OFF.
Firestore chỉ theo actor được duyệt; lịch sử ban đầu là baseline, không chuyển phát.
Chat chỉ theo phòng của hai recipient, dùng index timestamp hiện có và đọc exact
delivery event. Không thêm index hay quét hàng đợi toàn cục.

Phạm vi hỗ trợ các producer hiện có: follow/like/comment, Chat trực tiếp, đơn hàng,
báo giá và xét duyệt gian hàng. **Gói này đã được duyệt, nhưng chưa kích hoạt.**
Hash giữ nguyên: `b11f18c0b81687d64a0bd9b21f9215f1cfbc4a69418a20315624574f28a162dd`.
Phạm vi hết hạn lúc `2026-12-26T17:16:43.407Z`; không tự gia hạn hoặc tái sử dụng.

Preflight chỉ đọc trên Windows host, không bắt đầu đồng hồ hoặc giữ chỗ phiên:

```powershell
node .\scripts\operate_vifarm_notifications.cjs --preflight
```

Ngay trước khi quay, người dùng tự kích hoạt một lần:

```powershell
node .\scripts\operate_vifarm_notifications.cjs --activate-approved b11f18c0b81687d64a0bd9b21f9215f1cfbc4a69418a20315624574f28a162dd
```

Chờ `READY_NEW_EVENTS_ONLY` rồi mới thực hiện nghiệp vụ. Dừng bằng Ctrl+C hoặc
tự dừng ở cap/thời hạn. Wrapper kiểm tra source/runtime, các UID, trạng thái tài
khoản và quyền Admin; runner và scope đã duyệt không bị sửa. Bất kỳ drift, hết
hạn, mất ACK hoặc reservation cũ đều làm dừng; không tự retry ghi.

### Kiểm duyệt video — phần mở rộng chưa được duyệt chuyển phát

Đối chiếu source cho thấy Admin **đã tạo audit quyết định nguyên tử** trong
`moderation_audit_logs`. Phần thiếu là adapter và liên kết thông báo, không phải
toàn bộ việc ghi nhận quyết định. `services/application-api/moderation-notifications.cjs`
đã bổ sung đọc audit thật, đối chiếu current video/appeal/actor/version/time/status
và xác định recipient từ authorId. Khóa notification ổn định theo quyết định;
retry giữ nguyên isRead. Không sửa audit và không tạo event giả.

Flutter nhận bốn action mới, hiển thị phiên bản và mở đúng video trong danh sách
của chủ sở hữu. Video đã thay phiên bản có cảnh báo; video mất quyền/đã xóa có
thông báo phù hợp, không tự phát media.

Adapter này **không được đăng ký vào runner đã duyệt**. Muốn kích hoạt phải duyệt
bổ sung loại quyết định kiểm duyệt: tối đa một notification RTDB mỗi quyết định,
không có cập nhật audit/event nguồn. Cần exact decision ID, actor/recipient,
assetVersion, khoảng thời gian và giới hạn riêng; không tiêu hạn mức gói hiện tại.
Hiện mới có bằng chứng cô lập cho adapter/parser/route; chưa delivery production.

## Thứ tự chuẩn bị trước khi quay

1. Giữ API 8081, Flutter ở origin hiện hành và Admin 3000 đang chạy; không restart
   hoặc chạy lại cấu hình private storage nếu không cần.
2. Chạy RecSys trên host và gửi output để xác minh recommendation có xác thực.
3. Tìm/khôi phục đúng cache worker gốc, chạy preflight worker đọc-only. Chưa có
   cache hợp lệ thì chưa thể hứa xử lý bản quyền sau upload.
4. Đưa ba cửa sổ ra trước, xác nhận đúng tài khoản. Chỉ kiểm tra lại các màn hình
   điều hướng/session liên quan; không chạy lại bộ nghiệm thu đã đóng.
5. Chạy preflight F30. Chỉ ngay trước khi quay mới tự kích hoạt lệnh trên và chờ READY.
6. Người dùng tự upload. Khi đã có request thật và đủ điều kiện worker, dùng
   lệnh scoped `-RequestId ... -Apply` đã mô tả; không chạy launcher daemon/backlog.

## Trạng thái phiên

Đã đọc đúng UID Buyer `n0tpxji7SQb6Bq6Lla3LyGAnO9N2` tại origin
`http://localhost:61208` và lưu preference endpoint local cho origin này.
Seller cũng đã lưu cùng endpoint. Request bằng token Seller trả 200, yêu cầu
ConAlign nhưng dùng Popularity vì dữ liệu chỉ có 25 nhãn dương. Request metadata
Buyer sau đó timeout qua CDP; chưa công nhận request này hoặc UI Buyer PASS.
Không logout, tạo profile hoặc thay origin để sửa session. Seller/Admin phải được
xác minh trên UI thực tế; reload ACK hoặc CDP timeout không thay thế kết quả UI.

## Kết luận RecSys hiện hành

Serving khởi tạo `RecEngine` từ metadata live, fitting với mapping UID/video của
snapshot hiện hành. Không có nhánh nạp checkpoint nghiên cứu trong serving.
Kết quả ConAlign nghiên cứu dùng Coat/Yahoo/KuaiRand và ID/mapping của dataset đó;
metadata/điểm nghiên cứu không phải artifact inference cho UID/video Firebase.
Thư mục checkpoint hiện không có weights ConAlign để kiểm tra thêm. Không đổi
mapping để cưỡng ép dùng embedding nghiên cứu cho người dùng/video thật.

Nhãn hành vi hiện tại: like hoặc xem >= 3000 ms là dương; không like và xem
< 3000 ms là âm nếu có event thực được gửi. RTDB like chỉ cung cấp nhãn dương;
CSV/API giữ event thực. Đã phát hiện client chỉ gửi lượt xem đủ ba giây và
like/unlike, bỏ sót lượt xem ngắn khi rời video. Đã bổ sung finalization gửi
thời gian phát ngắn quan sát được, tối đa một mẫu ngắn cho phiên widget/user:
controller phải initialized, không lỗi, vị trí phát thực sự tiến, thời gian
gửi không vượt cả thời gian thực lẫn tiến độ phát. Không gửi cho preload,
buffer chưa phát hoặc thời lượng bằng không. Không tự biến video chưa xem
thành negative. Đây là sửa đường ghi event, không đổi quy tắc nhãn/threshold.
Chưa chạy playback hoặc tạo interaction production để nghiệm thu bản sửa.
Analyzer của file player hoàn tất không có lỗi/warning, chỉ một info deprecation
có sẵn về `TickerMode.of`. Seller nhận official reload ACK và giữ đúng UID tại
`/inbox`. Buyer reload gặp VM RPC timeout; trạng thái nạp source chưa xác nhận,
không retry tự động và không suy ra lỗi sản phẩm từ timeout của công cụ.
Khi gộp cùng user/video, nhãn dùng
max; unlike không tự xóa một positive lịch sử. Fitting cần >= 10 cặp tương tác
và cả hai nhãn, retrain theo cơ chế hiện có. Vì snapshot hiện chỉ có nhãn dương,
Popularity fallback là hành vi hợp lệ, không phải lỗi source đã được chứng minh.
Không thêm negative giả, không thay điều kiện fitting hoặc kết quả nghiên cứu.

## Khôi phục copyright runtime — đã duyệt có điều kiện, thiếu đầu vào

Người dùng đã duyệt ưu tiên backup đầy đủ; nếu không có backup thì cho phép
rebuild offline từ đủ 100 raw nguồn gốc đúng hash. Đích được duyệt là
`C:\Users\kaito\ViFarmCopyrightRuntime`. Chưa tạo thư mục/DB vì chưa có đủ đầu
vào. Không cần xin duyệt lại chính các thao tác này khi điều kiện đã được đáp ứng.

Danh sách đầy đủ 100 nguồn cần tìm lại, gồm ID và raw SHA-256, nằm tại
[`copyright-gallery-required.csv`](copyright-gallery-required.csv).
Danh sách được xuất trực tiếp từ báo cáo gốc, không dựng lại manifest hay điền
tên archive member không có bằng chứng. Hiện chưa tìm được bản raw/feature nào
trong các nguồn đã đối chiếu; trạng thái này không khẳng định dữ liệu mất khỏi
mọi backup bên ngoài. Không quét lặp lại các thư mục đó.

Tên archive cần tìm: `ViFarm_Dataset_v1.0_Gallery.zip`. Vị trí cũ và nơi dự kiến
đặt lại đầu vào: `D:\ViFarm-Research\vf-data-006\`. Cần kèm
`CHECKSUMS.sha256` gốc; bên trong Gallery cần có `manifest.json`,
`checksums.sha256`, `SPLIT_MANIFEST.json` và đủ 100 media theo manifest. Không
tạo các file metadata này từ CSV để mạo nhận provenance gốc. Nếu tìm được raw
đã giải nén thay ZIP, giữ nguyên metadata/checksums gốc đi cùng raw để đối chiếu.

Đã đối chiếu thêm danh mục artifact (weights, vectors `.npy/.npz`, pHash cache,
manifest) và metadata central-directory của các ZIP dự án cũ, không giải nén.
Không thấy artifact Gallery/cache phù hợp. Repo hiện không có `.git` để khôi
phục lịch sử commit; cấu hình `.gitignore` và báo cáo gốc ghi DB/blobs không
được đóng gói Git. Không coi JSON kết quả nghiên cứu là feature vectors.

| Thành phần | Tình trạng và cách khôi phục |
| --- | --- |
| DINOv2 checkpoint và mã pipeline | Còn local, checkpoint đúng hash đã kiểm tra; giữ nguyên |
| Danh sách Gallery | Còn `GALLERY_INDEX_REPORT.json`: 100 ID/raw SHA, manifest hash và phiên bản pipeline; không chứa vectors |
| Coordinator DB và blobs pHash/DINOv2 | Chưa tìm thấy bản gốc; ưu tiên nhận lại trọn runtime backup có DB/blobs tương thích |
| Gallery raw ZIP, manifest/checksums gốc | Đường dẫn cũ không còn file; cần bản gốc từ nơi lưu dataset/backup, không dùng tập thay thế |
| Cache dynamic references | Phải khôi phục riêng theo đúng video/version/hash hiện hành; không suy từ frozen Gallery |

Ưu tiên A: khôi phục backup DB + blobs đầy đủ vào thư mục runtime riêng, so hash,
manifest, 100 nguồn và toàn bộ cache trước khi trỏ worker vào đó. Không rebuild
index, không tải Cloudinary, không thay Firebase. Dung lượng lịch sử: DB 208896
bytes + feature blobs 4227309 bytes (~4.23 MiB tổng), chưa tính dynamic cache/log.
Thời gian copy nhỏ, nhưng chưa có backup nên chưa thể hẹn thời điểm hoàn tất.

Nếu chỉ lấy lại được Gallery ZIP gốc: phương án B đã được duyệt có điều kiện
**tạo runtime/DB mới và rebuild offline đủ 100 nguồn** bằng pipeline/model đã khóa, trong thư mục
riêng. Trước đó phải khớp archive SHA
`317db53eead25ca2ba96c581a548b0bb7ff277653572142e3bdc850bbb6b38b5`,
manifest SHA `521bfa20896f4e6c441e5178a6c7f298b5fcad47202de4646ae5a5f92abb3ef4`
và từng raw SHA. Không lấy Open-Set/Stress thay Gallery. Không cần Cloudinary
nếu có đủ ZIP local. Raw lịch sử ~309 MiB, features ~4.03 MiB; chừa >= 1 GiB
chưa tính model và cache dynamic. Lần index lịch sử mất 465.17 giây; dự trù
10–60 phút trên máy hiện tại, không phải thời gian đã đo ở máy này.

Đây là một lần tái tạo runtime mới, giữ provenance riêng, không thay checksum
hoặc ghi đè báo cáo/metric cũ và không tuyên bố byte-identical trước đối chiếu.
Nếu không lấy lại được ZIP/raw đủ 100 SHA, không thể khôi phục tập tham chiếu
đúng nguồn chỉ bằng checkpoint hoặc báo cáo. Chưa phê duyệt download nào;
không dùng Cloudinary gần hết quota làm nguồn thay thế mặc định. Bản frozen
khôi phục xong vẫn phải xác minh dynamic cache; thiếu thì worker dừng an toàn.

## Nối chuyển phát kiểm duyệt — source đã có, chưa kích hoạt

`scripts/operate_vifarm_moderation_notification.cjs` nối audit quyết định thật
với adapter hiện có. Không sửa API đang chạy hoặc runner 20 sự kiện đã duyệt.
Đọc một quyết định thật (chỉ sau khi có audit ID từ Admin):

```powershell
node .\scripts\operate_vifarm_moderation_notification.cjs --audit-id '<audit ID thật>'
```

Lệnh đọc kiểm tra owner/actor/version/trạng thái và trả notification ID xác định,
payload và implementation hash; không ghi production. Không tạo audit/job giả.
Phạm vi bổ sung đã được đồng ý về nguyên tắc: **một** quyết định mới của Admin hiện tại, owner là
Seller hoặc Buyer hiện tại, trong tối đa 60 phút; một RTDB notification, zero
audit/event-status/Auth writes. Loại quyết định: approve/reject video hoặc
approve/reject appeal (bao gồm approve-and-protect/exemption theo audit thật).
Đây là tối đa một notification **bổ sung ngoài** gói 20 hiện tại, không dùng lại
hạn mức cũ. Chưa có exact audit ID/notification ID/scope hash được xác nhận;
chưa đủ điều kiện ghi và chưa kích hoạt. Không cần xin lại phạm vi nguyên tắc,
nhưng bắt buộc trình exact IDs/hash trước khi chuyển phát thật.

Trước chuyển phát cần scope JSON riêng chứa `projectId`, `eventType: moderation`,
`maxNotifications: 1`, `auditIds`, `notificationIds`, `actorUids`, `recipientUids`
(mỗi mảng đúng một ID), `notBefore`, `expiresAt` (epoch ms, <= 60 phút),
`implementationSha256`. Phải trình exact IDs/hash và được duyệt riêng rồi mới
dùng `--scope <file> --apply-approved <SHA256>`. Hash khóa cả CLI/adapter/domain.
CLI từ chối drift/hết hạn, giữ reservation trước write, không tự retry nếu ACK
không rõ. Khóa notification ổn định giữ isRead khi đã tồn tại. Không quét hoặc
replay backlog. Chưa chạy lệnh chuyển phát nào.
