# Khắc phục ACL kho hồ sơ riêng tư — 2026-12-26

## Nguyên nhân đã xác nhận

Target duy nhất: `C:\Users\kaito\ViFarmPrivateStorage`.
Không đọc nội dung giấy tờ; quan sát metadata trực tiếp thấy thư mục hiện có 0 mục con.

| Principal | SID | ACE thực tế | Kết luận |
|---|---|---|---|
| KIN\kaito | S-1-5-21-2929451760-3612285035-1049457423-1001 | Allow FullControl 2032127, explicit, OI/CI, propagation None | Đúng chủ sở hữu và principal host được phép |
| SYSTEM | S-1-5-18 | Allow FullControl 2032127, explicit, OI/CI, propagation None | Đúng |
| Administrators | S-1-5-32-544 | Allow FullControl 2032127, explicit, OI/CI, propagation None | Đúng |
| KIN\CodexSandboxUsers | S-1-5-21-2929451760-3612285035-1049457423-1003 | Allow ReadAndExecute/Synchronize 1179817 (0x1200A9), explicit, OI/CI, propagation None | ACE gây lỗi; principal không nằm trong danh sách tin cậy |

Owner là SID host -1001, DACL protected=true, không phải lỗi owner hoặc kế thừa
từ thư mục cha. So sánh dùng SID, không dựa trên khác biệt chữ hoa/chữ thường
`KIN`/`Kin`. Identity sandbox là SID -1004; nhóm -1003 có trong token với trạng thái
Enabled, không phải deny-only. Các ACE được xem là Allow thực sự.

`Get-PrivateStorageAclRisks -Leaf` kiểm mọi quyền truy cập của principal không tin cậy
với mask 2032127. Mask thực tế 1179817 giao với mask này khác 0 nên trả
`reason=untrusted-leaf-access`. `Assert-PrivateStorageLeaf` từ chối tại đây.
Ngay cả nếu bỏ kiểm tra này, invariant chính xác ba ACE vẫn từ chối ACE thứ tư.
Vì đây là kho giấy tờ riêng tư, quyền đọc ngoài ba principal cũng không hợp lệ;
không cần có quyền ghi mới là rủi ro bảo mật.

`start_vifarm_host.ps1:150` là nơi catch/Write-Error báo lại lỗi, không phải nơi
quyết định chính sách. Kiểm tra ACL nằm trước truy cập ADC, trước nhánh Stop-Process.
API 8081 đã được đọc health sau lỗi: vẫn ok=true, runtimeId
`670fd040ac1f4f599187cfd2ac21a7dd`, sourceRevision
`75d2c301438353a583563bf6a914b6f3c9ec90ac644a3512edaf4a87d860a7b9`,
provider=local, project=`mytiktokclone-f9789`, Outbox=false. API cũ không bị dừng.

Không có bằng chứng xác định tiến trình/thao tác đã thêm ACE -1003, hoặc có dữ liệu
đã bị đọc trong quá khứ. Không suy từ ACL hiện tại ra một sự cố rò rỉ đã xảy ra.

## Đối chiếu các thành phần

- `scripts/private_storage_acl.ps1`: policy ancestor chống takeover/delete, policy
  leaf đúng ba FullControl ACE, host owner, protected DACL, cấm reparse.
- `scripts/start_vifarm_host.ps1`: dựng trusted SID từ identity chạy host, kiểm
  ancestor/leaf trước khi quản lý tiến trình; xác minh PID/start-time/runtime.
- `scripts/configure_vifarm_private_storage.ps1`: ép identity KIN\kaito unelevated,
  dùng cùng policy; nhánh Apply không sửa ACL của thư mục đã có nên chạy lại
  configure sẽ vẫn lỗi, không phải cách sửa quyền hiện tại.
- `scripts/host_runtime.ps1`: không thay ACL; xác minh identity tiến trình trước dừng.
- `services/application-api/local-private-storage.cjs`: kiểm root thật ngoài workspace,
  quyền I/O, immutable object path; không thay Windows DACL để tự cấp quyền.
- `scripts/apply_vifarm_approved_cleanup.ps1`: dùng helper cho kho evidence riêng,
  không được gọi hoặc sửa ACL kho backup trong đợt này.
- `scripts/verify_vifarm_private_storage_readonly.cjs`: probe API đọc; không sửa ACL,
  không cần chạy lại configure/private I/O hoặc tải giấy tờ để xử lý lỗi này.

## Lựa chọn phương án

| Phương án | Ưu điểm | Nhược điểm/rủi ro | Quyết định |
|---|---|---|---|
| Cho phép nhóm sandbox trong trusted list | API có thể vượt preflight | Làm yếu tính riêng tư; cấp đọc giấy tờ cho sandbox | Loại |
| Chỉ cấm quyền ghi, bỏ qua RX | Ít code | Không bảo vệ bí mật nội dung; vẫn sai invariant ba ACE | Loại |
| Reset/recreate thư mục hoặc ACL toàn cây | Có thể đưa về template | Không cần thiết; rủi ro dữ liệu/quyền cha/con | Loại |
| Gỡ đúng ACE explicit RX của nhóm -1003 ở root đang rỗng | Thu hẹp quyền, giữ host/SYSTEM/Admin và dữ liệu | Phải chạy bằng host; dừng nếu ACL/dữ liệu đã đổi | Chọn |

Không có lỗi trong chính sách từ chối. Thay đổi helper chỉ tách validation descriptor
để kiểm tra trong bộ nhớ và bổ sung SID/mask/flags vào thông báo lỗi. Danh sách tin
cậy, các mask bảo mật và invariant ba ACE được giữ nguyên.

## Thao tác host cụ thể

Script vận hành: `scripts/repair_vifarm_private_storage_acl.ps1`.
Mặc định không ghi. Chỉ `-Apply` mới gỡ ACE đã xác định; `-RestartApi` yêu cầu Apply.

Một lệnh tại PowerShell thường KIN\kaito ở thư mục dự án:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\repair_vifarm_private_storage_acl.ps1 -Apply -RestartApi
```

Trước thay đổi:

1. Xác minh SID host/unelevated, target cố định tồn tại/không reparse, ancestor an toàn.
2. Chỉ chấp nhận bốn ACE đúng trường hợp đã quan sát; tính ACL dự kiến trong bộ nhớ
   bằng cách gỡ đúng Allow RX/Synchronize của nhóm sandbox.
3. Xác minh ACL dự kiến vẫn có owner host, protected DACL và ba ACE FullControl
   đúng flags. In before/planned-after SDDL; không có nội dung giấy tờ/credential.
4. Chỉ sửa nếu thư mục còn rỗng; đọc lại target và so SDDL trước lời gọi ghi DACL-only.

Sau thay đổi:

1. Chạy lại kiểm tra ancestor/leaf; so SDDL thực tế với kế hoạch.
2. Nếu dữ liệu xuất hiện đồng thời, giữ việc restart lại để cần đánh giá ACL con;
   không reset quyền hoặc tự đọc/sửa file con.
3. In `ACL_VERIFIED`, owner/protection/count/SDDL. Không tự khôi phục ACE không an toàn.
4. Gọi launcher hiện có trong process riêng; chỉ launcher xác minh/dừng đúng API8081.
5. Yêu cầu health đúng revision source hiện tại, local provider, project/contract đúng,
   `capabilities.atomicStoreDraft=true`, Outbox=false và `/ready.ready=true`.
   Chỉ khi đủ mới in `API_NEW_SOURCE_READY`.

Nếu chạy lại khi ACL đã đúng, script báo ALREADY_SAFE, không gỡ thêm ACE.
Nếu ACL khác trường hợp đã rà soát hoặc thư mục có dữ liệu, dừng không tự sửa.
Nếu ACL thành công nhưng restart thất bại, không cần áp dụng sửa quyền lần nữa.

Không thay ACL parent/profile/ổ đĩa; không tạo/xóa thư mục; không cấp quyền mới;
không đổi owner, credential/ADC, Firebase Rules/IAM hoặc bật Outbox.
Sau host áp dụng, agent chỉ kiểm tra API health/readiness; dùng output host làm bằng
chứng ACL, không mở kho riêng tư từ sandbox để lấy lại quyền đọc.

## Kết quả kiểm tra trước khi giao lệnh host

- `test_private_storage_acl.ps1`: 25/25 case, filesystemWrites=0.
  Bao gồm RX outsider, SID/mask chẩn đoán, descriptor hợp lệ, plan không sửa bản gốc,
  Everyone, quyền ghi, Deny, InheritOnly, owner khác, DACL không protected, thêm outsider
  và sandbox không được trở thành principal tin cậy.
- `test_start_vifarm_host.ps1`: PASS; có kiểm tra ValidateOnly không quản lý tiến trình.
  Không đánh đồng ValidateOnly với private-storage readiness.
- PowerShell parser của script mới: PASS.
- Plan trên bản sao ACL thật: đúng một risk SID -1003/mask1179817, plannedAces=3,
  originalUnchanged=true, filesystemWrites=0.
- Chạy script bằng sandbox bị guard từ chối đúng trước khi sửa ACL/dùng host ADC.
- Sửa ACL trên đĩa và nạp API mới: CHỜ OUTPUT HOST, chưa công nhận thành công.

Lượt chuyên sâu journal/commerce sau đó cập nhật API revision thành
`15a08c6f0b091e62f8ef9ba25d6d303d50cc8882a1023bc9b08fe56df8774c20`.
Script repair đọc revision từ source tại thời điểm chạy và yêu cầu thêm
`capabilities.quoteActionPreimages=true`; không cần hardcode revision cũ trong lệnh host.

Chưa chuyển sang kiểm thử tích hợp Chrome/Edge/Admin khi API mới chưa sẵn sàng.

## Sửa lỗi SeSecurityPrivilege của lần áp dụng host tiếp theo

Host báo preflight qua nhưng Set-Acl lỗi PrivilegeNotHeldException/SeSecurityPrivilege.
Đã đọc lại disk sau sự cố: owner/group đều SID KIN\kaito -1001, DACL protected=true,
4 ACE cũ vẫn có mặt (gồm nhóm sandbox RX -1003), directChildren=0. API vẫn runtime
670fd…/revision75d2…/Outbox=false. Đây là quan sát thực, không suy rằng exception luôn rollback.

### Nguyên nhân đã tái hiện

- Đã kiểm tra implementation FileSystemProvider của Windows PowerShell5.1 đang cài:
  SetSecurityDescriptor(path,descriptor) gọi overload với AccessControlSections.All
  (giá trị15), overload tạo descriptor mới qua SetSecurityDescriptorBinaryForm.
- Descriptor từ Get-Acl bình thường có bốn cờ modified=false. Nạp lại binary với
  sections=All làm OwnerModified/GroupModified/AccessRulesModified/AuditRulesModified
  đều true, dù descriptor được đọc không có SACL được nạp.
- Vì thế Set-Acl đi qua provider có thể yêu cầu persist Audit/SACL ngoài mục tiêu
  DACL. Audit write đòi SeSecurityPrivilege; không phải bằng chứng thiếu WRITE_DAC
  của chủ thư mục. Get-Acl không dùng -Audit, không yêu cầu đọc SACL thật để sửa này.
- Đã tái hiện chính xác lỗi đó khi dùng cách cũ trên fixture rỗng trong workspace
  bằng tài khoản unelevated Kin\CodexSandboxOffline. Đọc lại disk sau lỗi vẫn thấy4 ACE.

### So sánh phương án

| Phương án | Đánh giá |
|---|---|
| Chạy Administrator/cấp SeSecurityPrivilege | Không cần thiết; mở rộng quyền để phục vụ thao tác SACL không mong muốn. Loại |
| Chỉ đổi flags của đối tượng rồi vẫn gọi Set-Acl | Provider có thể rehydrate All trở lại. Không giải quyết đúng ranh giới persist |
| SetNamedSecurityInfoW với DACL flags, owner/group/SACL=null | Hợp lệ, nhưng cần P/Invoke và quản lý bộ nhớ; không cần thêm khi .NET trực tiếp đã đáp ứng |
| icacls /remove:g theo SID | Khả thi sau preflight xác nhận đúng một ACE; cần xử lý external process/exit code và phạm vi mọi Allow ACE của SID. Không dùng fallback tự động |
| Directory.SetAccessControl với descriptor mới chỉ Access | Chọn: API .NET có sẵn, yêu cầu DACL write, bỏ qua PowerShell provider; kiểm tra được modified sections và disk thật |

### Source đã đổi

- private_storage_acl.ps1: New-PrivateStorageDaclOnlyDescriptor dùng overload
  SetSecurityDescriptorBinaryForm(bytes, AccessControlSections.Access), sau đó
  Set-PrivateStorageDaclOnly gọi trực tiếp IO.Directory.SetAccessControl.
- repair script gọi setter DACL-only, giữ toàn bộ path/identity/owner/ACE/preimage/
  empty/reparse/ancestor guards. Lỗi persist đọc lại metadata thực và chặn restart.
- ACL_VERIFIED nay in thêm groupSid, writer và auditWriteRequested=false. Owner/group
  còn được kiểm bởi exact SDDL postcondition. Không ghi lại SACL hoặc đổi credential.
- Không áp dụng ACL thật từ sandbox. Chỉ operator host có owner/ADC thích hợp chạy Apply.

### Hồi quy đã chạy

- 26/26 ACL regression, filesystemWrites=0. Case mới kiểm Owner/Group/Audit modified
  đều false, Access modified=true và protected DACL giữ nguyên trong descriptor ghi.
- test_private_storage_dacl_only.ps1 thực thi Windows persistence trên fixture mới
  trong workspace, không nâng quyền: DACL_ONLY_WINDOWS_PASS.
  legacySeSecurityFailureReproduced=true, observedAcesAfterLegacyAttempt=4,
  finalAces=3, protected=true, owner/group/parent ACL preserved=true,
  privateStorageTouched=false. Fixture rỗng đã được xóa bằng đúng đường dẫn, không recursive.
- Launcher regression và PowerShell syntax checks đạt. Không chạy lại Flutter/API
  suites đã đạt vì source ứng dụng/API không đổi trong đợt sửa ACL này.

Lệnh host duy nhất không đổi, nhưng nay gọi implementation DACL-only:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\repair_vifarm_private_storage_acl.ps1 -Apply -RestartApi
```

Không cần Administrator. Chờ ACL_VERIFIED và API_NEW_SOURCE_READY thực từ host;
chưa coi regression fixture là đã sửa ACL kho thật hoặc đã nạp API. Revision hiện
cần nạp là b743f32… theo ORDER_FULFILLMENT_CURRENT.md; script đọc hash đầy đủ từ source.
