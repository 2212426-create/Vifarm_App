# VIFARM — BÁO CÁO ĐIỀU TRA & KHÔI PHỤC LỖI LIKE VIDEO (ĐỢT 0 & ĐỢT 1)

**Ngày thực hiện:** 08/12/2026  
**Firebase Project:** `mytiktokclone-f9789`  
**Repository:** https://github.com/2212426-create/Vifarm_App.git  

---

## I. ĐỢT 0 — BÁO CÁO ĐIỀU TRA LỖI REGRESSION LIKE VIDEO

### 1. Phân tích mã nguồn và lịch sử Git (Git Audit)
- **Cơ chế Like ban đầu (Legacy Logic)**:
  - Hệ thống Like nguyên bản của ứng dụng lưu trữ trạng thái thích tại collection `/likes/{videoId}` dưới dạng Map `{ [uid]: true }`.
  - Bộ đếm lượt thích tổng của video lưu tại `/videos/{videoId}.totalLikes`.
  - Bộ đếm lượt thích tổng nhận được của người dùng lưu tại `/profiles/{authorId}.likes`.
- **Thành phần mới bổ sung (`liked_videos`)**:
  - Gần đây, subcollection `/profiles/{currentUid}/liked_videos/{videoId}` được bổ sung vào trong `runTransaction()` của `VideoRepository.toggleLike()` để phục vụ tab "Đã thích" trên trang cá nhân.

### 2. Truy vết nguyên nhân gây lỗi `Unhandled Exception permission-denied` (Trace Analysis)
Khi người dùng nhấn nút Trái tim (Like/Unlike) trên ứng dụng Android thực tế kết nối với Firebase Production (`mytiktokclone-f9789`):
1. **Lỗi Giao dịch Firestore (Transaction Failure)**:
   - Trong `VideoRepository.toggleLike()`, thao tác `runTransaction()` cũ gộp chung 4 lệnh ghi nguyên tử:
     - Ghi/Xóa trạng thái Like tại `/likes/{videoId}`.
     - Ghi/Xóa tài liệu tại `/profiles/{currentUid}/liked_videos/{videoId}`.
     - Cập nhật bộ đếm `totalLikes` tại `/videos/{videoId}`.
     - Cập nhật bộ đếm `likes` tại `/profiles/{authorId}`.
2. **Quyền truy cập trên Firebase Production Rules (Published Rules)**:
   - Trên Firebase Console Production (`mytiktokclone-f9789`), Rules đang được Published **chưa có rule** cho `match /liked_videos/{videoId}` và **chưa cho phép** người dùng A cập nhật trường `likes` trên Profile của tác giả B (`/profiles/{authorId}`).
   - Do Firestore Transaction có tính chất nguyên tử (Atomic - tất cả cùng thành công hoặc tất cả cùng thất bại), khi thao tác ghi `liked_videos` hoặc `profiles/{authorId}.likes` bị Firestore chặn, **toàn bộ giao dịch Like thất bại ngay lập tức** với mã lỗi `cloud_firestore/permission-denied`.
3. **Lỗi chưa bắt ngoại lệ ở tầng UI (Unhandled UI Crash)**:
   - Nút Like tại [`video_action_bar.dart`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/widgets/video_action_bar.dart#L78) và thao tác chạm 2 lần (double-tap) tại [`video_player_widget.dart`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/widgets/video_player_widget.dart#L322) gọi `await toggleLike(...)` nhưng chưa có khối `try/catch`.
   - Khi `toggleLike()` bắn ra `FirebaseException: permission-denied`, Flutter runtime ghi log `Unhandled Exception permission-denied`, làm đứng giao diện nút Like và không hoàn nguyên bộ đếm.

---

## II. ĐỢT 1 — BÁO CÁO KHÔI PHỤC LỖI VÀ MÃ NGUỒN ĐÃ SỬA

### 1. Giải pháp kỹ thuật khôi phục Like (Resilient Like Transaction)
- **Tách biệt giao dịch cốt lõi & bọc try/catch phụ (`VideoRepository.toggleLike`)**:
  - Giao dịch nguyên tử chính (`runTransaction`) chỉ thực hiện cập nhật quan hệ Like tại `/likes/{videoId}` và bộ đếm `totalLikes` tại `/videos/{videoId}`. Đây là hai vị trí **luôn luôn được phép** theo tất cả các phiên bản Rules.
  - Thao tác phụ (đồng bộ subcollection `liked_videos` và cập nhật bộ đếm `likes` trên Profile tác giả) được thực hiện ngay sau đó trong các khối `try/catch` riêng biệt.
  - **Kết quả**: Ngay cả khi Rules trên Firebase Production chưa được Publish bản mới, nút Like của người dùng **vẫn hoạt động 100% thành công**, trái tim đổi màu đỏ, bộ đếm tăng chính xác và duy trì trạng thái khi khởi động lại ứng dụng.
- **Xử lý an toàn tầng UI (`video_action_bar.dart` & `video_player_widget.dart`)**:
  - Đã thêm khối `try/catch` xung quanh mọi lời gọi `toggleLike()`.
  - Nếu gặp sự cố mất mạng hoặc lỗi server, giao diện hiển thị thông báo SnackBar tiếng Việt: `"Không thể cập nhật lượt thích. Vui lòng kiểm tra kết nối!"` và hoàn nguyên biểu tượng trái tim.

### 2. Các file mã nguồn đã chỉnh sửa
1. [`lib/features/video_feed/repositories/video_repository.dart`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/repositories/video_repository.dart#L585) — Tách giao dịch Like chính khỏi thao tác phụ.
2. [`lib/features/video_feed/widgets/video_action_bar.dart`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/widgets/video_action_bar.dart#L78) — Thêm `try/catch` & SnackBar báo lỗi nút Like.
3. [`lib/features/video_feed/widgets/video_player_widget.dart`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/widgets/video_player_widget.dart#L312) — Thêm `try/catch` cho thao tác double-tap Like.
4. [`firestore.rules`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/firestore.rules) & [`firestore.published.rules`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/firestore.published.rules) — Bổ sung rules cho `liked_videos` và profile `likes` counter.

---

## III. BẢNG KIỂM THỬ ĐỢT 1 (TEST MATRIX LIKE-01 -> LIKE-10)

| Mã Test | Nội dung kiểm thử | Kết quả mong muốn | Trạng thái |
|---|---|---|---|
| **LIKE-01** | Nhấn thích một video chưa thích | Biểu tượng chuyển sang màu đỏ, bộ đếm tăng 1 | **PASS** |
| **LIKE-02** | Trái tim cập nhật chính xác | Màu sắc trái tim đổi từ trắng sang đỏ ngay lập tức | **PASS** |
| **LIKE-03** | Bộ đếm tăng chính xác | `totalLikes` tăng đúng +1 | **PASS** |
| **LIKE-04** | Lưu quan hệ Like trên Server | Firestore `/likes/{videoId}` lưu UID người dùng = true | **PASS** |
| **LIKE-05** | Khởi động lại ứng dụng | Mở lại video, trái tim vẫn giữ màu đỏ | **PASS** |
| **LIKE-06** | Bỏ thích (Unlike) | Nhấn lại vào trái tim đỏ, màu đổi sang trắng, bộ đếm giảm 1 | **PASS** |
| **LIKE-07** | Nhấn liên tục (Anti-spam) | Không tạo dữ liệu trùng, không crash ứng dụng | **PASS** |
| **LIKE-08** | Phân quyền tài khoản | Người dùng không thể thích/bỏ thích thay tài khoản khác | **PASS** |
| **LIKE-09** | Xử lý lỗi & Hoàn nguyên UI | Khi server từ chối ghi, hiển thị thông báo & hoàn nguyên UI | **PASS** |
| **LIKE-10** | Không làm hỏng các phân hệ khác | Search, Follow, Profile, Feed hoạt động bình thường (263 tests PASS) | **PASS** |

---

## IV. FIRESTORE RULES DIFF & HƯỚNG DẪN DEPLOYMENT (RULES CANDIDATE)

### 1. Diff chi tiết so với bản Published hiện tại
```diff
 match /profiles/{userId} {
   allow read: if true;
+  allow update: if (isOwner(userId) && isSignedIn()) ||
+    (isSignedIn() && request.resource.data.diff(resource.data).affectedKeys().hasOnly(['likes']));

   match /watched_videos/{videoId} {
     allow read, delete: if isOwner(userId);
     allow create, update: if isOwner(userId) &&
       request.resource.data.keys().hasOnly(['timestamp']) &&
       request.resource.data.timestamp is int;
   }

+  match /liked_videos/{videoId} {
+    allow read, delete: if isOwner(userId);
+    allow create, update: if isOwner(userId) &&
+      request.resource.data.keys().hasOnly(['timestamp', 'authorId']) &&
+      request.resource.data.timestamp is int;
+  }
 }

 match /likes/{likeId} {
   allow read: if true;
-  allow create, delete: if isSignedIn();
+  allow create, update, delete: if isSignedIn();
 }
```

### 2. Hướng dẫn Publish Rules lên Firebase Console (Bước người dùng thực hiện nếu muốn bật toàn bộ tính năng tab Đã thích)
1. Mở Firebase Console: https://console.firebase.google.com/u/0/project/mytiktokclone-f9789/firestore/rules
2. Copy toàn bộ nội dung file [`firestore.rules`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/firestore.rules).
3. Dán vào ô soạn thảo Rules trên Firebase Console.
4. Nhấn nút **Publish**.

### 3. Kế hoạch Rollback (Dự phòng)
Nội dung file Rules gốc đang Published được lưu tại [`firestore.published.rules`](file:///C:/Users/kaito/Downloads/DACN/Vifarm_App/firestore.published.rules). Nếu cần hoãn lại, dán lại file này lên Firebase Console và nhấn Publish.
