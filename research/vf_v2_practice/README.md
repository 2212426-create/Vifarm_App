# VF-V2-001 — Thư Mục Thực Hành Nghiên Cứu Độc Lập (Student Practice)

Thư mục này dành riêng cho sinh viên tự lập trình và kiểm thử hai khối thuật toán nền tảng cho hướng cải tiến V2 (**Local Temporal Alignment & Temporal Localization**):

1. `compute_temporal_iou(pred_interval, gt_interval)`
2. `sliding_window_best_match(sim_matrix, query_times, ref_times, ...)`

## Cấu trúc thư mục

- [student_tasks.py](file:///d:/Vifarm_App/research/vf_v2_practice/student_tasks.py) — Khung bài tập chứa chữ ký hàm, đặc tả và gợi ý `# TODO` (chưa có lời giải).
- [sample_data/temporal_iou_samples.json](file:///d:/Vifarm_App/research/vf_v2_practice/sample_data/temporal_iou_samples.json) — Dữ liệu đầu vào mẫu và `expected_tiou` cho Temporal IoU.
- [sample_data/sliding_window_samples.json](file:///d:/Vifarm_App/research/vf_v2_practice/sample_data/sliding_window_samples.json) — Ma trận tương đồng mẫu và `expected` cho Sliding Window.
- [tests/test_temporal_iou.py](file:///d:/Vifarm_App/research/vf_v2_practice/tests/test_temporal_iou.py) — Unit test cho Temporal IoU.
- [tests/test_sliding_window.py](file:///d:/Vifarm_App/research/vf_v2_practice/tests/test_sliding_window.py) — Unit test cho Sliding Window.
- Hướng dẫn lý thuyết & quy trình làm bài chi tiết: [PERSONAL_PRACTICE_GUIDE.md](file:///d:/Vifarm_App/PERSONAL_PRACTICE_GUIDE.md).

## Cách chạy Unit Test

Tại thư mục gốc `d:\Vifarm_App\`:

```powershell
# Chạy bằng Python tiêu chuẩn (không cần cài thêm thư viện ngoài)
& "D:\ViFarm-Research\VF-AI-001\.venv\Scripts\python.exe" -m unittest discover -s research/vf_v2_practice/tests -v
```

Trước khi sinh viên viết code, các test sẽ báo `NotImplementedError` (trạng thái kỳ vọng của bộ khung bài tập). Mục tiêu của sinh viên là tự cài đặt hai hàm trong `student_tasks.py` cho đến khi toàn bộ test đạt `OK`.
