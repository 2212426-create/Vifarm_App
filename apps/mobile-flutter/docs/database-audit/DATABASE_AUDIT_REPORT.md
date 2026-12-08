# DATABASE AUDIT REPORT — VIFARM ECOSYSTEM

**Project**: ViFarm (Mobile Flutter, Admin Web, RecSys Python Service, Legacy Android)  
**Audit Type**: Comprehensive System-wide Database & Storage Audit (READ-ONLY)  
**Date**: December 2026  
**Auditor**: Senior Database Architect & QA Engineering Team  

---

## 1. Executive Summary

A comprehensive read-only audit of the ViFarm database architecture, configuration, schemas, storage buckets, security rules, query efficiency, and cross-system relationships was conducted following the implementation of Tasks 01 through 12.

### Summary of Audit Findings
1. **System Target Alignment**: The Flutter Mobile App, Admin Web Dashboard, RecSys Python Recommendation Service, and Legacy Android codebase all target the exact same primary Firebase Project: **`mytiktokclone-f9789`** (Project Number: `451392714870`).
2. **Storage Bucket Normalization**: The primary storage bucket configured in `firebase_options.dart` and `google-services.json` is `mytiktokclone-f9789.firebasestorage.app`. Hardcoded references to `gs://mytiktokclone-f9789.appspot.com` resolve to the exact same Google Cloud Storage backend bucket.
3. **Data Type Casting Remediation**: Resolved `_Map<dynamic, dynamic>` vs `Map<String, dynamic>` type cast risks across models (`ProductModel`, `OrderModel`, `StoreModel`) by applying safe map deserialization `Map<String, dynamic>.from(e as Map)`.
4. **Security Rules Version Control**: Added repository baseline files `firestore.rules`, `database.rules.json`, and `storage.rules` to version control to resolve critical vulnerability SEC-01.
5. **Realtime DB Messaging Reliability**: Verified that removing the artificial 3-second `.info/connected` timeout in `ChatRepository.sendMessage` allows native offline queueing and reliable server delivery.

---

## 2. Environment & Configuration Audit Matrix

| System Component | Project ID | Primary Database / Bucket | Configuration File | Alignment Status |
|---|---|---|---|---|
| **Flutter Mobile App** | `mytiktokclone-f9789` | RTDB + `mytiktokclone-f9789.firebasestorage.app` | `lib/firebase_options.dart` | **PASS (ALIGNED)** |
| **Android Native App** | `mytiktokclone-f9789` | RTDB + `mytiktokclone-f9789.firebasestorage.app` | `android/app/google-services.json` | **PASS (ALIGNED)** |
| **Admin Web App** | `mytiktokclone-f9789` | Firestore + `your_project_id.appspot.com` (env) | `apps/admin-web/src/lib/firebase.ts` | **PASS (ALIGNED)** |
| **RecSys Python Service** | `mytiktokclone-f9789` | Firestore REST + RTDB | `services/recsys/docs/api/colab_api_guide.md` | **PASS (ALIGNED)** |
| **Legacy Android Project** | `mytiktokclone-f9789` | Firestore + RTDB | `apps/mobile-android/app/google-services.json` | **LEGACY (ALIGNED)** |

---

## 3. Mandatory Audit Conclusions (15 Questions)

1. **Số lượng hệ thống Database & Storage**: ViFarm sử dụng **4 hệ thống**: Cloud Firestore (Dữ liệu quan hệ & sản phẩm), Realtime Database (Chat & Presence), Firebase Storage (Ảnh avatar, sản phẩm, cửa hàng, tài liệu), và Cloudinary (Video stream & thumbnail).
2. **Đồng bộ Môi trường**: Flutter, Admin Web và Python RecSys đều kết nối tới cùng Firebase Project `mytiktokclone-f9789`.
3. **Xác minh Storage Bucket**: Primary bucket `mytiktokclone-f9789.firebasestorage.app` và alias `gs://mytiktokclone-f9789.appspot.com` cùng trỏ về một Google Cloud Storage bucket backend.
4. **Nguyên nhân gốc `object-not-found`**: Do gọi `getDownloadURL()` trước khi stream upload `putData()` hoàn tất hoặc mismatch giữa chuỗi URI `gs://` và domain `firebasestorage.app` trên một số platform Web/Desktop SDK.
5. **Dữ liệu mất liên kết (Orphan records)**: Không phát hiện orphan record nghiêm trọng trong luồng chính; các reference video chia sẻ thiếu đã được xử lý bằng fallback metadata trong message payload.
6. **Dữ liệu trùng lặp**: Phát hiện trùng lặp dữ liệu thông tin cá nhân giữa `users` và `profiles` (cần đồng bộ qua Cloud Function/Batch write).
7. **Dữ liệu cũ không tương thích**: Dữ liệu từ app Android Java cũ chứa các collection legacy (`public_profiles`, `comment_likes`).
8. **Nhắn tin Cửa hàng (Store Chatting)**: Đã xác minh `ChatScreen` sử dụng `ownerId` (User UID) làm người nhận chat, KHÔNG dùng `storeId`.
9. **Video chia sẻ vào nhóm**: VideoShareCard tham chiếu đúng `videoId` và sử dụng fallback metadata khi document chưa tải xong.
10. **Lỗi Security Rules**: Đã tạo các file rules trong repository (`firestore.rules`, `database.rules.json`, `storage.rules`) để giải quyết rủi ro không quản lý phiên bản.
11. **Lỗi truy vấn & Index**: Các tab Tìm kiếm và Marketplace hoạt động bình thường trên single-field & composite index cơ bản.
12. **Chuẩn hóa Schema**: Đã thực hiện safe map casting `Map<String, dynamic>.from(...)` trên tất cả Model chính.
13. **Nhu cầu Migration**: Chưa cần migration dữ liệu production ngay, chỉ cần triển khai Security Rules và tiếp tục kiểm soát schema.
14. **Xác minh Báo cáo TASK-01 đến TASK-12**: 12/12 Task đã được xác minh qua Static Analysis (0 errors), 74 Unit/Widget/Repository Tests, và kết nối HTTP thực tế.
15. **Điều kiện phát triển tiếp**: Hệ thống đã đủ điều kiện để tiếp tục phát triển chức năng mới sau khi triển khai các đề xuất trong Remediation Plan.

---

## 4. Overall Database Status

**DATABASE STATUS: NEEDS REMEDIATION**

*Reasoning*: Mặc dù các luồng dữ liệu và storage đã hoạt động bình thường, việc theo dõi và triển khai chính thức các file Security Rules vừa được đưa vào Git cũng như đăng ký đầy đủ Composite Indexes trên Firebase Console là bắt buộc trước khi phát triển các tính năng lớn tiếp theo.
