# 5 Bài Tập Thực Hành Sửa Code Nhỏ (`DEFENSE_PRACTICE.md`)

> Bộ 5 bài tập thực hành giúp sinh viên tự tay đọc, sửa một đoạn mã nhỏ trên nhánh cục bộ (hoặc nhánh thực hành riêng) và tự chạy kiểm thử để hiểu sâu cơ chế hoạt động.
> **Lưu ý:** Không commit/push lên nhánh báo cáo `24df311`, không chạy `firebase deploy`, không chỉnh sửa dữ liệu production.

---

## Phần 1: Đề Bài Thực Hành

### Bài 1: Bổ sung điều kiện miễn trừ Auto Hold khi `appealStatus == "approved"`
- **File mục tiêu:** [firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/firebase_adapter.py#L101-L149) (`evaluate_auto_hold`)
- **Bối cảnh:** Hiện tại `evaluate_auto_hold()` kiểm tra `copyrightExemptionGranted` + `copyrightExemptionSha256`. Nếu trong một kịch bản kiểm thử hoặc dữ liệu cũ có video đã được duyệt khiếu nại (`appealStatus == "approved"`) và Admin chưa kịp bật `copyrightExemptionGranted`, nhưng vẫn khớp SHA-256 ở lần quét lại, ta muốn an toàn hơn.
- **Yêu cầu:**
  1. Đọc hàm `evaluate_auto_hold()` tại dòng 101–149.
  2. Thêm kiểm tra: nếu `str(video_doc.get("appealStatus") or "").strip().lower() == "approved"` và `str(video_doc.get("autoMatchedSha256") or "") == upload_sha256` (hoặc khi `video_doc.get("sha256") == upload_sha256`), trả về `None` để không Auto Hold lại.
  3. Viết thêm 1 test case trong [test_firebase_adapter.py](file:///d:/Vifarm_App/services/video-fingerprint/tests/test_firebase_adapter.py) kiểm chứng điều kiện mới này.

### Bài 2: Chặn scheme URL không hợp lệ trong `VideoMediaUrl.resolvePlaybackUrl`
- **File mục tiêu:** [video_media_url.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/utils/video_media_url.dart#L38-L60)
- **Bối cảnh:** `VideoMediaUrl.resolvePlaybackUrl()` chuẩn hóa `10.0.2.2` và dẫn xuất URL Cloudinary. Tuy nhiên nếu `video.playbackUrl` hoặc `video.videoUri` chứa chuỗi không phải `http://` hoặc `https://` (ví dụ đường dẫn cục bộ `file://` hoặc chuỗi rác), `VideoPlayerController.networkUrl(Uri.parse(url))` sẽ ném lỗi khi khởi tạo.
- **Yêu cầu:**
  1. Đọc `VideoMediaUrl.resolvePlaybackUrl()` (dòng 38–60).
  2. Viết hàm private `_isValidNetworkUrl(String url)` kiểm tra `Uri.tryParse(url)` có `scheme == 'http' || scheme == 'https'` và `host.isNotEmpty`.
  3. Nếu URL cuối cùng không hợp lệ, trả về `''` thay vì trả chuỗi rác.
  4. Bổ sung 1 unit test trong [video_media_url_and_cache_test.dart](file:///d:/Vifarm_App/apps/mobile-flutter/test/features/video_feed/video_media_url_and_cache_test.dart).

### Bài 3: Khắc phục lỗi tương phản chữ trên form khiếu nại Dark Mode
- **File mục tiêu:** [video_copyright_detail_sheet.dart](file:///d:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/layouts/video_copyright_detail_sheet.dart) (khu vực build form `TextField` cho `_reasonController`, `_evidenceNoteController`, `_evidenceUrlController`)
- **Bối cảnh:** Trong [VF_AI_006_R5_REPORT.md](file:///d:/Vifarm_App/VF_AI_006_R5_REPORT.md#L67) có ghi nhận ô nhập trên bottom sheet tối `#14151A` đang bị thừa hưởng nền trắng hoặc màu chữ gợi ý khó đọc.
- **Yêu cầu:**
  1. Tìm các `TextField` trong `video_copyright_detail_sheet.dart` (từ dòng 361 trở đi).
  2. Đặt `style: const TextStyle(color: Colors.white)` và `decoration: InputDecoration(..., filled: true, fillColor: Color(0xFF1F2128), hintStyle: TextStyle(color: Colors.white54))`.
  3. Chạy `flutter analyze` để đảm bảo 0 lỗi cú pháp/lint.

### Bài 4: Siết quyền ghi cho collection `campaign_analytics` trong Firestore Rules
- **File mục tiêu:** [firestore.rules](file:///d:/Vifarm_App/firebase/firestore.rules#L356-L358)
- **Bối cảnh:** Dòng 356–358 của `firestore.rules` đang để `allow read, write: if true;` cho `campaign_analytics/{id}`, cho phép bất kỳ ai (kể cả chưa đăng nhập) sửa hoặc xóa số liệu phân tích.
- **Yêu cầu:**
  1. Đọc dòng 356–358 trong `firebase/firestore.rules`.
  2. Đổi thành: chỉ người dùng đã đăng nhập (`isSignedIn()`) mới được `create`, và chỉ `isAdminOrModerator()` mới được `read, update, delete`.
  3. Thêm 2 test case kiểm tra user thường không thể `update`/`delete` `campaign_analytics` vào [test_security_rules.py](file:///d:/Vifarm_App/firebase/tests/test_security_rules.py) và chạy trên Firebase Emulator.

### Bài 5: Chuẩn hóa xử lý `note` rỗng trong `approveFirebaseVideo()` (Admin Web)
- **File mục tiêu:** [firebaseModeration.ts](file:///d:/Vifarm_App/apps/admin-web/src/lib/firebaseModeration.ts#L436-L473)
- **Bối cảnh:** Trong `approveFirebaseVideo()`, tham số `note` có giá trị mặc định `'Kiểm duyệt viên xác nhận thủ công qua Admin Web Firebase'`, nhưng nếu caller truyền chuỗi toàn khoảng trắng `"   "`, `reviewNote` lưu lên Firestore sẽ bị rỗng/khoảng trắng.
- **Yêu cầu:**
  1. Đọc hàm `approveFirebaseVideo()` tại dòng 436–473.
  2. Chuẩn hóa `const normalizedNote = note.trim() || 'Kiểm duyệt viên xác nhận thủ công qua Admin Web Firebase';` và dùng `normalizedNote` cho `reviewNote` ở dòng 466.
  3. Chạy `npx tsc --noEmit` tại `apps/admin-web` để kiểm tra kiểu TypeScript.

---

## Phần 2: Đáp Án Tham Khảo (Tự Đối Chiếu Sau Khi Làm)

### Đáp án Bài 1 (`firebase_adapter.py`)
```python
    if (
        str(video_doc.get("appealStatus") or "").strip().lower() == "approved"
        and upload_sha256
        and str(video_doc.get("sha256") or "") == upload_sha256
    ):
        return None
```
Đặt ngay sau khối kiểm tra `copyrightExemptionGranted` ở dòng 118 của `firebase_adapter.py`.

### Đáp án Bài 2 (`video_media_url.dart`)
```dart
  static bool _isValidNetworkUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }
```
Tại `resolvePlaybackUrl()`, kiểm tra `_isValidNetworkUrl(result) ? result : ''` trước khi trả về.

### Đáp án Bài 3 (`video_copyright_detail_sheet.dart`)
Bọc một helper widget/decoration dùng chung cho 3 `TextField` (`_reasonController`, `_evidenceNoteController`, `_evidenceUrlController`):
```dart
InputDecoration _darkInputDecoration(String hint) {
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Colors.white54),
    filled: true,
    fillColor: const Color(0xFF1F2128),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Colors.white24),
    ),
  );
}
```
Và thêm `style: const TextStyle(color: Colors.white)` cho mỗi `TextField`.

### Đáp án Bài 4 (`firestore.rules`)
```javascript
    match /campaign_analytics/{id} {
      allow create: if isSignedIn();
      allow read, update, delete: if isAdminOrModerator();
    }
```

### Đáp án Bài 5 (`firebaseModeration.ts`)
```typescript
  const normalizedNote =
    note.trim() || 'Kiểm duyệt viên xác nhận thủ công qua Admin Web Firebase';
```
Sau đó gán `reviewNote: normalizedNote` trong `batch.update(videoRef, ...)` ở dòng 466.

---

## Phần 3: Hướng Dẫn Kiểm Thử Cục Bộ (Không Đụng Production)

1. **Kiểm thử Python Worker (Bài 1):**
   ```powershell
   cd d:\Vifarm_App\services\video-fingerprint
   pytest tests/test_firebase_adapter.py -v
   ```
   *(Lưu ý: `test_firebase_adapter.py` cần Firestore Emulator chạy ở `127.0.0.1:8080`, hoặc viết unit test thuần gọi trực tiếp `evaluate_auto_hold()` không cần Emulator).*

2. **Kiểm thử Flutter (Bài 2 & Bài 3):**
   ```powershell
   cd d:\Vifarm_App\apps\mobile-flutter
   flutter analyze
   flutter test --no-pub test/features/video_feed/video_media_url_and_cache_test.dart
   ```

3. **Kiểm thử Firestore Security Rules (Bài 4):**
   Mở terminal 1 chạy Emulator:
   ```powershell
   cd d:\Vifarm_App
   firebase emulators:start --only auth,firestore,storage --project mytiktokclone-f9789
   ```
   Mở terminal 2 chạy test:
   ```powershell
   cd d:\Vifarm_App
   python firebase/tests/test_security_rules.py
   ```

4. **Kiểm thử TypeScript Admin Web (Bài 5):**
   ```powershell
   cd d:\Vifarm_App\apps\admin-web
   npx tsc --noEmit
   ```
5. **Hoàn tác thay đổi thực hành để giữ sạch repo báo cáo:**
   ```powershell
   git checkout -- .
   ```
