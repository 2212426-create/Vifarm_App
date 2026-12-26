# AI CONTRIBUTION LOG — Minh Bạch Đóng Góp Agent vs Sinh Viên (`VF-V2-002`)

**Mã tác vụ:** `VF-V2-002 — Local-Global Copyright Matching`  
**Ngày thực hiện:** `2026-12-18`  
**Nhánh nghiên cứu cô lập:** `research/vf-v2-002` (tạo từ `feat/copyright-firebase-integration` commit `24df311`; giữ nguyên các thay đổi chưa commit trước đó, không sửa pipeline V1, không merge `master`, không deploy Firebase).

---

## 1. Bảng phân định đóng góp rõ ràng

| Hạng mục | Phần do AI Agent thực hiện | Phần thuộc trách nhiệm Sinh viên (Chưa được ghi nhận hoàn thành cho đến khi sinh viên tự làm) |
|---|---|---|
| **WP1 — Research Isolation & Cache Verification** | Tạo nhánh `research/vf-v2-002`, bảo toàn thay đổi chưa commit, viết [cache_loader.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/cache_loader.py) kiểm tra toàn vẹn `203` file cache `1 FPS`, đối chiếu chéo `100/100` runtime blobs và SHA-256 của mã nguồn V1 + trọng số DINOv2. | Kiểm tra lại nhánh Git, nắm cấu trúc schema cache (`times`, `hashes`, `mirrored_hashes`, `embeddings[N,384]`). |
| **WP2 — Sliding Window & 2 FPS Analysis** | Cài đặt [similarity.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/similarity.py), [sliding_window.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/sliding_window.py) (khảo sát `2s, 3s, 5s, 8s, 10s`), và thực nghiệm cô lập `2 FPS` tại [experiment_2fps.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/experiment_2fps.py). | **Tự lập trình** bài tập `sliding_window_best_match` và `compute_temporal_iou` trong [research/vf_v2_practice/student_tasks.py](file:///d:/Vifarm_App/research/vf_v2_practice/student_tasks.py) (Agent **KHÔNG** viết thay và **KHÔNG** sửa thư mục này). |
| **WP3 — Local Temporal Alignment** | Cài đặt 2 phương pháp đối chiếu cục bộ tại [local_alignment.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/local_alignment.py) (`Diagonal Clustering` và `Constrained Local DP`) để so sánh trực tiếp với Sliding Window. | Đọc hiểu sự khác biệt giữa Sliding Window, Diagonal Clustering và Local DP (đặc biệt hiện tượng over-extension trên `multi_reordered`). |
| **WP4–WP5 — Hybrid Local-Global & Localization** | Cài đặt [hybrid_matcher.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/hybrid_matcher.py) (`V1, V2-A, V2-B, V2-C`), [localization.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/localization.py) (schema 8+5 trường, clamping, Segment Merging, Temporal NMS), và chạy đủ 3 bảng ablation WP4. | Rà soát các đánh đổi Recall/FP/Latency (Sanity Floor vs Score Fusion vs Contrast Guard) để tự trình bày trước hội đồng. |
| **WP6 — Development Benchmark & Unit Tests** | Cài đặt [metrics.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/metrics.py), [run_dev_experiments.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/run_dev_experiments.py), bộ kiểm thử [test_v2_local_matching.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/tests/test_v2_local_matching.py) (`13/13` pass trên cache thật), và xuất 5 file JSON/CSV gắn nhãn `DEVELOPMENT`. | Tự chạy lại thực nghiệm theo hướng dẫn trong [CODE_WALKTHROUGH.md](file:///d:/Vifarm_App/CODE_WALKTHROUGH.md) và kiểm tra thủ công các ca lỗi trong [V2_FAILURE_ANALYSIS.csv](file:///d:/Vifarm_App/V2_FAILURE_ANALYSIS.csv). |
| **WP7–WP8 — Protocol Dataset V2 & Handoff** | Soạn [V2_DATASET_REQUIREMENTS.md](file:///d:/Vifarm_App/V2_DATASET_REQUIREMENTS.md), [V2_EXPERIMENT_PROTOCOL.md](file:///d:/Vifarm_App/V2_EXPERIMENT_PROTOCOL.md), [LOCAL_MATCHING_DESIGN.md](file:///d:/Vifarm_App/LOCAL_MATCHING_DESIGN.md), [CODE_WALKTHROUGH.md](file:///d:/Vifarm_App/CODE_WALKTHROUGH.md), [DEFENSE_QA.md](file:///d:/Vifarm_App/DEFENSE_QA.md), và [VF_V2_002_PROTOTYPE_REPORT.md](file:///d:/Vifarm_App/VF_V2_002_PROTOTYPE_REPORT.md). | Phê duyệt protocol `V2-Val`/`V2-Test`, tự hoàn thành bài tập cá nhân WP5 (`vf_v2_practice`), và ôn luyện phản biện bằng [DEFENSE_QA.md](file:///d:/Vifarm_App/DEFENSE_QA.md). |

---

## 2. Xác nhận tuân thủ đạo đức học thuật & ràng buộc bài tập cá nhân

- **Trạng thái thư mục bài tập sinh viên [research/vf_v2_practice/](file:///d:/Vifarm_App/research/vf_v2_practice/):** **CHƯA ĐƯỢC CHỈNH SỬA** (`git status` & unit test `test_v1_exact_sha256_and_student_practice_untouched` xác nhận `student_tasks.py` vẫn ném `NotImplementedError`).
- **Trạng thái hoàn thành bài tập cá nhân của sinh viên:** **`CHƯA HOÀN THÀNH` (`NOT_COMPLETED_BY_STUDENT_YET`)** — không ghi nhận hoàn thành khi sinh viên chưa tự lập trình và tự nghiệm thu.
- **Không nhận mã nguồn Agent là mã nguồn tự viết của sinh viên:** Toàn bộ gói `research/vf_v2_local_matching/` được ghi nhận rõ là prototype nghiên cứu do AI Agent xây dựng dưới chỉ đạo yêu cầu `VF-V2-002` của người dùng.
- **Không giả mạo dữ liệu hay số liệu:** Mọi số liệu trong `VF-V2-002` đều xuất từ chạy trực tiếp trên `203` file cache thật đã xác minh (và `10` file MP4 thật cho thí nghiệm `2 FPS`), được gắn nhãn `DEVELOPMENT` và tách biệt khỏi mục tiêu `FINAL TEST` của `VF-V2-003`.

---

## 3. Bổ sung đóng góp cho `VF-V2-003 / VF-V2-004` (`2026-12-18`)

| Hạng mục `VF-V2-003/004` | Phần do AI Agent thực hiện | Phần thuộc trách nhiệm Sinh viên |
|---|---|---|
| **WP1 — Evidence Audit** | Viết và chạy [wp1_evidence_audit.py](file:///d:/Vifarm_App/research/vf_v2_local_matching/wp1_evidence_audit.py) đối soát toàn bộ raw CSV, SHA-256, `13/13` unit tests và bất biến `vf_v2_practice` (`PASS_EXACT_MATCH`). | Đối chiếu lại log kiểm toán và xác nhận tính nhất quán số liệu. |
| **WP2–WP4 — Independent Dataset & Leakage Gate** | Kiểm kê `110` nguồn V1, tải & chuẩn hóa `43` nguồn thật có giấy phép CC từ Wikimedia Commons (`wp2_collect_unseen_sources.py`, không dùng AI sinh video), sinh `86` Val + `86` Test truy vấn có kiểm soát FFmpeg (`wp3_generate_datasets.py`), kiểm tra nhãn trực quan Hard-Negative contact sheets, vá rò rỉ tác giả `André Götzmann` và lỗi stale-MP4 bằng `.recipe.sha256`, chạy `wp4_leakage_gate.py` đạt `PASS_ZERO_LEAKAGE`. | Rà soát [V2_DATASET_AUDIT.md](file:///d:/Vifarm_App/V2_DATASET_AUDIT.md), kiểm tra trực quan `evidence_v2_*_hard_neg_sheet.jpg`, xác nhận phân tách `unseen_source` vs `held_out_transformation`. |
| **WP5–WP6 — Validation Selection & Freeze** | Chạy [wp5_validation_selection.py](file:///d:/Vifarm_App/research/vf_v2_benchmark/wp5_validation_selection.py) hoàn toàn độc lập trên `V2_VAL_MANIFEST.json`, thực hiện kiểm định `2 FPS`, khóa mật mã [V2_FROZEN_CONFIG.json](file:///d:/Vifarm_App/V2_FROZEN_CONFIG.json) và [V2_FREEZE_CHECKSUMS.sha256](file:///d:/Vifarm_App/V2_FREEZE_CHECKSUMS.sha256) (`SW2s_086_082_floor_035`, `Top-K = 15`). | Đọc hiểu lý do chọn `SW2s_086_082_floor_035` so với `Diagonal Clustering` & `Local DP` và quy tắc không sửa ngưỡng sau khi khóa. |
| **WP7–WP10 — Final Benchmark, Performance & Go/No-Go** | Cài đặt `extended_eval.py`, `wp7_final_benchmark.py`, `wp9_performance_benchmark.py`; chạy Final Benchmark 1 lần duy nhất, đo Process RSS thực (`445.8 MB` peak), kiểm chứng Retrieval Top-15 (`100%` Recall@5/10/15, `35.74 ms/q`), lập báo cáo [VF_V2_004_FINAL_BENCHMARK_REPORT.md](file:///d:/Vifarm_App/VF_V2_004_FINAL_BENCHMARK_REPORT.md) và quyết định [V2_GO_NO_GO.md](file:///d:/Vifarm_App/V2_GO_NO_GO.md) (`CONDITIONAL GO`). | **Tự hoàn thành bài tập lập trình cá nhân** tại `research/vf_v2_practice/student_tasks.py` (vẫn ở trạng thái **`NOT_COMPLETED_BY_STUDENT_YET`**), tự chạy lại chuỗi kiểm thử và chuẩn bị bảo vệ với [DEFENSE_QA.md](file:///d:/Vifarm_App/DEFENSE_QA.md). |


---

## Phiên Bổ Sung — VF-V2-006/007 (2026-12-18)

- **Vai trò của AI Agent:**
  - Thực hiện đối soát liêm chính nghiên cứu WP0 (`V2_RESEARCH_INTEGRITY_RECONCILIATION.md`, `V2_POST_R1_CHECKSUMS.sha256`).
  - Port mô-đun V2 tự chứa (`services/video-fingerprint/v2_config.py`, `v2_matcher.py`) và chạy kiểm chứng parity `86/86` (`V2_MATCHER_PARITY_RESULTS.csv`).
  - Tích hợp feature flag `V1_ONLY / V2_SHADOW / V2_ASSISTED_REVIEW`, cô lập ngoại lệ V2, schema Firestore `copyright_evidence_v2` & `system_config` vào `firebase_worker.py`, `firebase_adapter.py`, `video_fingerprint_worker.py`, `server.py`, và `firebase/firestore.rules`.
  - Xây dựng giao diện **Copyright Inspector V2** (`apps/admin-web/src/components/CopyrightEvidenceV2Panel.tsx` và tích hợp vào `ModerationInspectorModal.tsx`, `Moderation.tsx`, `firebaseModeration.ts`, `types.ts`, `copyrightCoordinator.ts`).
  - Triển khai & chạy bộ kiểm thử E2E trên Firebase Emulator (`test_v2_e2e_matrix.py`, `test_security_rules.py`), Shadow Evaluation trên 20 video nông nghiệp (`run_shadow_evaluation.py`), kiểm tra hồi quy Flutter (`flutter analyze` / `flutter test`) và kiểm chứng trực tiếp trên trình duyệt kèm ảnh chụp màn hình.
- **Phần giữ nguyên & không nhận thay sinh viên:**
  - Không sửa bất kỳ bài tập cá nhân nào trong `research/vf_v2_practice/`.
  - Không thay đổi cấu hình đã khóa (`V2_FROZEN_CONFIG.json`) hay trọng số DINOv2; không nhận công phần RecSys của nhóm khác.
  - Mọi mã nguồn do Agent tạo trong phiên này được ghi nhận minh bạch là sản phẩm có sự hỗ trợ của AI Agent theo quy chuẩn dự án.

---

## Phần 5 — Phiên Bổ Sung `VF-V2-009 / R1 / R2 / CLOSEOUT` (`2026-12-18 → 2026-12-19`)

| Giai đoạn | Phần do AI Agent thực hiện | Phần do Sinh viên chỉ đạo, phản biện & nghiệm thu |
|---|---|---|
| **VF-V2-009 Phase 1 & R1 (Reconciliation & Security)** | Đồng bộ nhánh `rc/copyright-v2-release` lên `origin/master` (`261cc37`), đối chiếu 3 nguồn Rules và thu hẹp bản vá `+29` dòng (`42/42` test trên đủ `1,246` dòng), thực hiện Media Privacy Spike, thêm phân loại nguồn >60s (`unsupported`), build sạch RC APK từ `7ef66ff` (`SHA-256: 99a2ab74...`). | Kiểm soát phạm vi không sửa RecSys/master, rà soát từng phát hiện bảo mật (`SEC-08D`, `SEC-23`, Media Privacy, Rules diff), quyết định giữ trạng thái `CONDITIONAL_RELEASE_CANDIDATE` và lập cổng phê duyệt WP0. |
| **VF-V2-009-R2 (Controlled Production Verification)** | Cài đặt cổng cô lập WP2 fail-closed (`allowed_video_ids`, `4/4` unit tests), deploy đúng `+29` dòng Rules (`64d1c281`, lưu rollback `80fef021`), thêm đăng nhập Email/Password cho Admin Web (`9eac795`), thực thi `13/13` Production Smoke Tests (`SMK-01..SMK-13`) + `8` ảnh chụp live Inspector (NO `?demo=1`), kiểm thử RC APK trên LDPlayer (`7 PASS / 2 PARTIAL / 3 NOT_EXECUTED`), chạy cleanup `87` docs & đối chiếu `0` diff trên 11 collections, push `origin/rc/copyright-v2-release`. | Cấp phê duyệt chính thức `APPROVAL TO EXECUTE`, yêu cầu đối chiếu trực tiếp trạng thái Firestore, yêu cầu tách bạch rõ kết quả Emulator LDPlayer với thiết bị vật lý, và nghiệm thu gói FINAL QA. |
| **VF-V2-009-CLOSEOUT (Release Freeze & Defense Prep)** | Đóng băng phát hành, xuất `DEMO_DATA_MANIFEST.json`, viết script `scripts/defense_demo_seed.py` và `scripts/vifarm_demo_ops.ps1` (không hardcode credentials), biên soạn `FINAL_RELEASE_HANDOFF.md`, `FINAL_DEMO_CHECKLIST.md`, `STUDENT_LEARNING_ROADMAP.md` và cập nhật lại số dòng/giới hạn cho `CODE_WALKTHROUGH.md`, `DEFENSE_QA.md`, `AI_CONTRIBUTION_LOG.md`. | Mở Pull Request vào `master` qua URL GitHub (không tự merge), thực hiện bổ sung kiểm thử trên điện thoại vật lý khi kết nối, **tự lập trình bài tập cá nhân trong `research/vf_v2_practice/`**, tự ôn tập theo `STUDENT_LEARNING_ROADMAP.md` và trực tiếp bảo vệ trước hội đồng ngày 24/12/2026. |

### Khẳng định cuối cùng về liêm chính học thuật (Release Freeze)
- **Thư mục bài tập cá nhân [research/vf_v2_practice/](file:///d:/Vifarm_App/research/vf_v2_practice/):** Đã xác minh **NGUYÊN VẸN 100%** (lần chỉnh sửa cuối `2026-12-18 20:44` — trước toàn bộ các pha `VF-V2-003 → VF-V2-009-CLOSEOUT`).
- **Tách bạch đóng góp:** AI Agent thực hiện phần mã nguồn, kiểm thử và công cụ vận hành; sinh viên thực hiện định hướng, phản biện, kiểm soát yêu cầu, phê duyệt triển khai và nghiệm thu. Không nhận công RecSys của thành viên khác.
