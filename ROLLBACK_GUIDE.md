# Hướng Dẫn Rollback Firebase Rules & Code (`ROLLBACK_GUIDE.md`)

> Quy trình khôi phục an toàn cho `mytiktokclone-f9789` nếu phát sinh sự cố sau khi triển khai `VF-AI-006-R1`.

---

## 1. Bản sao lưu Rules hiện hành trước triển khai

Đã sao lưu nguyên trạng ruleset trước khi deploy từ `mytiktokclone-f9789` vào thư mục [`firebase/backups/`](file:///d:/Vifarm_App/firebase/backups):
- Release metadata: [`firebase/backups/live_releases_20261205.json`](file:///d:/Vifarm_App/firebase/backups/live_releases_20261205.json) (ruleset trước đó: `projects/mytiktokclone-f9789/rulesets/462b3df0-e1fb-4790-b4e8-a674a9ed6b90`).
- Nội dung ruleset gốc: [`firebase/backups/live_firestore.rules.bak`](file:///d:/Vifarm_App/firebase/backups/live_firestore.rules.bak).

---

## 2. Rollback Firestore Security Rules

Nếu cần khôi phục ruleset trước khi deploy:

```powershell
# Cách A: Khôi phục trực tiếp file backup bằng Firebase CLI
Copy-Item D:\Vifarm_App\firebase\backups\live_firestore.rules.bak D:\Vifarm_App\firebase\firestore.rules -Force
npx firebase-tools deploy --only firestore:rules --project mytiktokclone-f9789
```

Hoặc khôi phục trong **Firebase Console -> Firestore Database -> Rules -> Version History** và chọn release trước thời điểm deploy `VF-AI-006-R1`.

---

## 3. Rollback Copyright Worker & Code

1. Tắt Firebase Worker:
   ```powershell
   powershell -ExecutionPolicy Bypass -File D:\Vifarm_App\scripts\stop_firebase_worker.ps1
   ```
   *(Các video đang chờ vẫn giữ nguyên trạng thái `pending_review` và `isPublic=false` trên Firestore, không rò rỉ ra Feed công khai.)*
2. Khôi phục nhánh/tag Local Demo ổn định đã khóa ở `VF-AI-005`:
   ```powershell
   git checkout vifarm-copyright-demo-v1.0
   ```
3. Các collection mới (`analysis_requests`, `analysis_jobs`, `analysis_results`, `protected_sources`, `video_fingerprints`) hoàn toàn tách biệt và không làm hỏng dữ liệu cũ (`videos`, `users`, `profiles`, `stores`, `products`, `orders`, `chats`, `journals`).
