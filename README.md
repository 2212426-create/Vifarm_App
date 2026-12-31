# ViFarm — Hệ Sinh Thái Video Ngắn & Thương Mại Nông Sản Tích Hợp AI

**ViFarm** (phát triển từ nền tảng TopTop) là monorepo hệ sinh thái mạng xã hội video ngắn nông nghiệp, thương mại nông sản, quản trị kiểm duyệt, gợi ý video khử thiên lệch nhân quả và nhận diện bản quyền tự động.

---

## Cấu Trúc Thư Mục (Project Structure)

```text
ViFarm_App/
├── apps/
│   ├── mobile-flutter/          # Ứng dụng ViFarm chính (Flutter + Riverpod + GoRouter)
│   ├── admin-web/               # Cổng quản trị kiểm duyệt (React 19 + TypeScript + Vite)
├── services/
│   ├── application-api/         # Node.js Application API (src/, test/)
│   ├── recsys/                  # Hệ gợi ý video khử thiên lệch (MF, iDCF, LCDR, CDR, ConAlign, NCF) + FastAPI
│   └── video-fingerprint/       # Copyright AI Worker (pHash + DINOv2 + V2 matcher)
│       ├── benchmarks/          #   Script chạy benchmark, shadow eval và E2E
│       ├── results/             #   Kết quả benchmark (.csv / .json)
│       └── tests/               #   Kiểm thử hợp đồng worker/adapter
├── firebase/                    # Nguồn cấu hình duy nhất cho Firebase (trỏ từ firebase.json)
│   ├── firestore.rules          #   Luật bảo mật Firestore (chuẩn chính thức)
│   ├── firestore.indexes.json   #   Định nghĩa chỉ mục Firestore
│   ├── database.rules.json      #   Luật bảo mật Realtime Database
│   ├── storage.rules            #   Luật bảo mật Cloud Storage
│   ├── snapshots/               #   Bản chụp rules đối chứng (published / candidate / RTDB)
│   └── tests/                   #   Kiểm thử security rules
├── scripts/
│   ├── ops/                     # Khởi chạy ứng dụng, host, worker, RecSys, build/USB Android
│   ├── firebase/                # Export, sync rules, publish RTDB/Storage ACL, vận hành Firebase
│   ├── qa/                      # Kiểm thử trình duyệt, kiểm tra inventory & recovery
│   └── tests/                   # Kiểm thử đơn vị cho các script
├── docs/
│   ├── architecture/            # Kiến trúc Firebase & luồng bản quyền/khiếu nại
│   ├── operations/              # Hướng dẫn vận hành, triển khai, rollback & demo bảo vệ
│   ├── diagrams/                # Sơ đồ kiến trúc SVG & trình xem mô hình tương tác
│   ├── security/                # Tài liệu bảo mật (xử lý lộ API key...)
│   └── slides/                  # Slide trình bày dự án
├── archive/
│   └── mobile-android/          # Ứng dụng Android native Java (bản TopTop legacy tham chiếu)
├── test-fixtures/               # Dữ liệu mẫu dùng chung cho kiểm thử
├── firebase.json & .firebaserc  # Cấu hình Firebase CLI
├── package.json                 # Script kiểm thử mức workspace
└── README.md
```

> **Link chia sẻ video:** `https://hubertphung.github.io/vifarm-share-page/?id=<videoId>` mở ứng dụng bằng `vifarm://open/video/<videoId>` (Flutter) hoặc `toptop://video/<videoId>` (Android cũ).

---

## Kiến Trúc Tổng Quan

```mermaid
flowchart TD
    FL["apps/mobile-flutter\n(ViFarm Mobile & Web)"]
    AW["apps/admin-web\n(Admin & Moderator Dashboard)"]
    API["services/application-api\n(Node.js Application API)"]
    RS["services/recsys\n(FastAPI + PyTorch RecSys)"]
    VF["services/video-fingerprint\n(Copyright V2 AI Worker)"]
    FB[("Firebase\nAuth, Firestore, RTDB, Storage")]
    CL["Cloudinary CDN"]
    GM["Google Gemini AI"]

    FL <--> FB
    FL <--> API
    FL <--> RS
    FL --> CL
    FL --> GM
    AW <--> FB
    AW <--> API
    AW --> CL
    AW --> GM
    API <--> FB
    RS <--> FB
    VF <--> FB
```

---

## Khởi Chạy Nhanh

### 1. Ứng dụng di động Flutter (`apps/mobile-flutter`)
```bash
cd apps/mobile-flutter
flutter pub get
# Chạy kèm biến môi trường Gemini (tạo env.json từ env.example.json)
flutter run --dart-define-from-file=env.json
```
Chi tiết xem [apps/mobile-flutter/README.md](apps/mobile-flutter/README.md) và [docs/operations/OPERATIONS.md](docs/operations/OPERATIONS.md).

### 2. Web quản trị (`apps/admin-web`)
```bash
cd apps/admin-web
npm install
# Tạo .env từ .env.example
npm run dev
```

### 3. Dịch vụ gợi ý (`services/recsys`)
Xem hướng dẫn môi trường, thực nghiệm và API tại [services/recsys/README.md](services/recsys/README.md) và kiến trúc thư mục tại [services/recsys/docs/architecture/directory_layout.md](services/recsys/docs/architecture/directory_layout.md).

### 4. Copyright AI Worker (`services/video-fingerprint`)
- Khởi chạy trên Windows: `scripts/ops/start_firebase_worker.ps1`
- Kiểm tra trạng thái / dừng worker: `scripts/ops/check_firebase_worker.ps1`, `scripts/ops/stop_firebase_worker.ps1`

### 5. Kiểm thử nhanh mức Workspace
```bash
# Domain tests (Application API)
npm run test:domain

# Kiểm thử script quản trị & host
node --test scripts/tests/test_group_owner_metadata.cjs
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/tests/test_start_vifarm_host.ps1
```

---

## Tài Liệu Tham Khảo Chính

- **Kiến trúc:** [docs/architecture/FIREBASE_ARCHITECTURE.md](docs/architecture/FIREBASE_ARCHITECTURE.md), [docs/architecture/COPYRIGHT_APPEAL_FLOW.md](docs/architecture/COPYRIGHT_APPEAL_FLOW.md)
- **Vận hành & Triển khai:** [docs/operations/OPERATIONS.md](docs/operations/OPERATIONS.md), [docs/operations/FIREBASE_DEPLOYMENT_GUIDE.md](docs/operations/FIREBASE_DEPLOYMENT_GUIDE.md), [docs/operations/ROLLBACK_GUIDE.md](docs/operations/ROLLBACK_GUIDE.md), [docs/operations/DEMO_RUNBOOK.md](docs/operations/DEMO_RUNBOOK.md)
- **Trình diễn & Giới hạn:** [docs/operations/VIFARM_DEFENSE_DEMO_GUIDE.md](docs/operations/VIFARM_DEFENSE_DEMO_GUIDE.md), [docs/operations/KNOWN_LIMITATIONS.md](docs/operations/KNOWN_LIMITATIONS.md)
- **Bảo mật:** [docs/security/gemini-api-key-exposure.md](docs/security/gemini-api-key-exposure.md)

---

## Giấy Phép

Phát hành theo giấy phép [MIT License](LICENSE).
