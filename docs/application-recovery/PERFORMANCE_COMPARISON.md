## Latest phase-2 measurement boundary (2026-12-19)

[Business QA evidence](BUSINESS_E2E_20261219.md) contains local API request durations and browser screenshots. They measure this Emulator workload only, with no comparable before baseline; no production latency, Android frame-time, memory or research benchmark improvement is claimed. Checkout preview validates stock without reserving it and expires after 120 seconds; it is a correctness control, not a latency optimization. Admin build still warns about large chunks. Existing historical numbers below retain their original workload boundaries.

# Performance comparison

## 2026-12-19 comparable lifecycle measurement

| Workload | Before | After | Same conditions and limits |
|---|---:|---:|---|
| Profile/Inbox streams retained after closing 20 profile and 20 chat row subscriptions | 40 | 0 | Same Flutter ProviderContainer test, same 20 UIDs and counting repository; before failed assertion, after PASS. Measures retained listeners, not network milliseconds or production billing. |

Source: `profile_provider.dart`, `chat_provider.dart`; regression: `test/profile_listener_lifecycle_test.dart`. Share recipient widgets now consume watched state instead of recreating FutureBuilder stream futures on selection rebuild; one-shot contact reads do not leave listeners alive. Concurrent profile/chat consumers can still have separate streams; no claim of complete listener deduplication.

No new same-device cold-start, first-video, swipe, search, checkout, Admin, memory-byte or network-byte timings exist. Historical Emulator timing below is separate. Host Chrome/Android rendering and approved production test accounts are required for those measurements. CORS correction is a functional fix, not a measured latency improvement.

## Delta sau inventory thực

Correctness trước/sau có thể kiểm chứng: Dashboard trước đó chỉ query createdAt nên loại các report legacy timestamp; sau sửa dùng hai query limit 5, gộp tối đa 10 bản ghi và trả 5 mới nhất. Report UI trước đọc toàn collection và dùng Date.now cho thời gian thiếu; sau dùng hai listener limit 50 và không chế timestamp. Đây là giới hạn tải/đúng dữ liệu, **không phải số đo latency production**; dữ liệu hiện có 33 reports nên chưa chứng minh cải thiện ms.

Nguồn inventory cho thấy 5/8 sản phẩm storeId sai và video không qua gate; preload/cache không thể chữa lỗi quan hệ hoặc quyền. Không tối ưu bằng cách bỏ gate. Lần chạy Chrome mới compile/launch debug server được sau sửa DWDS context (lượt compile khoảng 66s, không phải first-frame); renderer không xác nhận được, Android bị chặn môi trường nên chưa có P50/P95 UI trước/sau cùng điều kiện. Giữ số benchmark Emulator lịch sử tách biệt.

The previous baseline did not contain a comparable same-workload benchmark, so no fabricated “before” number is supplied. “After” values below are measured locally and are not Firebase production or device UI claims.

| Workload | Before | After | Conditions | Result |
|---|---:|---:|---|---|
| Product prefix API, 20 concurrent sessions, 100 requests | Not measured under same workload | P50 100.99 ms; P95 154.69 ms; 0 errors | 5 waves × 20 distinct Auth Emulator users, one fixture match, Windows Ryzen 5 7535HS/12 logical CPUs/≈16GB | PASS-EMULATOR |
| Node unit/HTTP | Not comparable | 10/10 pass; HTTP boundary 150 ms class in local run | Local process, no external network | PASS-UNIT |
| Flutter full suite | Historical baseline not comparable | 308 pass, 6 skipped | Flutter test runner, no device | PASS-TEST |
| Flutter Web build | Historical baseline not comparable | Successful `lib/main.dart` build | Local SDK/cache | PASS-BUILD |
| First video frame/jank/memory/RX | Not measured | Not measured | Requires same device/network/media set | BLOCKED |
| Android startup/first frame | Not measured | Build blocked by Gradle Android environment | No device run | BLOCKED |
| Admin Web load | No baseline | Vite build successful; browser capture timeout | Local build, no production API | PARTIAL |

Implemented optimizations: cursor pagination, bounded queries, deduplicated feed generation, shared video controller pool with lifecycle eviction, thumbnail/media URL helpers, Cloudinary `openRead` streaming, server-side search cursor, deterministic outbox IDs, telemetry dedupe and 60-second Admin polling. These changes preserve Rules and moderation gates.

Required next measurement: fixed Android/Chrome device, network profile, sanitized dataset, cold/warm runs, first content/first frame P50/P95, frame build/raster time, memory, bytes transferred, chat/checkout ACK latency and error rate. Do not compare with TikTok/Reels without identical workload.
