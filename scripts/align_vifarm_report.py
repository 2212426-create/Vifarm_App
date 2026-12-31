"""Align handoff documents with the user-selected Word; never modifies Word.

Uses the read-only extraction in .tooling/report-audit/current-report.json.
Preserves task/status bodies; updates report identity, exact F requirements and
the resolved R00 gate. Acceptance remains separate from a source mapping.
"""
import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDIT = ROOT / '.tooling/report-audit'
REPORT = ROOT / 'ViFarm_Nhom32_ChinhSua/32_BaoCaoToanVan.docx'


def main():
    extracted = json.loads((AUDIT / 'current-report.json').read_text(encoding='utf-8'))
    sha = hashlib.sha256(REPORT.read_bytes()).hexdigest()
    assert sha == extracted['sha256'], 'Report changed: extract and review again first'
    mapping = next(t for t in extracted['tables'] if len(t['rows']) == 34 and t['rows'][1][0] == 'F01')
    specs = next(t for t in extracted['tables'] if len(t['rows']) == 34 and t['rows'][1][0].startswith('F01 '))
    by_id = {r[0][:3]: (i + 2, r) for i, r in enumerate(specs['rows'][1:])}
    assert set(by_id) == {f'F{i:02d}' for i in range(1, 34)}
    trace = {'source': extracted['source'], 'sha256': sha, 'mappingTable': mapping['table'],
             'specificationTable': specs['table'], 'functions': by_id}
    (AUDIT / 'report-function-trace.json').write_text(json.dumps(trace, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    identity = f'`{extracted["source"]}` (SHA-256 `{sha}`)'
    gap_path = ROOT / 'VIFARM_REPORT_GAP_ANALYSIS.md'
    gap = gap_path.read_text(encoding='utf-8')
    start = gap.index('Ngày rà soát:')
    end = gap.index('Workspace', start)
    gap = gap[:start] + (
        'Ngày rà soát: 2026-12-21. **ĐÃ XÁC ĐỊNH BÁO CÁO ĐỐI CHIẾU; SẢN PHẨM VẪN ĐANG NGHIỆM THU**.\n\n'
        f'Nguồn chính thức theo thư mục người dùng chỉ định: {identity}. File thực tế có tên '
        '`32_BaoCaoToanVan.docx`; không đổi tên hoặc sửa Word. Đã trích nội dung các phần, phụ lục '
        'và 40 bảng; ánh xạ F01–F33 khớp bảng XML 35 (Phụ lục B), đặc tả lấy trực tiếp từ bảng XML 40 '
        '(Phụ lục E). Số bảng XML dùng cho truy vết, khác số bảng in trong thân báo cáo. R00 thiếu tài liệu đã đóng.\n\n'
    ) + gap[end:]
    gap = gap.replace('Yêu cầu trong mapping báo cáo trước', 'Yêu cầu trong báo cáo đã xác định')
    lines = []
    for line in gap.splitlines():
        if re.match(r'^\| F\d{2} \|', line):
            cells = line.split('|')
            fid = cells[1].strip()
            row_number, spec = by_id[fid]
            cells[2] = ' ' + ' — '.join(spec).replace('|', '/') + f' [E: XML t40 r{row_number}] '
            if fid == 'F05':
                cells[3] = ' Cần kiểm chứng thực tế: repository có phân trang substring và cursor; không chỉ prefix '
                cells[4] = ' Báo cáo xác nhận một ký tự, không dấu và không cắt âm thầm sau 50 docs; còn thiếu UI/performance mới '
                cells[5] = ' Giữ code pagination hiện có; QA nhiều trang, focus/restore, P95 trên cùng workload '
            if fid == 'F14':
                cells[3] = ' Đã triển khai mới: private API upload/draft/submit, Flutter form/viewer, versioned staff review '
                cells[4] = ' SDK/Rules Emulator đạt; bucket production/PAP/IAM chưa xác minh; chưa có Chrome/Android UI E2E mới '
                cells[5] = ' Chạy UI owner–staff trên QA; cấu hình bucket riêng tư đã được phê duyệt; không chuyển URL legacy tự động '
            if fid == 'F24':
                cells[3] = ' Đã sửa store review: Admin/Flutter gọi trusted API, audit/private evidence và guards version/role '
                cells[4] = ' Có test API/SDK/Rules; các mutation quản trị khác và UI review còn cần nghiệm thu '
                cells[5] = ' QA review/resubmit/concurrency/self-review/role revoke; tiếp tục R09 cho users/products/reports/ads '
            if fid == 'F33':
                cells[3] = ' Cần kiểm chứng thực tế: code hiện có lọc bán kính store/product qua tọa độ và store owner đúng '
                cells[4] = ' Báo cáo nêu hạn chế radius/coords; source đã có filter nhưng chưa có QA vị trí mới '
                cells[5] = ' Không viết lại filter; QA tọa độ hợp lệ/thiếu, 10/20/50 km, permission và sản phẩm ngoài vùng '
            line = '|'.join(cells)
        lines.append(line)
    gap = '\n'.join(lines) + '\n'
    gap = gap.replace('Khoảng trống chưa chốt: ràng buộc phi chức năng chính xác, Use Case chi tiết, schema và kết quả thực nghiệm của bản báo cáo được yêu cầu, do thiếu đúng file.',
                      'Đã chốt nguồn yêu cầu: §1.2–1.3 mục tiêu/phạm vi; §3.2 chức năng/NFR; §3.3–3.4 Use Case/luồng; §3.6 dữ liệu/quyền; §4.3 môi trường và thực nghiệm; Phụ lục B/E đủ 33 mã. Các kết quả thực nghiệm Word không được gán thành lượt chạy mới.')
    marker = '\n## Chỉ tiêu phi chức năng và phạm vi được báo cáo xác nhận\n'
    if marker not in gap:
        gap += marker + (
            '\nNguồn: §3.2.2/bảng XML 12 và §4.3.7 p1259. Đây là mục tiêu, không phải kết quả đã đạt.\n\n'
            '| Yêu cầu | Tiêu chí | Gate thực nghiệm |\n|---|---|---|\n'
            '| Search | Loading trong 1 giây; P95 ≤3 giây | Đo UI cùng mạng/tập dữ liệu; API fixture không thay thế |\n'
            '| Video preload | P95 khung hình đầu ≤3 giây | Profile đồng thiết bị/mạng/workload; Chrome GPU hiện bị chặn |\n'
            '| Ổn định | 30 swipe không crash trên Android | Chưa chạy thiết bị mới do adb permission |\n'
            '| Phân quyền | 100% bộ ca sai quyền bị từ chối | Emulator có ca âm; chưa suy sang mọi thao tác production |\n'
            '| Tải | 20 phiên đồng thời trên mẫu | Đo riêng; báo cáo p1259 ghi chưa đo, không thay bằng 20 HTTP request |\n\n'
            '§1.3 p552 và §5.2.2 p1312 xác định thanh toán/giao nhận bên ngoài và chứng nhận quyền sở hữu pháp lý ngoài phạm vi hiện tại; không tự đưa các chức năng trong phạm vi ra ngoài. '
            '§4.3.6 tách H30 và CDR-src; §4.3.5 tách 8.300/2.000/76 cặp; §4.3.7 Debug/Profile khác workload. Không sửa protocol, mẫu số hay metric. '
            'Private intake mới dùng Firebase Storage qua Admin API như một adapter riêng tư bổ sung trong kiến trúc Firebase sẵn có, giữ Cloudinary cho media công khai; không chuyển giấy tờ sang public Cloudinary để khớp tên trường trong phụ lục.\n'
        )
    gap_path.write_text(gap, encoding='utf-8')

    plan_path = ROOT / 'VIFARM_REPORT_IMPLEMENTATION_PLAN.md'
    plan = plan_path.read_text(encoding='utf-8')
    plan = plan.replace('**Chưa chốt đối chiếu báo cáo mới vì thiếu đúng file được yêu cầu**; R00 là dependency để ký acceptance theo báo cáo, không ngăn sửa lỗi độc lập đã xác minh.',
                        f'**Đã chốt nguồn yêu cầu**: {identity}; R00 đã hoàn tất định danh/trích xuất/ánh xạ. Nghiệm thu F01–F33 vẫn phụ thuộc bằng chứng thực thi, không chỉ mapping.')
    a, b = plan.index('## R00 '), plan.index('## R01 ')
    plan = plan[:a] + (
        '## R00 — Chốt nguồn đối chiếu chính thức\n\n'
        '- Giai đoạn/ưu tiên: 0/P0. Trạng thái: DONE — report identity và trace đủ 33 mã.\n'
        f'- Nguồn: {identity}.\n'
        '- Đã kiểm: mục tiêu/phạm vi, Use Case, schema, NFR, phương pháp/giới hạn thực nghiệm và B/E; metadata và trace trong .tooling/report-audit/.\n'
        '- Tiêu chí đạt: mapping 35 và specification 40 đủ F01–F33, report hash không đổi; không chỉnh báo cáo.\n'
        '- Giới hạn riêng: workspace không có .git và remote chưa đối chiếu được; dùng filesystem manifest, không suy HEAD/uncommitted diff.\n\n'
    ) + plan[b:]
    plan = plan.replace('PLANNED; chưa triển khai intake', 'IMPLEMENTED source/API/Flutter; unit và SDK/Rules Emulator có; UI E2E và bucket production chưa nghiệm thu')
    # Update only R05 state, leaving other planned tasks untouched.
    a, b = plan.index('## R05 '), plan.index('## R06 ')
    part = plan[a:b].replace('Trạng thái: PLANNED.', 'Trạng thái: IMPLEMENTED trusted review/audit và Admin UI; fresh browser acceptance pending.')
    plan = plan[:a] + part + plan[b:]
    plan_path.write_text(plan, encoding='utf-8')

    for name in ['VIFARM_IMPLEMENTATION_TRACKER.md', 'VIFARM_FINAL_TEST_RESULTS.md', 'VIFARM_DEFENSE_DEMO_GUIDE.md']:
        p = ROOT / name
        content = p.read_text(encoding='utf-8')
        section = ('## Đối chiếu báo cáo đã được xác nhận\n\n'
                   f'Người dùng đã chỉ định thư mục có {identity}. Gate thiếu báo cáo ở bản trước đã đóng; '
                   'mọi dòng “thiếu đúng Word” phía dưới là ghi nhận lịch sử trước khi nhận đường dẫn và không còn là blocker hiện tại. '
                   'Không dùng việc có tài liệu để nâng các test/thiết bị chưa chạy lên PASS. Xem GAP_ANALYSIS và kế hoạch đã cập nhật.\n\n')
        marker = '## Đối chiếu báo cáo đã được xác nhận\n'
        if marker not in content:
            first, rest = content.split('\n', 1)
            content = first + '\n\n' + section + rest.lstrip('\n')
        p.write_text(content, encoding='utf-8')
    assert hashlib.sha256(REPORT.read_bytes()).hexdigest() == sha
    print('Aligned 33 exact specifications and 5 handoff documents; Word/research unchanged.')


if __name__ == '__main__':
    main()
