# VF-DEFENSE-001 — 5 bài tập sửa code nhỏ

Nguồn học: `D:/Vifarm_App`, commit `24df31145915f47045561b0c44c0980c41aeb9fb`. Đối chiếu 07/12/2026. Nội dung bài và đáp án do AI biên soạn (gen). **Chưa áp dụng bất kỳ đáp án nào vào sản phẩm, chưa chạy các test bên dưới.**

Trọng tâm phần người dùng: một phần app, bản quyền và tối ưu video. Không giao bài thay đổi mô hình RecSys do nhóm khác xây dựng/tích hợp.

## Cách thực hiện an toàn và tự đánh giá

Làm trong bản sao học tập tách biệt, không chạy app nối production, không dùng credentials thật. Không đổi ngưỡng nhận diện, không deploy Rules, không chạy worker daemon hoặc các script E2E/live. Các tình huống test mô tả bên dưới là **dữ liệu tổng hợp dành riêng unit test**, không phải video/người dùng production. Tài liệu không tự tạo hoặc nạp các dữ liệu đó.

Mỗi bài: đọc hàm thật → viết dự đoán hành vi trước sửa → thêm ca kiểm tra → sửa nhỏ → chạy lại → giải thích ảnh hưởng và điều chưa giải quyết. Dành 15–25 phút/bài. Đáp án đặt ở phần B để có thể in riêng: in phần A cho sinh viên, phần B cho người hướng dẫn.

Điểm mỗi bài: xác định đúng lỗi/giới hạn (2), sửa đúng phạm vi (3), ca biên và kiểm thử (3), giải thích bằng lời (2). Test không chạy được vì thiếu SDK/dependency phải ghi “chưa chạy”, không ghi pass. Máy kiểm kê hiện không tìm thấy `flutter` trên PATH; cần dùng đường dẫn Flutter SDK có sẵn trên máy học tập hoặc cài môi trường học tập trước.

## Phần A — Đề bài, chưa có đáp án

### Bài 1. Chặn lý do khiếu nại quá dài trước khi gửi

**Nguồn thật:** [FirebaseCopyrightService.submitCopyrightAppeal](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/services/firebase_copyright_service.dart:223); [Rules giới hạn reason](D:/Vifarm_App/firebase/firestore.rules:484).

Service hiện trim rồi chỉ kiểm rỗng; Rules giới hạn 2.000 ký tự. Hãy thêm kiểm tra độ dài sau trim để người dùng nhận lỗi rõ ràng trước khi gọi Firestore. Không thay Rules hoặc schema; vẫn giữ yêu cầu có mô tả/URL bằng chứng. Bài nhỏ này dùng chuỗi ASCII cho kiểm tra biên; chưa xử lý sự khác biệt đếm Unicode giữa các môi trường.

**Tiêu chí:** 2.000 ký tự hợp lệ qua validation; 2.001 bị ArgumentError; chuỗi toàn khoảng trắng vẫn lỗi; đầu vào không hợp lệ không tạo batch hay gọi network. Với đầu vào hợp lệ, bài chỉ kiểm đoạn validation, không kết nối Firebase thật.

**Kiểm thử:** thêm test vào bản sao [wp2_wp4_wp8_upload_appeal_test.dart](D:/Vifarm_App/apps/mobile-flutter/test/features/video_upload/wp2_wp4_wp8_upload_appeal_test.dart), dùng doubles có sẵn cho Firestore. Gọi hàm với note bằng chứng không rỗng để cô lập điều kiện reason. Kiểm cả thông báo lỗi và số thao tác ghi = 0 ở ca bị chặn.

**Câu hỏi miệng:** tại sao kiểm ở client rồi vẫn cần Rules?

### Bài 2. Không nhận FPS NaN hoặc vô hạn

**Nguồn thật:** [extract_features](D:/Vifarm_App/services/video-fingerprint/pipeline.py:224), đặc biệt dòng 234–235. `math` đã được import ở dòng 5.

Điều kiện hiện tại `sample_fps <= 0` chưa loại NaN hoặc +infinity. Hãy từ chối mọi FPS không hữu hạn hoặc không dương ngay trước khi đọc tệp. Không đổi mặc định 1 FPS hay các ngưỡng khóa.

**Tiêu chí:** 0, -1, NaN, +infinity, -infinity → ValueError về sample_fps. Giá trị 1.0 không bị validation này chặn; nếu đường dẫn không tồn tại, phải đi tiếp tới lỗi INVALID_MEDIA. Bài không cần model, không cần download video, không cần inference.

**Kiểm thử:** tạo `test_defense_fps.py` trong bản sao thư mục worker, dùng unittest. Gọi `extract_features` với đường dẫn chắc chắn không tồn tại và `model_loader=None`; kiểm tất cả giá trị lỗi bị chặn trước truy cập model. Các dependency import của pipeline vẫn phải có sẵn.

**Câu hỏi miệng:** tại sao kiểm `x <= 0` không loại được NaN?

### Bài 3. Bảo vệ top-K khỏi giá trị không hợp lệ

**Nguồn thật:** [match_against_gallery](D:/Vifarm_App/services/video-fingerprint/pipeline.py:473), các slice `[:top_k_per_method]` tại dòng 507/511/515.

Giá trị âm trong slice Python không có nghĩa “không lấy ứng viên”; ví dụ `[:-1]` lấy mọi phần tử trừ cuối. Hãy yêu cầu top_k_per_method là số nguyên dương, không nhận bool. Không đổi mặc định 5, không đổi thresholds và không giới hạn lại thuật toán bằng một ngưỡng tự đặt.

**Tiêu chí:** -1, 0, 1.5, True, None → ValueError trước quét gallery. 1 và 5 chạy qua kiểm đầu vào. Với gallery rỗng, kết quả không có candidates; với dữ liệu đặc trưng hợp lệ có sẵn, kết quả mặc định trước/sau phải không đổi.

**Kiểm thử:** tạo `test_defense_topk.py` trong bản sao worker. Với ca lỗi có thể truyền query `{}` và gallery `[]`: validation phải chạy trước mọi truy cập features. Ca hợp lệ dùng query features có shape nhất quán hoặc fixture hiện có; đừng tự sửa điểm để ép pass.

**Câu hỏi miệng:** tại sao bool phải bị loại dù Python coi bool là lớp con int?

### Bài 4. Đọc phản hồi Cloudinary bằng JSON

**Nguồn thật:** [UploadRepository.uploadVideoToCloudinaryWithBytes](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart:189).

Đường upload video đang dùng RegExp lấy secure_url. Hãy dùng JSON decoder và kiểm kiểu để xử lý đúng URL có escape JSON như `https:\/\/...`. Giữ nguyên nhánh status khác 200/201, stream upload, progress và finally đóng client. Không gọi Cloudinary thật. Bài chỉ sửa nhánh upload video này, chưa mở rộng sang upload ảnh.

**Tiêu chí:** 200/201 + chuỗi secure_url hợp lệ → trả URL đã decode; thiếu trường, null, number, body là array, JSON hỏng → Exception rõ nghĩa. Status 500 vẫn giữ lỗi HTTP hiện có. URL ví dụ là dữ liệu unit test tổng hợp, không truy cập mạng.

**Kiểm thử:** dùng injected http.Client đã có ở repository, cho client trả response local. Thêm ca body có escape, ca thiếu key, ca sai kiểu, ca malformed JSON và 500. Đảm bảo client bên ngoài không bị repository tự close; client tự tạo vẫn close trong finally.

**Câu hỏi miệng:** vì sao RegExp không phải cách đọc cấu trúc JSON đáng tin cậy?

### Bài 5. Sửa lỗi giả định khiến cache rebuild theo pool

**Nguồn hiện tại đã đúng:** [feedMetadataCacheProvider](D:/Vifarm_App/apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart:78) đang dùng `ref.read(videoControllerPoolProvider)`.

Đây là **bài tái hiện lỗi giả định do AI tạo**, không phải lỗi hiện còn trong commit. Trong bản sao học tập, đổi duy nhất `read` ở dòng 79 thành `watch`, quan sát regression test rồi sửa về hành vi đúng. Không sửa provider khác hoặc tắt notifyListeners để né lỗi.

**Tiêu chí:** sau nhiều cập nhật vị trí pool, cache giữ nguyên identity, số lần fetch recommended không tăng ngoài ý muốn, feed không chuyển về loading. Vẫn giữ callback onVideoRevoked → pool.evictVideo.

**Kiểm thử:** dùng test đã có tên `pool notifyListeners does not rebuild feedMetadataCacheProvider or videoFeedProvider` trong [feed_pagination_test.dart](D:/Vifarm_App/apps/mobile-flutter/test/features/video_feed/feed_pagination_test.dart). Ghi kết quả trước gây lỗi, sau gây lỗi và sau sửa. Test đang override repository nên riêng assertion fetch count không chứng minh toàn bộ đồ thị provider thật; identity cache là bằng chứng trực tiếp của bài này. Muốn kết luận tích hợp rộng hơn cần test provider graph đầy đủ.

**Câu hỏi miệng:** read ở đây có làm callback thu hồi video mất tác dụng không?

---

## Phần B — Đáp án riêng và hướng dẫn kiểm thử

Các đoạn dưới là **mã sửa đề xuất do AI tạo, chưa có trong commit và chưa được áp dụng**. Chúng không phải trích nguyên văn source hiện hành. Chỉ dùng trong bản sao học tập.

### Đáp án 1

Chèn sau khối kiểm `trimmedReason.isEmpty`, trước xử lý evidence:

```dart
if (trimmedReason.length > 2000) {
  throw ArgumentError('Lý do khiếu nại không được vượt quá 2000 ký tự.');
}
```

Trim trước để khoảng trắng biên không làm vượt ngưỡng vô ích. Validation client phục vụ UX; người dùng vẫn có thể gọi trực tiếp API/SDK nên Rules tiếp tục cần thiết. `String.length` Dart đếm UTF-16 code units, không phải grapheme người dùng nhìn thấy; đây là giới hạn cần nêu nếu mở rộng kiểm thử emoji.

Ca cần thấy: `2000 × 'a'` qua bước này; `2001 × 'a'` lỗi; `'   '` lỗi rỗng; `'  abc  '` dùng lý do `abc`. Không chỉ assert “có exception”; phải kiểm đúng ArgumentError và không có ghi Firestore ở ca bị chặn.

### Đáp án 2

Thay điều kiện đầu extract_features:

```python
if not math.isfinite(sample_fps) or sample_fps <= 0:
    raise ValueError("sample_fps must be finite and positive")
```

NaN không thỏa `<= 0` nên điều kiện cũ lọt qua; isfinite loại cả NaN và infinity. Bài này chưa xác định cách nhận string hoặc bool cho tham số được chú thích float, không tuyên bố đã validation mọi kiểu.

Ví dụ file test **đề xuất**, không cần model hoặc Firebase:

```python
import unittest
from pipeline import extract_features, PipelineError

class FpsValidationTest(unittest.TestCase):
    def test_rejects_invalid_fps_before_media_access(self):
        for value in (0.0, -1.0, float("nan"), float("inf"), -float("inf")):
            with self.subTest(value=value):
                with self.assertRaisesRegex(ValueError, "sample_fps"):
                    extract_features("__defense_missing_file__.mp4", None,
                                     sample_fps=value)

    def test_one_fps_reaches_media_validation(self):
        with self.assertRaises(PipelineError) as caught:
            extract_features("__defense_missing_file__.mp4", None, sample_fps=1.0)
        self.assertEqual(caught.exception.code, "INVALID_MEDIA")
```

Đảm bảo tên tệp thử không tồn tại. Tại thư mục worker bản sao: `python -m unittest test_defense_fps -v`. Import pipeline cần NumPy/OpenCV có sẵn; không tự động tải model. Một test pass không chứng minh quality nhận diện trên video thực.

### Đáp án 3

Chèn ngay sau docstring của match_against_gallery, trước `t0`:

```python
if type(top_k_per_method) is not int or top_k_per_method <= 0:
    raise ValueError("top_k_per_method must be a positive integer")
```

Dùng type chính xác để bool không lọt vào. Điều này cũng không nhận numpy integer; đó là hợp đồng chặt của bài, cần nói rõ. Nếu muốn nhận loại số nguyên khác phải định nghĩa chủ động, không đổi ngầm.

Ví dụ test **đề xuất**:

```python
import unittest
from pipeline import match_against_gallery

class TopKValidationTest(unittest.TestCase):
    def test_invalid_topk(self):
        for value in (-1, 0, 1.5, True, None):
            with self.subTest(value=value):
                with self.assertRaisesRegex(ValueError, "top_k_per_method"):
                    match_against_gallery("query", {}, [], top_k_per_method=value)
```

Tại thư mục worker bản sao: `python -m unittest test_defense_topk -v`. Bổ sung ca hợp lệ bằng fixture features hiện có và so candidate ID/version/score trước–sau. Không chỉ thử gallery rỗng rồi kết luận thuật toán không đổi.

### Đáp án 4

Thêm `import 'dart:convert';` nếu tệp chưa có. Thay phần từ `final data = response.body;` đến lỗi không tìm URL trong nhánh 200/201 bằng:

```dart
dynamic decoded;
try {
  decoded = jsonDecode(response.body);
} on FormatException {
  throw Exception('Phản hồi máy chủ lưu trữ không phải JSON hợp lệ.');
}
final secureUrl = decoded is Map<String, dynamic>
    ? decoded['secure_url']
    : null;
if (secureUrl is String && secureUrl.trim().isNotEmpty) {
  return secureUrl.trim();
}
throw Exception('Không tìm thấy đường dẫn video từ máy chủ lưu trữ.');
```

JSON decoder xử lý escape và cấu trúc, rồi kiểm kiểu để không ép number/null thành URL. Bài chưa thực hiện allowlist host, kiểm scheme hoặc URL signing; không nhận đó là tính năng đã làm.

Ca body thành công: `{"secure_url":"https:\/\/example.invalid\/video.mp4"}` phải trả `https://example.invalid/video.mp4`. Các body `{"secure_url":42}`, `{"secure_url":null}`, `[]`, `{}` và `not-json` phải lỗi. Không kiểm bằng request mạng; response được injected client trả trong unit test.

### Đáp án 5

Khôi phục đúng dòng hiện tại của commit:

```dart
final pool = ref.read(videoControllerPoolProvider);
```

watch tạo phụ thuộc reactive vào ChangeNotifier pool, trong khi cache chỉ cần instance và callback thu hồi. read không xóa callback; `onVideoRevoked: pool.evictVideo` vẫn hoạt động. Không áp dụng quy tắc “luôn dùng read”: UI cần cập nhật theo trạng thái thì watch có vai trò riêng.

Tại thư mục Flutter của bản sao, chạy:

```powershell
flutter test --no-pub test/features/video_feed/feed_pagination_test.dart --plain-name "pool notifyListeners does not rebuild feedMetadataCacheProvider or videoFeedProvider"
```

Nếu pub cache chưa sẵn, xử lý dependency trong bản sao học tập trước; không sửa lockfile sản phẩm để chạy bài. Sau sửa, chạy cả `feed_pagination_test.dart` và `video_controller_pool_test.dart` để kiểm thêm vòng đời và phát độc quyền. Test doubles không chứng minh độ trễ hoặc RAM trên thiết bị thật.

## Ghi kết quả tự làm

| Bài | Hành vi trước | Sửa trong bản sao | Test/lệnh thực chạy | Kết quả và giới hạn |
|---|---|---|---|---|
| 1 | Chưa điền | Chưa điền | Chưa chạy | Chưa xác minh |
| 2 | Chưa điền | Chưa điền | Chưa chạy | Chưa xác minh |
| 3 | Chưa điền | Chưa điền | Chưa chạy | Chưa xác minh |
| 4 | Chưa điền | Chưa điền | Chưa chạy | Chưa xác minh |
| 5 | Code hiện đúng; lỗi được đưa vào bản sao để luyện | Chưa điền | Chưa chạy | Chưa xác minh |

Khi trình bày bài, cần nói được tại sao test có thể thất bại trước sửa và điều kiện nào làm nó pass sau sửa. Không dùng các bài luyện này để tuyên bố source sản phẩm đã được sửa hoặc nghiệm thu.
