"""Edit a separate academic DOCX; preserve original outline, research tables and media."""
from pathlib import Path
from xml.dom import minidom as D
import copy
import hashlib
import io
import json
import re
import zipfile
from PIL import Image, ImageDraw, ImageFont
from report_substantive_revision import PARAGRAPH_EDITS, revise

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / '32_BaoCao.docx'
OUTPUT = ROOT / '32_BaoCao_HocThuat_DoiChieuPhanBien.docx'
INTERNAL = ROOT / 'docs/report-review'
INTERNAL.mkdir(parents=True, exist_ok=True)
W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
original_hashes = {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                   for p in [SOURCE, ROOT / '32_QuangBaNongNghiep.docx']}
with zipfile.ZipFile(SOURCE) as z:
    entries = {n: z.read(n) for n in z.namelist()}
doc = D.parseString(entries['word/document.xml'])
body = doc.getElementsByTagName('w:body')[0]
paras = list(body.getElementsByTagName('w:p'))
blocks = [n for n in body.childNodes if n.nodeType == n.ELEMENT_NODE]
original_text = lambda n: ''.join(t.firstChild.data if t.firstChild else ''
                                 for t in n.getElementsByTagName('w:t'))
def top(n):
    while n.parentNode is not body:
        n = n.parentNode
    return n
def ix(p): return blocks.index(top(paras[p]))
outline_original_xml = ''.join(n.toxml() for n in blocks[ix(76):ix(270)])
research_tables_original = [n.toxml() for n in blocks[ix(1162):ix(1257)] if n.tagName == 'w:tbl']
performance_numbers=[re.findall(r'\d+(?:[.,]\d+)*',original_text(n))
                     for n in blocks[ix(1274):ix(1330)] if n.tagName=='w:tbl']
# Recommendation research belongs to another group and is excluded at the user's request.
math_xml = [n.toxml() for i, par in enumerate(paras) if i not in [644,645,646]
            for n in par.getElementsByTagName('m:oMath')]

def el(name, attrs=None):
    n = doc.createElement(name)
    for k, v in (attrs or {}).items(): n.setAttribute(k, str(v))
    return n
def text_node(text, size=None, bold=False):
    run = el('w:r')
    if size or bold:
        pr = el('w:rPr')
        if size: pr.appendChild(el('w:sz', {'w:val': size}))
        if bold: pr.appendChild(el('w:b'))
        run.appendChild(pr)
    t = el('w:t', {'xml:space': 'preserve'})
    t.appendChild(doc.createTextNode(text)); run.appendChild(t)
    return run
def set_text(p, text):
    assert not p.getElementsByTagName('w:drawing') and not p.getElementsByTagName('m:oMath'), 'Do not flatten drawings/math'
    for n in list(p.childNodes):
        if not (n.nodeType == n.ELEMENT_NODE and n.tagName == 'w:pPr'): p.removeChild(n)
    p.appendChild(text_node(text))
def p(text='', style=None):
    n = el('w:p'); pr = el('w:pPr')
    if style: pr.appendChild(el('w:pStyle', {'w:val': style}))
    if style in ('Heading1', 'Heading2', 'Heading3', 'Heading4', 'Caption'):
        pr.appendChild(el('w:keepNext'))
    if style == 'Heading1': pr.appendChild(el('w:pageBreakBefore'))
    if not style:
        pr.appendChild(el('w:jc', {'w:val': 'both'}))
        pr.appendChild(el('w:spacing', {'w:line': '360', 'w:after': '120'}))
    n.appendChild(pr); n.appendChild(text_node(text)); return n
def h(text, level=2): return p(text, f'Heading{level}')
def table(headers, rows, caption):
    t = el('w:tbl'); pr = el('w:tblPr')
    pr.appendChild(el('w:tblW', {'w:w': 0, 'w:type': 'auto'}))
    borders = el('w:tblBorders')
    for edge in ['top', 'left', 'bottom', 'right', 'insideH', 'insideV']:
        borders.appendChild(el('w:' + edge, {'w:val': 'single', 'w:sz': '4', 'w:color': '777777'}))
    pr.appendChild(borders); t.appendChild(pr)
    grid = el('w:tblGrid')
    for _ in headers: grid.appendChild(el('w:gridCol', {'w:w': 9300 // len(headers)}))
    t.appendChild(grid)
    for ri, row in enumerate([headers] + rows):
        tr = el('w:tr'); rpr = el('w:trPr'); rpr.appendChild(el('w:cantSplit'))
        if ri == 0: rpr.appendChild(el('w:tblHeader'))
        tr.appendChild(rpr)
        for content in row:
            cell = el('w:tc'); cpr = el('w:tcPr')
            cpr.appendChild(el('w:tcW', {'w:w': 9300 // len(headers), 'w:type': 'dxa'}))
            if ri == 0: cpr.appendChild(el('w:shd', {'w:fill': 'E5EEE8'}))
            cell.appendChild(cpr)
            par = p(); par.removeChild(par.lastChild); par.appendChild(text_node(content, 24, ri == 0))
            cell.appendChild(par); tr.appendChild(cell)
        t.appendChild(tr)
    return [p('Bảng *. ' + caption, 'Caption'), t]

# Corrections affect explanation and integration, not research algorithms or results.
changes = {
45: 'Nhóm sử dụng công cụ trí tuệ nhân tạo tạo sinh để hỗ trợ tra cứu, lập trình và biên tập ngôn ngữ. Các đề xuất được xem xét, đối chiếu với mã nguồn và nguồn số liệu trước khi sử dụng.',
46: 'Nhóm chịu trách nhiệm về lựa chọn phương pháp, tính chính xác của dữ liệu, kết luận nghiên cứu và nội dung trình bày trong báo cáo.',
47: 'Thông tin sử dụng công cụ hỗ trợ được lưu trong hồ sơ học thuật kèm theo đồ án.',
71: 'Video ngắn tạo điều kiện trình bày quá trình canh tác, thu hoạch và sơ chế nông sản một cách trực quan. Đề tài nghiên cứu và xây dựng ViFarm nhằm liên kết nội dung này với hồ sơ người sản xuất, tương tác cộng đồng và thông tin sản phẩm. Hệ thống sử dụng Flutter cho ứng dụng người dùng, React cho website quản trị, Node.js/Express.js cho nghiệp vụ máy chủ, Firebase cho xác thực và dữ liệu, Cloudinary cho tài nguyên đa phương tiện. Hướng nghiên cứu chuyên sâu trong báo cáo là nhận diện video tương đồng phục vụ hỗ trợ kiểm duyệt.',
72: 'Phương pháp nhận diện Hybrid Union kết hợp SHA-256, pHash và DINOv2 đạt Precision 89,16%, Recall 74,75% và F1-score 81,32% trên 8.300 cặp biến đổi. Phần xây dựng hệ thống tập trung vào liên kết video với sản phẩm, duy trì nhất quán giao dịch và phân quyền theo danh tính người dùng. Các số đo phát video được trình bày theo từng phiên quan sát, không dùng các phiên có khối lượng thao tác khác nhau để kết luận mức cải thiện hiệu năng.',
74: 'Từ khóa: ViFarm, Flutter, Firebase, video ngắn nông nghiệp, nhận diện nội dung tương đồng, Hybrid Union.',
491: 'Nội dung video cần được tổ chức theo chủ đề, địa phương và nguồn chia sẻ để người xem có thể tìm lại thông tin phù hợp. Trong ViFarm, tìm kiếm, bảng tin khu vực và quan hệ theo dõi tạo các hướng tiếp cận bổ sung cho hành trình khám phá. Báo cáo tập trung vào cách liên kết những hướng tiếp cận này với sản phẩm và người sản xuất.',
531: 'Mục tiêu tổng quát của đề tài là nghiên cứu và xây dựng nền tảng video ngắn dành cho nông nghiệp, hỗ trợ giới thiệu sản phẩm, chia sẻ kinh nghiệm và kết nối người sản xuất với người mua. Hệ thống gồm ứng dụng người dùng, website quản trị, máy chủ nghiệp vụ và thành phần nhận diện video tương đồng hỗ trợ quản lý nội dung.',
73: 'Kết quả của đề tài gồm mô hình nghiệp vụ, kiến trúc, cơ sở dữ liệu, giao diện và các thành phần xử lý phục vụ quảng bá nông sản bằng video. Thực nghiệm kỹ thuật cho phép phân tích tính đúng đắn của các cơ chế đã xây dựng và sự đánh đổi giữa chất lượng đối sánh, độ phủ và tài nguyên hệ thống. Giá trị kinh tế và mức độ chấp nhận của cộng đồng sản xuất nông nghiệp cần được đánh giá bằng nghiên cứu người dùng thực tế.',
528: 'Bài toán đặt ra yêu cầu kết nối ba lớp thông tin: nội dung mô tả quá trình sản xuất, danh tính người cung cấp và dữ liệu giao dịch. Một video hấp dẫn chỉ hỗ trợ quảng bá khi người xem có thể truy cập đúng sản phẩm, hiểu điều kiện mua và duy trì liên hệ với người bán. Vì vậy, đề tài tiếp cận đồng thời mô hình nghiệp vụ, tổ chức dữ liệu và các phương pháp hỗ trợ khám phá, quản lý nội dung.',
533: 'Các mục tiêu cụ thể được xác định theo yêu cầu của nền tảng nông nghiệp: tổ chức nội dung dễ tiếp cận, liên kết đúng người sản xuất và sản phẩm, bảo vệ dữ liệu cá nhân, xử lý giao dịch nhất quán và hỗ trợ quản trị. Nghiên cứu nhận diện tương đồng được đánh giá bằng độ chính xác, độ phủ và F1-score trên tập cặp video xác định.',
550: 'Phạm vi nghiên cứu chuyên sâu gồm SHA-256, pHash, DINOv2 và Hybrid Union cho nhận diện video tương đồng. Mã nguồn có tích hợp tùy chọn với dịch vụ gợi ý của nhóm khác; dịch vụ này được xem là thành phần bên ngoài, không thuộc đóng góp thuật toán và thực nghiệm của nhóm trong báo cáo.',
560: 'Đóng góp chính của đề tài là thiết kế nền tảng gắn nội dung video với cộng đồng và thông tin sản phẩm nông nghiệp, xây dựng các luồng dữ liệu và kiểm soát truy cập, đồng thời nghiên cứu hợp tập ứng viên Hybrid Union để hỗ trợ kiểm duyệt. Việc tách tệp video gốc khỏi bản phát đáp ứng hai yêu cầu khác nhau là đối sánh nội dung và phân phối video trên thiết bị.',
547: 'Các nội dung Gemini, chiến dịch địa phương và khảo sát người dùng được xem xét trong mối quan hệ với nhu cầu quảng bá nông sản; phạm vi kết luận được xác định tại Chương V.',
554: 'Nhóm áp dụng phương pháp phát triển lặp tăng dần: phân tích yêu cầu, mô hình hóa dữ liệu và trạng thái, xây dựng thành phần phần mềm, sau đó kiểm tra hành vi và tính nhất quán. Các quyết định thiết kế được đối chiếu với những ràng buộc của dữ liệu tài liệu và nền tảng video trên thiết bị di động.',
555: 'Đánh giá phần mềm kết hợp kiểm thử logic, giao diện và hợp đồng phân quyền. Đánh giá thuật toán sử dụng tập dữ liệu, đơn vị quan sát và giao thức riêng; kết quả ngoại tuyến được diễn giải theo giới hạn của dữ liệu thực nghiệm.',
557: '1.4.2 Phương pháp phân tích kết quả',
558: 'Kết quả được phân tích trên ba phương diện: khả năng biểu diễn nghiệp vụ nông nghiệp, tính đúng đắn của cơ chế dữ liệu và chất lượng phương pháp nghiên cứu. Các chỉ số có khác biệt về tập dữ liệu, cách chia tập hoặc điều kiện đo được trình bày riêng để tránh suy luận vượt quá phạm vi thực nghiệm.',
562: 'Báo cáo bám theo sáu chương của đề cương gốc. Chương I đặt vấn đề, tổng quan và trình bày cơ sở lý thuyết. Chương II phân tích bài toán, tác nhân và yêu cầu nghiệp vụ. Chương III trình bày phương pháp và giải pháp đề xuất. Chương IV mô tả thiết kế, cơ sở dữ liệu và xây dựng hệ thống. Chương V trình bày thực nghiệm, phân tích kết quả và giới hạn nghiên cứu. Chương VI tổng kết đóng góp và định hướng phát triển.',
565: 'ViFarm lựa chọn công nghệ dựa trên khả năng phục vụ đồng thời nội dung video, dữ liệu thời gian thực và giao dịch nhiều thực thể. Flutter chia sẻ giao diện giữa các nền tảng; Firebase cung cấp danh tính và dữ liệu; Node.js/Express.js tập trung hóa các nghiệp vụ cần máy chủ kiểm tra. Những thành phần này bổ sung trách nhiệm cho nhau trong cùng kiến trúc.',
579: 'Máy chủ nghiệp vụ Node.js/Express.js',
580: 'Tập trung xác minh người dùng, quy tắc giao dịch và thao tác đặc quyền',
581: 'Cần kiểm tra quyền trong từng nghiệp vụ và quản lý vòng đời dịch vụ',
582: 'Bảng 4. Phân chia trách nhiệm giữa các thành phần',
598: 'Thành phần nhận diện video',
599: 'Python / chương trình xử lý nền',
600: 'Đặc trưng, yêu cầu xử lý, phiên bản tài sản và kết quả',
469: 'End-to-end — kiểm thử hành trình xuyên suốt từ giao diện đến kết quả nghiệp vụ',
480: 'UI',
481: 'User Interface — giao diện người dùng',
607: 'Giao dịch và ghi theo lô hỗ trợ cập nhật nguyên tử trong phạm vi một cơ sở dữ liệu [15]. Với các luồng đi qua Firestore và Realtime Database, hệ thống kết hợp sự kiện bền vững với xử lý có thể gửi lại để duy trì nhất quán cuối cùng. Quy tắc truy cập kiểm tra quyền của truy vấn nên truy vấn phải được xây dựng đúng điều kiện dữ liệu [16].',
626: 'Website quản trị sử dụng React, TypeScript và Vite [25], [26]. Node.js/Express.js đảm nhận xác thực yêu cầu, xác nhận mua hàng, thay đổi trạng thái đơn và cấp phiên chat. Chương trình nhận diện tương đồng sử dụng Python. Dịch vụ xếp hạng bên ngoài, nếu được cấu hình, được tích hợp qua API; phần tích hợp này không thay đổi phạm vi nghiên cứu và trách nhiệm nghiệp vụ của hệ thống.',
625: '2.4.4 Website quản trị và máy chủ nghiệp vụ',
786: 'Quản trị viên quản lý tài khoản, gian hàng và chiến dịch; kiểm duyệt viên xem xét nội dung trong phạm vi được cấp. Thành phần nhận diện tương đồng cung cấp tín hiệu để hỗ trợ xem xét, khiếu nại và quản lý phiên bản nội dung. Quyết định quản trị tiếp tục gắn với vai trò và quy tắc nghiệp vụ.',
785: '3.3.4 Quản trị và hỗ trợ kiểm duyệt',
656: 'Khách khám phá nội dung công khai; người dùng xác thực tham gia tương tác và giao dịch. Chủ gian hàng được xác định theo quan hệ sở hữu tài nguyên. Quản trị viên và kiểm duyệt viên thực hiện các nghiệp vụ trong phạm vi vai trò. Các dịch vụ dữ liệu, media và nghiên cứu hỗ trợ những tác nhân này, còn quyết định về thông tin sản phẩm và nội dung cần xét duyệt vẫn có trách nhiệm con người.',
675: 'Thực hiện xử lý theo định danh yêu cầu và hợp đồng dữ liệu',
679: 'Yêu cầu chức năng được phân tích theo hành trình từ khám phá nội dung đến tiếp cận sản phẩm và trao đổi với người sản xuất. Mỗi hành trình có tiền điều kiện, dữ liệu đầu vào và kết quả nghiệp vụ xác định, thay vì đồng nhất chức năng với một màn hình giao diện.',
680: 'Các ca sử dụng trọng tâm trong bảng sau mô tả mục tiêu và kết quả cần bảo toàn. Các quan hệ giữa tác nhân và nghiệp vụ được thể hiện tiếp bằng sơ đồ ca sử dụng.',
690: 'Người xem lựa chọn bảng tin. Hệ thống lấy tập video phù hợp với phạm vi nội dung và quan hệ theo dõi, kiểm tra trạng thái công khai, kiểm duyệt và hoạt động, sau đó trả từng trang để phát và tương tác.',
696: 'Máy chủ xác minh hai tài khoản và cấp phiên phòng hội thoại. Ứng dụng ghi nguyên tử tin nhắn, bản xem trước và sự kiện chuyển phát; người nhận theo dõi phòng theo quyền thành viên và cập nhật trạng thái đọc.',
708: 'Máy chủ đọc giỏ, sản phẩm, gian hàng và điều kiện vận chuyển; tính lại giá và tồn kho, tạo đơn cùng biên nhận xử lý trong một giao dịch. Khi gửi lại cùng định danh và nội dung, hệ thống trả kết quả đã tạo.',
714: 'Sự kiện phát sinh từ tương tác hợp lệ được xử lý thành thông báo có định danh xác định. Người nhận đọc danh sách riêng và cập nhật trạng thái đã đọc; gửi lại sự kiện không được làm mất trạng thái này.',
770: 'Các sơ đồ ca sử dụng mô tả ranh giới hệ thống và mục tiêu của tác nhân trong nhóm nội dung, cộng đồng và thương mại. Đăng nhập là tiền điều kiện đối với nghiệp vụ cá nhân; quyền sở hữu và tư cách thành viên tiếp tục được kiểm tra khi thực hiện từng thao tác.',
779: 'Quan hệ theo dõi liên kết sự quan tâm lâu dài của người xem với nguồn nội dung. Việc tạo hoặc hủy quan hệ phải giữ hai chiều và chỉ báo hiển thị nhất quán, đồng thời tuân thủ quyền riêng tư của hồ sơ.',
781: 'Nghiệp vụ nội dung kết nối hoạt động xem, phản hồi và lưu kiến thức. Hội thoại cá nhân phục vụ trao đổi cụ thể với người bán; nhóm hỗ trợ thảo luận kinh nghiệm. Nhật ký mùa vụ, kho kỹ thuật và thời tiết cung cấp ngữ cảnh chuyên ngành để người dùng tìm lại và diễn giải nội dung nông nghiệp.',
784: 'Người mua tiếp cận sản phẩm từ video, tìm kiếm hoặc gian hàng; sau đó chuẩn bị giỏ, địa chỉ và phương thức giao hàng. Người bán cung cấp giá, đơn vị tính, quy tắc số lượng và điều kiện vận chuyển. Với sản phẩm cần thương lượng, báo giá là một đối tượng có phiên bản; chấp nhận báo giá chỉ tạo đơn khi đề nghị còn hiệu lực.',
790: 'Sau xác thực Firebase, ứng dụng lấy UID để đọc tài khoản và hồ sơ. Chỉ tài liệu được xác định thực sự còn thiếu mới được khởi tạo; lỗi quyền không được diễn giải thành một hồ sơ chưa tồn tại. Trạng thái phiên hoàn chỉnh trở thành điều kiện cho các thành phần giao diện và điều hướng sử dụng.',
795: 'Quan hệ theo dõi được lưu bằng hai tài liệu đối ứng, xác định bởi người thực hiện và tài khoản đích. Giao dịch đọc trạng thái hiện có trước khi cập nhật, nhờ đó thao tác gửi lại không tạo thêm quan hệ hoặc làm thay đổi số đếm ngoài dự kiến.',
801: 'Tìm người dùng và video duy trì ngữ nghĩa chuỗi con bằng cách chuẩn hóa tiếng Việt và đọc những cửa sổ dữ liệu công khai có giới hạn. Con trỏ cho phép tiếp tục từ phần đã đọc. Tìm sản phẩm kết hợp tiền tố và bộ lọc nghiệp vụ. Cơ chế này phù hợp với phạm vi dữ liệu của đồ án; chỉ mục toàn văn là một phương án mở rộng khi quy mô tăng.',
819: 'Ứng dụng và website sử dụng Firebase SDK trong phạm vi Security Rules cho phép. Các yêu cầu giao dịch và cấp phiên chat đi qua Node.js/Express.js, mang mã xác thực Firebase. Vì máy chủ sử dụng Admin SDK, máy chủ tự xác minh danh tính, trạng thái, vai trò và quyền sở hữu trước khi xử lý; đặc quyền SDK không thay thế quy tắc nghiệp vụ.',
826: 'Dữ liệu tài khoản được tổ chức theo UID; hồ sơ phục vụ hiển thị nằm ở tập hồ sơ công khai được mã nguồn sử dụng. Hai tập con following và followers biểu diễn quan hệ theo dõi đối ứng. Các biểu diễn cũ không được coi là nguồn dữ liệu mới nếu không có cơ chế cập nhật tương ứng.',
832: 'Tài liệu video là nguồn trạng thái chính, liên kết tác giả qua authorId. Điều kiện hiển thị kết hợp tính công khai, trạng thái hoạt động, quyết định kiểm duyệt và trạng thái media. Quan hệ thích được lưu theo video và UID, kèm chỉ mục cá nhân; bình luận có tác giả, video và quan hệ cha–con. Bản tóm tắt hoặc bộ nhớ đệm phục vụ hiển thị không tự mở rộng quyền truy cập video nguồn.',
858: 'Địa chỉ nhận hàng là dữ liệu cá nhân dưới tài khoản người dùng. Khi thay đổi địa chỉ mặc định, cờ mặc định ở tài liệu địa chỉ và tham chiếu trên tài khoản được cập nhật trong cùng giao dịch. Thông tin địa chỉ chụp tại thời điểm đặt hàng được giữ cùng đơn để diễn giải giao dịch về sau.',
859: 'Gian hàng liên kết chủ sở hữu bằng ownerId; sản phẩm liên kết người bán và gian hàng bằng sellerId và storeId. Giỏ thuộc người mua. Đơn lưu định danh hai bên, danh sách mặt hàng chụp tại thời điểm mua, các tổng tiền và trạng thái giữ tồn. Biên nhận xử lý thuộc giỏ người mua và được tham chiếu từ đơn; báo giá giữ phiên bản đề nghị đã chấp nhận. Các tham chiếu là quan hệ logic được kiểm tra bởi nghiệp vụ, không phải khóa ngoại tự động của cơ sở dữ liệu tài liệu.',
863: 'Nhật ký mùa vụ được tổ chức thành nhật ký và các mục ghi chép; quyền mục ghi chép phụ thuộc nhật ký cha. Kho kỹ thuật lưu tham chiếu video của chủ tài khoản. Chat nhóm sử dụng Firestore với danh sách thành viên và tập tin nhắn; chat cá nhân sử dụng Realtime Database với thành viên đã xác minh, phiên truy cập ngắn hạn, tin nhắn và bản xem trước. Thông báo được phân vùng theo người nhận.',
869: 'UID (định danh), role/status (chuỗi), defaultDeliveryAddressId (chuỗi)',
872: 'UID (định danh), username/fullname/avatarUrl (chuỗi), isPrivate (logic)',
875: 'authorId, sourceVideoUri/playbackUrl (chuỗi); timestamp (mili giây); isPublic (logic)',
881: 'ownerId/storeId/sellerId; listedPrice và stock (số); shippingConfiguration (đối tượng)',
884: 'userId và items (danh sách); địa chỉ có recipientName, phone và isDefault',
887: 'buyerId/sellerId, checkoutId/receiptPath; status, inventoryState; phiên bản báo giá',
889: 'Firestore: chats / messages',
893: 'Cặp UID, schemaVersion, verified, securityEpoch, expiresAtMs; nội dung và trạng thái đọc',
896: 'Phân vùng người nhận, định danh sự kiện và trạng thái đã đọc',
930: 'Điều hướng được tổ chức theo hành trình xem nội dung, khám phá sản phẩm và quản lý tài khoản. Khu vực người bán dùng cùng danh tính với ứng dụng chính nhưng giới hạn thao tác theo gian hàng sở hữu. Khi chuyển từ sản phẩm sang giỏ hoặc quay lại bảng tin, ngữ cảnh nguồn được duy trì để tránh làm đứt hành trình sử dụng.',
931: 'Giao diện ưu tiên video dọc, thao tác tương tác có vùng chạm riêng và liên kết rõ tới sản phẩm hoặc hồ sơ người sản xuất. Trạng thái tải, trống, lỗi và chờ xác nhận có biểu diễn riêng. Những lựa chọn này hỗ trợ người dùng phân biệt dữ liệu đã lưu với một thay đổi đang được xử lý.',
937: 'Hệ thống được xây dựng theo kiến trúc ứng dụng người dùng, website quản trị và máy chủ nghiệp vụ. Firebase Authentication cung cấp danh tính; Firestore và Realtime Database lưu dữ liệu; Cloudinary phân phối media. Những công nghệ này giải quyết các trách nhiệm khác nhau trong cùng một luồng nghiệp vụ.',
935: '4.1 Kiến trúc tổng thể và phân chia trách nhiệm',
936: '4.1.1 Các thành phần và lớp xử lý',
968: 'Flutter và React kết hợp hai đường truy cập: SDK Firebase cho truy vấn và tương tác được Rules bảo vệ, API Node.js/Express.js cho các nghiệp vụ yêu cầu máy chủ quyết định. Mã xác thực Firebase gắn yêu cầu API với danh tính tài khoản. Hình kiến trúc thể hiện riêng máy chủ nghiệp vụ, kho dữ liệu, dịch vụ media và các thành phần nghiên cứu.',
969: 'Ranh giới máy chủ tập trung ở xác nhận đơn, thay đổi trạng thái, kiểm soát tồn kho và phiên chat. Chương trình Python thực hiện nhận diện tương đồng. Thành phần xếp hạng bên ngoài là tích hợp tùy chọn, được ghi rõ nguồn ngoài phạm vi đóng góp nghiên cứu của nhóm.',
972: '4.1.3 Đường đi dữ liệu và xử lý sự kiện',
973: 'Dữ liệu giao dịch và các sự kiện liên quan được ghi bền vững trước khi xử lý tác vụ tiếp theo. Firestore lưu đơn, biên nhận, báo giá và sự kiện nghiệp vụ; Realtime Database phân phối tin nhắn cá nhân và thông báo. Tác vụ nền dùng định danh sự kiện để xử lý lại mà không tạo thông báo trùng hoặc ghi đè xác nhận đã đọc.',
974: 'Luồng phân tích video sử dụng yêu cầu và phiên bản tài sản; chương trình nghiên cứu đọc tệp nguồn và ghi kết quả tương ứng. Luồng phát sử dụng bản media phù hợp thiết bị. Dịch vụ gợi ý cung cấp ứng viên tùy khả dụng và ứng dụng vẫn kiểm tra điều kiện xem trước khi hiển thị.',
984: 'Video tải lên được lưu ở trạng thái chờ xử lý và gắn phiên bản tài sản. Việc tách tệp nguồn khỏi bản phát giữ được đầu vào đối sánh, đồng thời cho phép sử dụng ảnh bìa và bản phát có dung lượng phù hợp trong giao diện.',
990: 'Hộp thư tổ chức hội thoại cá nhân và nhóm trong cùng hành trình giao tiếp. Phiên phòng cá nhân do máy chủ xác minh; quyền nhóm dựa trên thành viên hiện hành. Khi ghi tin nhắn, ứng dụng chờ xác nhận dữ liệu; lỗi gửi giữ lại bản nháp để người dùng có thể thử lại. Danh sách thông báo có trạng thái đã đọc riêng theo người nhận.',
1003: 'Màn hình xác nhận mua hàng tổng hợp các dòng đã chọn, điều kiện vận chuyển từng người bán và thông tin nhận hàng. Ứng dụng gửi yêu cầu có định danh ổn định tới máy chủ, chỉ hiển thị kết quả tạo đơn sau phản hồi thành công. Giá và phí hiển thị ở giao diện được đối chiếu lại trong giao dịch máy chủ.',
1012: 'Danh sách quan hệ kết hợp định danh thành viên với hồ sơ công khai. Mỗi dòng hiển thị tên, ảnh đại diện và liên kết hồ sơ; dữ liệu không khả dụng của một thành viên được xử lý riêng. Các luồng theo dõi, tìm kiếm và mở hồ sơ dùng cùng danh tính để duy trì tính liên tục của tương tác.',
1019: 'Hình 28. Danh sách tài khoản đang theo dõi',
1021: 'Hình 29. Danh sách người theo dõi',
1024: 'Phân quyền quản trị kết hợp kiểm tra phiên ở giao diện với xác minh vai trò tại API và Security Rules. Số liệu thống kê được suy ra từ sự kiện đã ghi, có định nghĩa thời gian và đơn vị đếm; khi không có dữ liệu thì không sinh giá trị ước lượng để trình bày như quan sát thực tế.',
1029: 'Khám phá nông nghiệp theo vị trí kết hợp tọa độ gian hàng và vị trí người xem để tính khoảng cách, lọc theo bán kính. Dự báo Open-Meteo cung cấp ngữ cảnh thời tiết theo vị trí. Những thông tin này hỗ trợ tìm kiếm và tham khảo sản xuất; nội dung do người bán khai báo hoặc dự báo thời tiết không thay cho chứng nhận chất lượng nông sản.',
1036: 'Thực nghiệm đánh giá ba nhóm vấn đề: tính đúng đắn của phần mềm, chất lượng nhận diện video tương đồng và tài nguyên phục vụ video. Kiểm thử logic, widget, hợp đồng dữ liệu và hành trình xuyên suốt được phân biệt theo điểm bắt đầu, kết thúc và môi trường thực thi. Kết quả của một mức kiểm thử không thay thế kết quả của mức khác.',
1037: 'Môi trường mô phỏng cho phép kiểm tra quyền, tính nguyên tử và xử lý gửi lại trong điều kiện kiểm soát. Hình ảnh giao diện được dùng để minh họa tổ chức tương tác. Kết quả trên bộ dữ liệu nghiên cứu và dữ liệu mô phỏng không được suy rộng thành tác động kinh tế đối với người sản xuất.',
1038: 'Các bộ kiểm thử được trình bày riêng theo loại phép kiểm và phạm vi hành vi, không cộng tổng các phép kiểm có thể chồng lặp. Một kịch bản xuyên suốt cần theo dõi cùng giao dịch từ thao tác trên giao diện, yêu cầu nghiệp vụ, dữ liệu đã ghi đến kết quả ở phía người nhận hoặc người bán; truy cập được API hoặc ảnh màn hình đơn lẻ không đáp ứng đầy đủ định nghĩa này.',
1162: '4.3.3 Phương pháp nhận diện video tương đồng',
1163: 'Quy trình nhận diện Hybrid Union kết hợp ba phương pháp: mã băm SHA-256, mã băm cảm nhận pHash và biểu diễn học sâu DINOv2. So với nguyên mẫu lấy mẫu năm khung hình, quy trình mở rộng đối sánh trên chuỗi khung hình và liên kết kết quả theo phiên bản tài sản. Hình quy trình mô tả các bước trích xuất, đối sánh và hợp ứng viên.',
1194: 'Thực nghiệm tích hợp của nghiên cứu ghi nhận 17/17 ca ở nguyên mẫu HTTP Coordinator và SQLite WAL; bộ tích hợp Firebase ghi nhận 10/10 kịch bản nghiệp vụ gồm quản lý nguồn bảo vệ, tự động hạn chế công khai, khiếu nại, thay thế video, phân quyền, tác vụ nền ngoại tuyến và phát video. Đây là các bộ kiểm tra có phạm vi khác nhau và được giữ riêng khi diễn giải kết quả.',
1256: 'Khả năng tổng quát hóa và giới hạn tái lập được thảo luận tập trung tại mục 5.6.',
1276: 'Các số đo Debug và Profile dưới đây là kết quả quan sát theo từng phiên. Điều kiện chọn mẫu và khối lượng thao tác chưa đồng nhất, nên các bảng không được xem là thực nghiệm đối chứng công bằng về hiệu năng trước và sau. Độ trễ chỉ mô tả các sự kiện đã ghi nhận, không đại diện cho mọi thao tác vuốt.',
1277: 'Bảng 20. Số đo Debug ghi nhận ở hai phiên thử',
1279: 'Phiên A',
1280: 'Phiên B',
1289: 'A: 13 frame/16 thao tác; B: 14 init mới/16',
1293: 'Phiên A loại timeout > 4.500 ms; tập sự kiện không tương đương',
1305: 'Phiên B sử dụng tập bộ điều khiển có giới hạn và tải trước',
1307: 'Bảng 21. Số đo hai phiên Profile có khối lượng thao tác khác nhau',
1309: 'Phiên A: 16 thao tác',
1310: 'Phiên B: 30 thao tác',
1327: 'Ở chế độ Profile, phiên A có 16 thao tác và ghi 15 sự kiện khung hình; phiên B có 30 thao tác nhưng chỉ ghi 8 lần sẵn sàng phát, kèm 3 lần tái sử dụng bộ điều khiển và ảnh hưởng của vị trí quảng cáo. Do tập sự kiện không tương đương, không thể lấy chênh lệch P50/P95, lưu lượng hoặc thời gian khởi động trong bảng để kết luận mức cải thiện của hệ thống.',
1328: 'Các số đo được giữ làm quan sát mô tả và cơ sở thiết kế phép đo tiếp theo. Một thực nghiệm đối chứng cần cố định thiết bị, chế độ dựng, mạng, tập và thứ tự video, trạng thái bộ nhớ đệm, lịch quảng cáo và số thao tác chuyển video dự kiến. Hai phía phải dùng cùng mốc đo và cách tính, công bố tổng số lần thử, số thành công, lỗi và quá thời gian. Phân vị của các lần phát thành công phải đi cùng tỷ lệ hoàn thành; không loại riêng các lần chậm ở một phía để làm đẹp kết quả.',
1329: 'Khi đối chiếu chỉ tiêu thiết kế, thời gian khung hình đầu tiên cần được phân biệt với độ trễ tìm kiếm và độ trễ API. Mỗi đại lượng có mốc bắt đầu, mốc kết thúc và điều kiện tải riêng; số liệu của một đại lượng không thay thế cho đại lượng khác.',
1375: 'Đề tài hình thành ViFarm theo hướng liên kết video ngắn với danh tính người sản xuất, thông tin nông sản và tương tác cộng đồng. Mô hình dữ liệu và kiến trúc máy chủ hỗ trợ tổ chức hành trình từ khám phá nội dung tới trao đổi và xử lý giao dịch; các tiện ích mùa vụ, kho kỹ thuật và thời tiết tạo ngữ cảnh ứng dụng trong nông nghiệp.',
1376: 'Đóng góp về hệ thống nằm ở cách phân chia trách nhiệm giữa giao diện, dịch vụ nghiệp vụ, dữ liệu và media; duy trì tính nhất quán của quan hệ xã hội, giỏ hàng và đơn hàng; đồng thời kiểm soát truy cập theo danh tính, sở hữu và tư cách thành viên. Kết quả thực nghiệm phần mềm được giới hạn trong những hành vi và điều kiện đã trình bày tại Chương V.',
1377: 'Về nghiên cứu, Hybrid Union đạt F1-score 81,32% trên 8.300 cặp biến đổi và thể hiện sự đánh đổi giữa độ phủ và số ứng viên cần xem xét. Số đo phát video hiện có mang tính mô tả theo phiên, chưa xác lập mức cải thiện từ một thực nghiệm đối chứng đồng nhất. Hiệu quả quảng bá và tác động đối với người sản xuất là các câu hỏi đánh giá riêng.',
1378: '6.2 Đóng góp khoa học và giá trị ứng dụng',
1379: '6.2.1 Đóng góp kỹ thuật',
1380: 'Thiết kế gắn nội dung, cộng đồng và giao dịch bằng cùng danh tính giúp diễn giải mối quan hệ giữa tác giả, gian hàng và sản phẩm. Cơ chế xử lý lũy đẳng, biên nhận giao dịch và sự kiện bền vững tạo nền tảng cho cập nhật dữ liệu nhất quán. Việc phân biệt tín hiệu tương đồng với quyết định kiểm duyệt giữ vai trò xem xét của con người trong quản lý nội dung.',
1381: '6.2.2 Giá trị ứng dụng trong nông nghiệp',
1382: 'ViFarm tạo một không gian chuyên đề để người sản xuất trình bày quá trình canh tác và người quan tâm tìm lại nguồn chia sẻ, trao đổi hoặc tiếp cận sản phẩm. Nhật ký và kho kỹ thuật hỗ trợ lưu giữ tri thức thực hành. Giá trị này được xác định ở khả năng tổ chức và kết nối thông tin; các giới hạn suy luận đã được tập trung tại mục 5.6.',
1385: 'Hướng phát triển ứng dụng tập trung vào mở rộng độ bao phủ nghiệp vụ mua bán, nâng cao trải nghiệm trên nhiều thiết bị và phát triển khám phá nông sản theo mùa vụ, địa phương. Khi có điều kiện hợp tác, hệ thống có thể kết nối thanh toán, đơn vị vận chuyển và quy trình xác minh nguồn gốc để phục vụ nhu cầu thực tế của nhà vườn và hợp tác xã.',
1386: 'Hướng nghiên cứu tiếp theo là mở rộng tập video có quyền sử dụng, tăng độ đa dạng biến đổi và xem xét các tín hiệu bổ sung cho bài toán tương đồng. Đánh giá phần mềm cần sử dụng cùng giao thức hiệu năng và những kịch bản xuyên suốt có thể theo dõi dữ liệu hai phía. Nghiên cứu người dùng tự nguyện, kết hợp nhiệm vụ thực tế và phản hồi định tính, sẽ giúp đánh giá khả năng hỗ trợ quảng bá nông sản.',
}
# Lecturer review: clarify scope and report results before discussing limitations.
changes.update({
40: 'Nhóm xin cam đoan đồ án “Nghiên cứu và phát triển nền tảng quảng bá sản phẩm nông nghiệp thông qua video ngắn” là kết quả nghiên cứu và thực hiện của nhóm dưới sự hướng dẫn của TS. Nguyễn Thị Lương.',
41: 'Các nội dung, số liệu và kết quả được trình bày trung thực. Tài liệu tham khảo, mã nguồn kế thừa và công cụ hỗ trợ được khai báo theo phạm vi sử dụng. Nhóm chịu trách nhiệm về nội dung báo cáo.',
45: 'Nhóm sử dụng ChatGPT và Codex để hỗ trợ phân tích yêu cầu, tham khảo cách lập trình, tìm nguyên nhân lỗi, xây dựng tình huống kiểm thử và biên tập ngôn ngữ. Quyết định kỹ thuật, lựa chọn phương pháp và kết luận nghiên cứu thuộc trách nhiệm của nhóm.',
46: 'Nhóm đối chiếu nội dung được hỗ trợ với mã nguồn và hồ sơ kết quả trước khi sử dụng. Các số liệu thực nghiệm được lấy từ kết quả đã lưu; công cụ trí tuệ nhân tạo được sử dụng như phương tiện hỗ trợ, không phải nguồn quan sát thực nghiệm.',
47: 'Phụ lục C trình bày ngay trong báo cáo phạm vi sử dụng, dạng yêu cầu hỗ trợ và cách kiểm tra đầu ra. Đây là bản khai báo tóm tắt, không được gọi là nhật ký đầy đủ của mọi yêu cầu đã gửi tới công cụ.',
51: 'Bảng phân công mô tả trách nhiệm được ghi nhận trong hồ sơ nhóm. Việc xác nhận đóng góp cá nhân thuộc trách nhiệm chung của các thành viên trước khi nộp báo cáo.',
56: 'Thành viên theo đề cương đăng ký',
57: 'Đóng góp chuyên môn cụ thể cần được các thành viên xác nhận trước khi hoàn tất bản nộp.',
72: 'Về phần mềm, bộ kiểm thử Node.js/Express.js ghi nhận 28/28 ca đạt; hồ sơ tích hợp cơ sở dữ liệu ghi nhận 20 kịch bản đạt trong môi trường mô phỏng. Về nhận diện, Hybrid Union kết hợp SHA-256, pHash và DINOv2 đạt độ chính xác 89,16%, độ phủ 74,75% và F1-score 81,32% trên 8.300 cặp biến đổi. Các kết quả phần mềm và thuật toán được trình bày theo từng mức kiểm thử và tập dữ liệu.',
73: 'Kết quả của đề tài gồm mô hình nghiệp vụ, kiến trúc, cơ sở dữ liệu và giao diện liên kết nội dung với hoạt động mua bán nông sản. Gemini và chiến dịch địa phương mới được hiện thực một phần; dịch vụ gợi ý của nhóm khác được giữ ở phạm vi tích hợp bên ngoài. Thực nghiệm người dùng và thử nghiệm xuyên suốt nhiều tác nhân là nội dung phát triển tiếp.',
492: 'Nhận diện nội dung đăng lại là vấn đề liên quan trực tiếp đến quản lý nền tảng video. SHA-256 kiểm tra trùng khớp ở cấp byte [7], pHash biểu diễn cấu trúc thị giác [8], còn DINOv2 trích xuất đặc trưng ảnh bằng học tự giám sát [9]. ViFarm khảo sát cách kết hợp các tín hiệu để tạo danh sách video tương đồng phục vụ người kiểm duyệt.',
547: 'Bảng đối chiếu ghi nhận mức thực hiện tại thời điểm lập báo cáo. “Đã làm” được hiểu theo sản phẩm và phép kiểm nêu trong cùng dòng; “làm một phần” thể hiện những bước đã có và phần đánh giá còn thiếu; “thay đổi phạm vi” ghi rõ nội dung được điều chỉnh so với mục tiêu đăng ký.',
556: 'Nhóm sử dụng nền tảng TopTop làm cơ sở cho cấu trúc ứng dụng video ngắn và tích hợp Firebase, Cloudinary. Trên cơ sở đó, nhóm mở rộng nghiệp vụ nông nghiệp, tổ chức ứng dụng Flutter, điều chỉnh website quản trị và bổ sung máy chủ giao dịch. Các thư viện và mô hình công khai được ghi nhận là thành phần kế thừa; phần công việc của nhóm được mô tả theo mô-đun trong bảng sau. Mã nguồn sử dụng giấy phép MIT, kèm nghĩa vụ giữ thông báo cấp phép của thành phần được kế thừa.',
561: '1.6 Bố cục báo cáo',
562: 'Báo cáo được tổ chức thành sáu chương. Chương I đặt vấn đề và giới thiệu cơ sở lý thuyết; Chương II phân tích bài toán; Chương III trình bày giải pháp và lựa chọn công nghệ; Chương IV mô tả thiết kế và xây dựng; Chương V trình bày kết quả thực nghiệm; Chương VI tổng kết và đề xuất hướng phát triển. Cách bố trí này điều chỉnh vị trí một số nội dung so với đề cương đăng ký. Bảng đối chiếu ở mục 1.2.2 ghi rõ mức thực hiện và thay đổi phạm vi.',
647: 'Trong nhận diện cặp video, độ chính xác là tỷ lệ cặp được dự đoán có tương đồng và thực sự đúng; độ phủ là tỷ lệ cặp tương đồng thực được phát hiện. Điểm F1 là trung bình điều hòa của hai đại lượng [28]. TP, FP và FN lần lượt biểu diễn số cặp dương đúng, dương sai và dương bị bỏ sót.',
675: 'Thực hiện xử lý theo yêu cầu và quy tắc dữ liệu của từng nghiệp vụ',
1177: 'Ngưỡng tương đồng sau căn chỉnh thời gian',
1180: 'Ngưỡng cosine sau căn chỉnh thời gian',
1181: 'Lấy mẫu / độ phủ thời gian',
1183: 'Điều kiện căn chỉnh theo thời gian',
1184: 'Tốc độ căn chỉnh',
1186: 'Thử ánh xạ thời gian affine',
1187: 'Số ứng viên đầu / hợp tập',
1203: 'Độ chính xác',
1204: 'Độ phủ',
1205: 'Điểm F1',
1225: 'Dự đoán có tương đồng',
1226: 'Dự đoán không tương đồng',
1227: 'Thực tế có tương đồng',
1230: 'Thực tế không tương đồng',
1242: 'Độ phủ tại 1 và 5 ứng viên đầu, sau áp ngưỡng',
1243: '71/83 = 85,54%',
1244: 'Truy vấn tìm thấy nguồn đúng trong tập ứng viên đạt ngưỡng',
1245: 'DINOv2: độ phủ tại 1 ứng viên đầu trước áp ngưỡng',
1246: '83/83 = 100%',
1248: 'Truy vấn ngoài kho tham chiếu',
1249: '0/20 truy vấn chấp nhận sai; 0/2.000 cặp dương sai',
1250: 'Kết quả áp dụng cho tập ngoài kho gồm 20 truy vấn',
1251: 'Cặp âm khó có hướng',
1252: 'Hybrid Union và DINOv2: 2/76 cặp dương sai; pHash: 0/76',
1253: 'Cảnh cùng chủ đề có thể cần người kiểm duyệt xem xét',
1036: 'Đánh giá phần mềm gồm kiểm thử đơn vị, giao diện, tích hợp cơ sở dữ liệu và thử nghiệm hành trình xuyên suốt. Đánh giá thuật toán sử dụng nhãn từng cặp video. Đánh giá hiệu năng ghi thời gian phản hồi, sự kiện khung hình, lưu lượng và bộ nhớ theo từng môi trường.',
1037: 'Hồ sơ phần mềm gồm bộ kiểm thử Node.js/Express.js, kiểm thử giao diện Flutter và 20 kịch bản tích hợp Firebase Emulator. Các tài khoản và sản phẩm trong Emulator là dữ liệu kiểm thử biệt lập. Những số đo phát video được giữ theo hai chế độ Debug và Profile; nghiên cứu nhận diện sử dụng 100 video tham chiếu.',
1038: 'Đơn vị kết quả được ghi theo từng phép kiểm: số ca đạt ở mức đơn vị/giao diện; trạng thái dữ liệu ở mức tích hợp; và kết quả của các tác nhân ở mức xuyên suốt. Cách phân loại này cho phép xem xét đồng thời tính đúng đắn của mã xử lý và diễn tiến của nghiệp vụ.',
1276: 'Hai bảng sau tổng hợp thời gian, lưu lượng và bộ nhớ của từng phiên Debug và Profile. Mỗi cột đi kèm số thao tác và số sự kiện phát đã ghi. Các giá trị phản ánh những phiên quan sát tương ứng.',
1327: 'Phiên Profile A có 16 thao tác, ghi 15 sự kiện khung hình và một lần quá thời gian; phiên B có 30 thao tác, ghi 8 lần sẵn sàng phát và 3 lần tái sử dụng bộ điều khiển. Vị trí quảng cáo ảnh hưởng số lần chuyển video thực tế. Kết quả cho thấy sự khác biệt về số sự kiện được quan sát; việc so sánh hiệu năng cần được đọc cùng đặc điểm này.',
1329: 'Độ trễ API, thời gian xuất hiện khung hình và lưu lượng mạng phản ánh các phần khác nhau của hệ thống. Số đo tìm kiếm dưới tải mô phỏng được trình bày tại mục 5.2; các bảng ở đây tập trung vào phát video.',
1377: 'Về nghiên cứu, Hybrid Union đạt F1-score 81,32% trên 8.300 cặp biến đổi, đồng thời thể hiện sự đánh đổi giữa độ phủ và số ứng viên cần kiểm duyệt. Về hệ thống, kiểm thử ghi nhận hành vi tính giá phía máy chủ, xử lý lại yêu cầu và hoàn tồn theo trạng thái. Những kết quả này tạo cơ sở cho việc hoàn thiện hành trình mua bán và đánh giá với người dùng thực tế.',
})
changes.update(PARAGRAPH_EDITS)
for i, text in changes.items(): set_text(paras[i], text)

# Copy-edit only the attached outline; preserve its objectives, chapter plan and schedule.
outline_corrections={'gian hang':'gian hàng','người dung':'người dùng','giỏ hang':'giỏ hàng','đơn hang':'đơn hàng'}
for par in paras[76:270]:
    text=original_text(par)
    for old,new in outline_corrections.items():text=re.sub(re.escape(old),new,text,flags=re.IGNORECASE)
    if text!=original_text(par):set_text(par,text)
set_text(paras[258],'Lâm Đồng, năm 2026')
outline_xml=''.join(n.toxml() for n in blocks[ix(76):ix(270)])

# A native Word equation with proper subscripts, rather than a textual C_(...).
def mr(text):
    run=el('m:r');properties=el('m:rPr');properties.appendChild(el('m:sty',{'m:val':'p'}));run.appendChild(properties)
    token=el('m:t',{'xml:space':'preserve'});token.appendChild(doc.createTextNode(text));run.appendChild(token);return run
union=el('m:oMath')
for i,label in enumerate(['Hybrid','Exact','pHash','DINOv2']):
    if i:union.appendChild(mr(' = ' if i==1 else ' ∪ '))
    sub=el('m:sSub');base=el('m:e');base.appendChild(mr('C'));argument=el('m:sub');argument.appendChild(mr(label));sub.appendChild(base);sub.appendChild(argument);union.appendChild(sub)
old_union=paras[641].getElementsByTagName('m:oMath')[0]
old_union.parentNode.replaceChild(union,old_union)
math_xml[2]=union.toxml()
research_tables=[n.toxml() for n in blocks[ix(1162):ix(1257)] if n.tagName=='w:tbl']
research_numbers=[re.findall(r'\d+(?:[.,]\d+)*',original_text(n)) for n in blocks[ix(1162):ix(1257)] if n.tagName=='w:tbl']

def part(a, b): return [n.cloneNode(True) for n in blocks[ix(a):ix(b)]]
def rename(nodes, mapping):
    for node in nodes:
        ps = [node] if node.tagName == 'w:p' else list(node.getElementsByTagName('w:p'))
        for par in ps:
            styles = par.getElementsByTagName('w:pStyle')
            if styles and styles[0].getAttribute('w:val').startswith('Heading'):
                s = original_text(par)
                for old, new in sorted(mapping.items(), key=lambda x: -len(x[0])):
                    if s == old or s.startswith(old + ' ') or s.startswith(old + '.'):
                        set_text(par, new + s[len(old):]); break
    return nodes

def compact_group(nodes, label, title):
    """Use numbered Heading4 consistently for concepts below Heading3."""
    first=True
    subheading=0
    for node in nodes:
        for par in ([node] if node.tagName=='w:p' else node.getElementsByTagName('w:p')):
            styles=par.getElementsByTagName('w:pStyle')
            if not styles or not styles[0].getAttribute('w:val').startswith('Heading'):continue
            if first:
                set_text(par,label+' '+title);styles[0].setAttribute('w:val','Heading3');first=False
            else:
                text=re.sub(r'^\d+(?:\.\d+)*\s+','',original_text(par))
                subheading+=1
                set_text(par,f'{label}.{subheading} {text}')
                styles[0].setAttribute('w:val','Heading4')
    return nodes

main = []
main += part(484,495)
main += table(['Nền tảng tham khảo','Tiếp cận được tài liệu mô tả','Bài học thiết kế cho ViFarm'],[
 ['YouTube Shorts','Tạo và xem video ngắn trên thiết bị di động','Tổ chức nội dung dọc và thao tác tiếp cận tác giả.'],
 ['TikTok Shop','Liên kết video mua sắm với thông tin sản phẩm','Nối video giới thiệu với sản phẩm được chọn.'],
 ['Voso / Postmart','Kênh thương mại điện tử và chương trình hỗ trợ hộ sản xuất nông nghiệp','Tổ chức gian hàng và thông tin nông sản theo người cung cấp.'],
 ['ViFarm, phương án thiết kế','Video nông nghiệp liên kết hồ sơ, gian hàng và tiện ích mùa vụ','Kết hợp giới thiệu sản phẩm với trao đổi kinh nghiệm sản xuất.']
 ],'Tiếp cận của các nền tảng tham khảo và bài học thiết kế')
main += part(526,534)
main += table(['Nội dung đề cương','Kết quả thực tế tại thời điểm báo cáo','Mức thực hiện'],[
 ['Tổng quan quảng bá nông sản và thiết kế hệ thống','Có phân tích bài toán, tác nhân, ca sử dụng, kiến trúc và mô hình dữ liệu.','Đã làm'],
 ['Ứng dụng video ngắn đa nền tảng','Có ứng dụng Flutter, các bảng tin, thao tác video và giao diện nghiệp vụ; kiểm tra hành trình trên nhiều thiết bị chưa đồng bộ.','Làm một phần'],
 ['Web quản trị','Có giao diện React, kiểm tra vai trò và các chức năng quản lý; chưa có bộ kết quả xuyên suốt đầy đủ theo tài khoản quản trị.','Làm một phần'],
 ['Backend Node.js/Express.js','Đã xây dựng API cho giao dịch, tồn kho, phiên chat và sự kiện; có kiểm thử đơn vị và tích hợp mô phỏng.','Đã làm'],
 ['Gemini phân tích và gợi ý hashtag','Có luồng gọi qua máy chủ, kiểm tra dữ liệu và xử lý lỗi; chưa có thực nghiệm gọi dịch vụ thật và đánh giá chất lượng hashtag.','Làm một phần'],
 ['Nhận diện nội dung đăng lại','Có phương pháp Hybrid Union, cấu hình khóa và kết quả trên 8.300 cặp; phần xử lý và kiểm duyệt được kiểm tra trong phạm vi nghiên cứu.','Đã làm'],
 ['Cloudinary phân phối video','Có tệp nguồn, bản phát và ảnh bìa riêng; hồ sơ ghi số đo dung lượng của 17 tài sản.','Đã làm'],
 ['Tương tác, chat và thông báo thời gian thực','Có mô hình dữ liệu và kết quả tích hợp mô phỏng; hành trình gửi mới, phía nhận và trạng thái đọc cần đánh giá đồng bộ.','Làm một phần'],
 ['Chiến dịch quảng bá địa phương','Có bảng tin Lâm Đồng, cấu hình chiến dịch và sự kiện; chưa thực nghiệm hiệu quả ưu tiên hiển thị theo chiến dịch.','Làm một phần'],
 ['Video gắn sản phẩm và giao dịch mua bán','Có liên kết sản phẩm, giỏ, địa chỉ, báo giá và xử lý đơn ở máy chủ; dữ liệu cũ và hành trình hai phía còn cần hoàn thiện.','Làm một phần'],
 ['Đề xuất nội dung và sản phẩm','Gợi ý video dùng dịch vụ nhóm khác ở dạng tùy chọn; sản phẩm liên quan dùng quy tắc dữ liệu. Đã bỏ phần huấn luyện và số liệu gợi ý khỏi đóng góp nghiên cứu của nhóm.','Thay đổi phạm vi'],
 ['Thực nghiệm người tiêu dùng, nhà vườn và người tạo nội dung','Chưa thu thập một bộ nhiệm vụ, thời gian hoàn thành và phản hồi người tham gia để phân tích.','Chưa làm']
 ],'Đối chiếu mục tiêu đề cương với kết quả và thay đổi phạm vi')
main += part(547,557)
main += table(['Mô-đun hoặc nền tảng kế thừa','Phần nhóm xây dựng hoặc mở rộng','Người phụ trách theo hồ sơ'],[
 ['TopTop; Firebase và Cloudinary SDK','Ứng dụng Flutter và các luồng hồ sơ, nội dung, nông nghiệp, gian hàng và giao dịch.','Nguyễn Trung Kiên'],
 ['Khung Web quản trị React có trong nền tảng','Điều chỉnh nghiệp vụ quản trị, vai trò, dữ liệu và kết nối máy chủ.','Nguyễn Trung Kiên'],
 ['Express.js và Firebase Admin SDK','Máy chủ xác nhận đơn, tồn kho, biên nhận, phiên chat và xử lý sự kiện.','Nguyễn Trung Kiên'],
 ['SHA-256, pHash, DINOv2 và thư viện xử lý ảnh công khai','Kết hợp Hybrid Union, thực nghiệm đối sánh và phân tích kết quả nhận diện.','Lê Phạm Mi Đoan'],
 ['Dịch vụ gợi ý của nhóm khác','Tích hợp API tùy chọn và xử lý khi dịch vụ không khả dụng.','Nhóm khác: thuật toán; Nguyễn Trung Kiên: tích hợp']
 ],'Phân định thành phần kế thừa và phần công việc mở rộng của nhóm')
main += part(557,561)
main += [h('1.5 Cơ sở lý thuyết')]
main += compact_group(part(602,611),'1.5.1','Thương mại xã hội, dữ liệu và mô hình hóa')
main += compact_group(part(627,642),'1.5.2','Phân quyền và nhận diện video tương đồng')
main += [h('1.5.3 Chỉ số đánh giá nhận diện video',3)] + part(647,650)
main += compact_group(part(650,653),'1.5.4','Cơ sở đánh giá tài nguyên phát video')
main += [p('Phân vị P50 là trung vị của các thời gian đo; P95 là ngưỡng mà khoảng 95% mẫu quan sát không vượt quá. Bộ nhớ PSS phản ánh phần bộ nhớ quy cho tiến trình, còn lưu lượng theo mã ứng dụng bao gồm các hoạt động mạng của phiên. Đơn vị mẫu và cách chọn sự kiện là cơ sở để diễn giải những chỉ số này.')]
main += part(561,563)
main += [h('CHƯƠNG II PHÂN TÍCH BÀI TOÁN', 1)]
main += rename(part(654, 715) + part(744, 787), {'3.1':'2.1','3.2':'2.2','3.3':'2.3'})
main += [h('2.3.5 Đặc tả nghiệp vụ xác nhận mua hàng', 3),
 p('Tác nhân chính là người mua có phiên hợp lệ và giỏ hàng thuộc quyền sở hữu. Tiền điều kiện gồm sản phẩm đang hoạt động, được duyệt, người bán và gian hàng hợp lệ, số lượng đáp ứng đơn vị tính, giá và điều kiện vận chuyển có thể xác định. Người mua gửi những dòng đã chọn cùng định danh yêu cầu; dữ liệu giá từ giao diện không được xem là giá có thẩm quyền.'),
 p('Máy chủ đọc trạng thái giỏ và tài nguyên liên quan trong giao dịch. Các mặt hàng được nhóm theo người bán để tính tiền hàng, phí và tổng tiền của từng đơn. Việc giữ tồn kho, ghi đơn, biên nhận xử lý và điều chỉnh giỏ được cam kết cùng nhau. Hậu điều kiện thành công là tập đơn có thể truy xuất từ biên nhận và tồn kho phản ánh lượng đã giữ; gửi lại cùng yêu cầu trả về kết quả đó.'),
 p('Khi giá, số lượng, phiên bản báo giá hoặc điều kiện vận chuyển đã thay đổi, giao dịch bị từ chối để người mua xem lại. Nếu máy khách mất kết nối sau khi gửi, định danh yêu cầu được giữ cho lần thử lại. Cùng định danh nhưng nội dung khác là xung đột, không phải một giao dịch mới.'),
 h('2.3.6 Đặc tả hội thoại cá nhân và xác nhận đã đọc', 3),
 p('Người gửi và người nhận là hai tài khoản khác nhau, đang được phép sử dụng hệ thống. Máy chủ xác minh cặp thành viên và cấp phiên truy cập có thời hạn. Mã phòng xác định vị trí dữ liệu, còn quyền tham gia được xác định bằng thành viên đã xác minh và trạng thái phiên.'),
 p('Ứng dụng ghi tin nhắn, bản xem trước hai phía và sự kiện chuyển phát trong một cập nhật nguyên tử. Khi ghi thành công, bên nhận có quyền theo dõi dữ liệu và xác nhận đã đọc. Nếu gửi thất bại, bản nháp được giữ. Việc xử lý lại sự kiện không tạo thông báo thứ hai hoặc chuyển thông báo đã đọc thành chưa đọc.'),
 h('2.3.7 Đặc tả nội dung và quản trị', 3),
 p('Người đăng cung cấp video và siêu dữ liệu, có quyền quản lý tài sản của mình nhưng không tự ghi quyết định kiểm duyệt. Nội dung mới được ghi ở trạng thái chờ xử lý. Khi thay tệp, phiên bản tài sản thay đổi và yêu cầu phân tích mới được gắn với phiên bản đó. Một kết quả cũ không thỏa điều kiện để quyết định trạng thái phiên bản mới.'),
 p('Kiểm duyệt viên xem nội dung và tín hiệu phân tích trong phạm vi vai trò. Quyết định hợp lệ ghi trạng thái và nhật ký; trường hợp sai quyền, thay đổi phiên bản hoặc lỗi ghi không tạo kết quả thành công. Chức năng khiếu nại cung cấp kênh giải trình cho tác giả và không đồng nghĩa với tự động khôi phục nội dung.'),
 h('2.4 Ràng buộc đặc thù của nông sản'),
 p('Nông sản có thể giao dịch theo khối lượng, số lượng hoặc biến thể quy cách. Vì vậy, hệ thống cần biểu diễn đơn vị tính, số lượng tối thiểu, bước tăng số lượng và tồn kho tương ứng; một giá trị dương bất kỳ chưa chắc là số lượng đặt hợp lệ. Giá cố định và giá cần thương lượng dẫn đến hai luồng xác nhận khác nhau, nhưng cùng hội tụ ở cơ chế kiểm tra giao dịch.'),
 p('Địa phương, phạm vi giao nhận và thời điểm cung ứng ảnh hưởng khả năng tiếp cận sản phẩm. Dữ liệu nguồn gốc, quy trình canh tác và mô tả chất lượng do người bán cung cấp cần có quan hệ rõ với sản phẩm; không tự được diễn giải thành chứng nhận độc lập. Nhật ký hoặc video bổ sung ngữ cảnh để trao đổi, thay vì thay thế quy trình kiểm định.'),
 h('2.5 Mô hình tương tác và phản hồi'),
 p('Phản hồi tường minh gồm theo dõi, thích, bình luận và trao đổi; phản hồi hành vi có thể gồm thời gian xem hoặc truy cập nội dung. Mỗi tín hiệu có ý nghĩa khác nhau: thích thể hiện quan tâm, bình luận chứa ngữ cảnh trao đổi, còn xem video chưa chứng minh nhu cầu mua. Các sự kiện được liên kết với đối tượng và thời điểm để phục vụ phân tích đúng đơn vị quan sát.'),
 p('Trong lĩnh vực nông nghiệp, phản hồi về kỹ thuật và điều kiện sử dụng sản phẩm có thể giúp bổ sung thông tin thực hành. Thiết kế cần duy trì nguồn chia sẻ và luồng phản hồi để người dùng phân biệt nội dung giới thiệu, kinh nghiệm cá nhân và thông tin thương mại.')]

main += [h('CHƯƠNG III PHƯƠNG PHÁP VÀ GIẢI PHÁP ĐỀ XUẤT', 1), h('3.1 Liên kết quảng bá với hành trình sản phẩm')]
main += part(788, 789)
main += [p('Giải pháp dùng định danh để nối video với sản phẩm và gian hàng, đồng thời giữ trạng thái của từng đối tượng độc lập. Người xem có thể truy cập sản phẩm được giới thiệu khi sản phẩm còn khả dụng; việc xem được video không tự bảo đảm sản phẩm đủ điều kiện giao dịch. Cách tiếp cận này duy trì mạch khám phá liên tục và tránh sao chép dữ liệu thương mại làm nguồn giá thứ hai.')]
main += rename(part(564, 602), {'2.1':'3.2'})
main += compact_group(part(611,618),'3.2.1','Công nghệ cho ứng dụng người dùng')
main += compact_group(part(618,627),'3.2.2','Cơ sở dữ liệu, media và máy chủ nghiệp vụ')
main += rename(part(787, 788) + part(789, 812), {'3.4':'3.3'})
main += [h('3.3.6 Tính nhất quán giao dịch và quản lý tồn kho', 3),
 p('Máy chủ coi việc tạo đơn là phép chuyển trạng thái trên nhiều tài liệu. Tồn kho được kiểm tra và giữ trong cùng giao dịch với đơn, biên nhận và giỏ. Với sản phẩm có biến thể, lượng tồn được quản lý theo biến thể thực sự được chọn. Quy tắc này ngăn việc hai yêu cầu đồng thời cùng sử dụng một lượng hàng đã hết.'),
 p('Định danh yêu cầu và dấu vết nội dung xử lý tạo tính lũy đẳng. Khi đơn chuyển sang hủy hoặc hoàn trả, chỉ lượng đã được ghi nhận ở trạng thái giữ tồn mới được hoàn; trạng thái đã giải phóng ngăn hoàn lần thứ hai. Lịch sử thao tác giúp phân biệt gửi lại một hành động với một hành động mới.'),
 p('Với báo giá, giá và phí của đề nghị được chụp theo phiên bản. Máy chủ kiểm tra phiên bản hiện hành, thời hạn và mối liên hệ sản phẩm–người bán trước khi chuyển đề nghị thành đơn. Điều này giải quyết trường hợp người mua chấp nhận một báo giá đã được thay bằng đề nghị khác.'),
 p('Ví dụ, khi người mua nhấn xác nhận hai lần vì chưa thấy phản hồi, ứng dụng gửi lại cùng mã yêu cầu. Máy chủ tìm biên nhận đã lưu và trả về cùng mã đơn, thay vì trừ hàng thêm lần nữa. Nếu cùng mã đó nhưng số lượng đã đổi, máy chủ yêu cầu người mua kiểm tra lại. Đây là ý nghĩa thực tế của cơ chế xử lý lũy đẳng trong luồng đặt hàng.'),
 h('3.3.7 Sự kiện bền vững cho thông báo', 3),
 p('Ghi thay đổi nghiệp vụ và gửi thông báo tới một kho dữ liệu khác không tạo thành một giao dịch phân tán mặc định. Giải pháp lưu sự kiện chờ xử lý cùng thay đổi nguồn, sau đó tác vụ nền chuyển sự kiện thành thông báo có định danh xác định. Cơ chế xử lý lại cho phép phục hồi sau gián đoạn mà không nhân đôi kết quả.'),
 p('Trạng thái đã đọc thuộc phía người nhận và được bảo toàn khi sự kiện được xử lý lại. Với tương tác xã hội và đơn hàng, người nhận được xác định từ quan hệ nghiệp vụ; ứng dụng không được tùy ý chọn tài khoản đích ngoài quan hệ đó.')]
main += rename(part(1162,1194) + part(1195,1197), {'4.3.3':'3.4','4.3.4':'3.4.1'})
main += [h('3.5 Khám phá video và lựa chọn nội dung'),
 p('Hệ thống tổ chức khám phá bằng bảng tin theo quan hệ theo dõi, nội dung khu vực và truy vấn video công khai. Tác giả, chủ đề và sản phẩm liên quan cung cấp ngữ cảnh để người xem tiếp tục tìm hiểu. Khi đọc ứng viên từ bất kỳ nguồn nào, ứng dụng vẫn kiểm tra trạng thái và quyền xem của video.'),
 p('Mã nguồn có tích hợp tùy chọn với dịch vụ xếp hạng do nhóm khác xây dựng. Báo cáo chỉ mô tả ranh giới gọi dịch vụ và xử lý khi dịch vụ không khả dụng; thuật toán, dữ liệu huấn luyện và kết quả thực nghiệm của dịch vụ đó không thuộc phần nghiên cứu hoặc đóng góp của nhóm. Luồng xem cốt lõi sử dụng truy vấn dữ liệu được phép khi không có dịch vụ bên ngoài.')]
main += [h('3.6 Tổ chức thông tin nguồn gốc và khám phá địa phương'),
 p('Thông tin sản phẩm gồm danh mục, địa phương và các mô tả về nguồn gốc, chất lượng; thông tin gian hàng cung cấp quan hệ chủ sở hữu và vị trí. Các dữ liệu này hỗ trợ tìm kiếm, lọc và liên kết nội dung trong khu vực. Khi có trạng thái xác minh, trạng thái đó phải có căn cứ riêng và không được suy ra chỉ từ việc trường mô tả có giá trị.'),
 p('Khoảng cách được tính từ tọa độ gian hàng và vị trí được chọn, sau đó dùng để lọc bán kính. Gian hàng không có tọa độ hợp lệ không được gán một vị trí giả để xuất hiện gần người xem. Cách xử lý này ưu tiên ý nghĩa của kết quả địa lý và sự minh bạch của thông tin sản xuất.')]

main += [h('CHƯƠNG IV THIẾT KẾ VÀ XÂY DỰNG HỆ THỐNG', 1)]
main += part(935, 938) + part(967, 975)
main += rename(part(812, 822), {'3.5':'4.2'})
main += rename(part(822, 929), {'3.6':'4.3'})
main += [p('Một đơn hàng lưu giá và thông tin mặt hàng tại thời điểm người mua xác nhận. Vì vậy, khi người bán cập nhật giá sản phẩm về sau, đơn cũ vẫn thể hiện giá hai bên đã chấp nhận. Tương tự, việc người mua sửa địa chỉ trong sổ địa chỉ không tự làm thay đổi thông tin giao hàng đã lưu trong đơn. Những bản chụp dữ liệu này giúp đối chiếu giao dịch về sau.')]
main += table(['Nhóm dữ liệu','Nguồn quyết định và bất biến'], [
 ['Danh tính và hồ sơ','UID xác thực liên kết tài khoản và hồ sơ; quyền sở hữu không suy ra từ thông tin do máy khách tự khai.'],
 ['Sản phẩm và gian hàng','storeId tham chiếu gian hàng hiện hữu và ownerId phải khớp sellerId; giá và tồn kho được đọc lại khi xác nhận.'],
 ['Đơn và biên nhận','checkoutId và receiptPath liên kết kết quả xử lý; inventoryState phân biệt đang giữ và đã giải phóng tồn.'],
 ['Báo giá','currentVersion, phiên bản đề nghị và thời hạn cùng xác định đề nghị được phép chấp nhận.'],
 ['Hội thoại và thông báo','Thành viên đã xác minh kiểm soát quyền phòng; định danh sự kiện ngăn tạo lặp và giữ xác nhận đã đọc.']
 ], 'Các bất biến của mô hình dữ liệu nghiệp vụ')
main += rename(part(929, 934), {'3.7':'4.4'})
main += rename(part(975, 1034), {'4.2':'4.5'})
main += [h('4.6 Quản lý tài nguyên và vòng đời tương tác'),
 p('Bộ phát sử dụng một tập bộ điều khiển có giới hạn, ưu tiên video hiện tại và những vị trí lân cận. Khi người xem chuyển nhanh, tác vụ khởi tạo lỗi thời bị hủy; khi rời màn hình hoặc nội dung không còn đủ quyền, bộ điều khiển được tạm dừng hoặc giải phóng. Ảnh bìa cung cấp phản hồi thị giác trong thời gian chờ khung hình đầu tiên.'),
 p('Dữ liệu hồ sơ và hội thoại được theo dõi theo nhu cầu hiển thị. Những provider phục vụ dòng danh sách giải phóng listener khi không còn thành phần sử dụng. Truy vấn một lần được tách khỏi theo dõi liên tục; các ô chia sẻ quan sát trạng thái đã cung cấp thay vì tạo lại yêu cầu bất đồng bộ sau mỗi thay đổi chọn mục.'),
 p('Giao diện có thể phản hồi lạc quan đối với tương tác ngắn, nhưng vẫn duy trì trạng thái đang xử lý và khôi phục nếu ghi thất bại. Với giao dịch thương mại, phản hồi thành công phụ thuộc kết quả máy chủ. Bộ nhớ đệm và tải trước hỗ trợ trải nghiệm, đồng thời vẫn tuân thủ trạng thái công khai và quyền truy cập hiện hành.')]

main += [h('CHƯƠNG V THỰC NGHIỆM VÀ ĐÁNH GIÁ', 1), h('5.1 Thiết kế thực nghiệm')]
main += part(1036, 1039)
main += [h('5.2 Kết quả kiểm thử phần mềm'),h('5.2.1 Kiểm thử đơn vị và giao diện',3),
 p('Bộ kiểm thử Node.js/Express.js ghi nhận 28 ca đạt, 0 ca lỗi và 0 ca bỏ qua. Bảng sau phân nhóm theo nội dung được kiểm tra. Các phép thử dữ liệu cũ và lập phương án chuyển đổi đánh giá khả năng phát hiện quan hệ không phù hợp; các ca giao dịch kiểm tra cách tính số lượng, giá và trạng thái.')]
main += table(['Nhóm phép kiểm Node.js/Express.js','Số ca đạt / tổng ca','Kết quả được kiểm tra'],[
 ['Số lượng, tồn kho và trạng thái đơn','4/4','Chặn vượt tồn; xử lý biến thể; chuyển trạng thái đúng tác nhân; giữ mã yêu cầu ổn định.'],
 ['Đầu vào và lỗi dịch vụ AI','3/3','Kiểm tra loại và kích thước media, cấu hình dịch vụ, phản hồi có cấu trúc và tình huống lỗi.'],
 ['Xác thực HTTP và nguồn truy cập','4/4','Kiểm tra mã xác thực, tài khoản bị thu hồi quyền, giới hạn yêu cầu và danh sách nguồn Web được phép.'],
 ['Thu thập dữ liệu chỉ đọc','6/6','Khóa đúng dự án, loại môi trường mô phỏng khi đọc dữ liệu thật, ẩn dữ liệu nhạy cảm và kiểm tra lỗi đọc.'],
 ['Dữ liệu cũ và phương án chuyển đổi','11/11','Kiểm tra quan hệ gian hàng, phiên chat, kiểu dữ liệu, tính lặp an toàn và phục hồi dữ liệu đã ghi nhận.'],
 ['Tổng','28/28','0 ca lỗi; 0 ca bỏ qua.']
 ],'Kết quả bộ kiểm thử Node.js/Express.js theo nhóm')
main += [p('Ở mức giao diện Flutter, ca kiểm tra trang xác nhận mua hàng ghi nhận nút đặt hàng bị khóa khi chưa xác định phương thức giao, số lần gọi tạo đơn bằng 0 và hai dòng giỏ hàng được giữ nguyên. Phép kiểm vòng đời hồ sơ ghi 40 đăng ký theo dõi còn hoạt động trước điều chỉnh và 0 sau điều chỉnh, khi cùng đóng các dòng giao diện của 20 tài khoản. Hồ sơ chạy toàn bộ Flutter trước đó ghi 308 ca đạt và 6 ca bỏ qua; số liệu này thuộc lần chạy đã lưu riêng.'),
 h('5.2.2 Kết quả tích hợp cơ sở dữ liệu',3),
  p('Hồ sơ Firebase Emulator ghi nhận 20 kịch bản đạt. Các kịch bản sử dụng tài khoản và sản phẩm mô phỏng, phối hợp mã nghiệp vụ với cơ sở dữ liệu và quy tắc truy cập. Trong bộ thử này, phía dịch vụ dùng lớp chuyển tiếp Firebase SDK tương thích để mô phỏng quyền máy chủ; cấu hình Firebase Admin SDK của môi trường triển khai cần được kiểm tra riêng. Kết quả theo nhóm được trình bày dưới đây.')]
main += table(['Nhóm tích hợp trong Emulator','Số kịch bản đạt','Hành vi quan sát'],[
 ['Đặt hàng, báo giá và vận chuyển','5','Tính giá ở máy chủ, giữ tồn một lần, xác nhận/hủy, hoàn tồn, kiểm tra phiên bản báo giá và cấu hình giao hàng.'],
 ['Hội thoại cá nhân và nhóm','6','Xác minh thành viên, chặn quan hệ cũ chưa xác thực, chuyển phát, đọc và thu hồi quyền thành viên.'],
 ['Theo dõi, thích và bình luận','3','Ghi các quan hệ cùng số đếm và sự kiện; kiểm tra phản hồi và xóa mềm bình luận.'],
 ['Xác thực, vai trò và riêng tư','2','Kiểm tra tài khoản, vai trò, thao tác giả mạo và quyền truy cập dữ liệu cá nhân.'],
 ['Tải video và gắn sản phẩm','2','Lưu yêu cầu phân tích cùng video; xác minh sản phẩm và dữ liệu nguồn gốc tự khai.'],
 ['Xử lý lại sự kiện thông báo','1','Một sự kiện tạo một thông báo và giữ trạng thái đã đọc sau lần xử lý lại.'],
 ['Truy vấn dưới tải mô phỏng','1','100 yêu cầu tìm kiếm qua 20 phiên xác thực.'],
 ['Tổng','20','20 kịch bản đạt trong môi trường mô phỏng.']
 ],'Kết quả các nhóm kịch bản tích hợp cơ sở dữ liệu')
main += [p('Trong ca đặt hàng, sản phẩm mô phỏng có tồn 3 đơn vị và số lượng mua là 2. Hai yêu cầu đồng thời dùng cùng mã chỉ tạo 1 đơn; tồn còn 1 và tổng tiền bằng 20.000 đồng theo giá máy chủ. Khi hủy đơn rồi gửi lại cùng thao tác hủy, tồn trở về 3. Kết quả này minh họa việc giữ và hoàn đúng số lượng trước tình huống người dùng thao tác lặp.'),
 p('Trong ca báo giá, đề nghị hiện hành mang phiên bản 2. Yêu cầu chấp nhận phiên bản 1 bị từ chối; phiên bản 2 tạo đơn có tổng 20.000 đồng và thử lại trả cùng mã đơn. Với thông báo, hai tiến trình xử lý cùng một sự kiện chỉ tạo 1 bản ghi; trạng thái đã đọc được giữ sau khi đưa sự kiện vào hàng đợi lần nữa.'),
 h('5.2.3 Đo truy vấn và phạm vi kiểm thử xuyên suốt',3),
 p('Phép đo tìm kiếm sản phẩm gồm 5 đợt, mỗi đợt 20 phiên xác thực mô phỏng, tổng cộng 100 yêu cầu HTTP. Dữ liệu kiểm thử có một sản phẩm phù hợp. Hồ sơ ghi P50 = 68,48 ms, P95 = 101,77 ms và 0 lỗi. Đơn vị đo là thời gian phản hồi API trong Emulator; các giá trị này mô tả tải truy vấn đã thử.'),
 p('Hồ sơ phân hệ nhận diện ghi 17/17 ca ở nguyên mẫu HTTP Coordinator và SQLite WAL, cùng 10/10 kịch bản ở bản tích hợp Firebase. Các số lượng được giữ theo từng bộ thử. Việc đánh giá hành trình người mua–người bán–người nhận trên giao diện nhiều phiên còn cần một lượt kiểm thử xuyên suốt thống nhất, được đặt thành hướng phát triển ở mục 6.3.')]
main += rename(part(1197, 1257), {'4.3.5':'5.3'})
main += rename(part(1274,1328)+part(1329,1330), {'4.3.7':'5.4'})
main += [h('5.5 Đánh giá kết quả theo bài toán nông nghiệp'),
 p('Về tổ chức thông tin, mô hình video–tác giả–gian hàng–sản phẩm tạo một hành trình có thể diễn giải từ giới thiệu đến trao đổi. Người sản xuất trình bày quy trình bằng video; người xem có thể tìm lại nguồn chia sẻ và tiếp cận dữ liệu sản phẩm liên quan. Nhật ký mùa vụ và kho kỹ thuật bổ sung chiều sâu tri thức, phù hợp nhu cầu trao đổi kinh nghiệm canh tác.'),
 p('Về xử lý nghiệp vụ, kiến trúc tập trung quyết định giao dịch ở máy chủ và giữ dữ liệu chính tại Firebase. Biên nhận, phiên bản báo giá và trạng thái tồn kho cung cấp cơ sở diễn giải kết quả trước các tình huống gửi lại hoặc cập nhật đồng thời. Phân quyền theo UID, sở hữu và thành viên phản ánh sự khác biệt giữa thông tin công khai và dữ liệu cá nhân.'),
 p('Về nghiên cứu, Hybrid Union tăng khả năng tìm ứng viên so với một số tín hiệu đơn lẻ và đồng thời làm tăng khối lượng xem xét. Kết quả phù hợp mục tiêu cung cấp tín hiệu cho người kiểm duyệt. Những kết luận về niềm tin, hiệu quả quảng bá hoặc quyết định mua của người xem cần một thiết kế thực nghiệm người dùng riêng.'),
 h('5.6 Giới hạn nghiên cứu và khả năng khái quát'),
 p('Giới hạn phần mềm nằm ở độ bao phủ hành trình sử dụng và dữ liệu. Kết quả hiện có chủ yếu phản ánh các phép kiểm và phiên quan sát xác định. Dữ liệu cũ còn ảnh hưởng tính đầy đủ của quan hệ giữa các thực thể. Phần thực nghiệm người dùng trong đề cương chưa có bộ dữ liệu đủ để phân tích thời gian hoàn thành nhiệm vụ, mức hài lòng hoặc tác động tới tiêu thụ nông sản.'),
 p('Đối với nhận diện video, kho tham chiếu còn giới hạn; cảnh cùng chủ đề, đoạn chèn ngắn và biến đổi mạnh là những trường hợp cần lưu ý. Tính đầy đủ của nhãn, dự đoán từng cặp và hồ sơ hiệu chỉnh ngưỡng quyết định khả năng tái lập độc lập. Quyền sử dụng nguồn tham chiếu và chính sách hạn chế công khai cần được kiểm tra riêng; điểm tương đồng không xác lập quyền sở hữu pháp lý.'),
 p('Với phát video, hai phiên khác nhau về số thao tác, số sự kiện và cách chọn mẫu. Chênh lệch thời gian hoặc lưu lượng vì vậy chưa xác lập mức cải thiện từ một thực nghiệm đối chứng. Phiên ngắn cũng giới hạn đánh giá biến động bộ nhớ dài hạn. Giao thức đo tiếp theo được trình bày tại mục 6.3.1.')]
main += [h('CHƯƠNG VI KẾT LUẬN VÀ HƯỚNG PHÁT TRIỂN', 1)]
main += rename(part(1374, 1383) + part(1384, 1387), {'5.1':'6.1','5.2':'6.2','5.3':'6.3'})
main += [h('6.3.1 Thực nghiệm hiệu năng có đối chứng',3),p(changes[1328]),
 h('6.3.2 Hành trình xuyên suốt và đánh giá người dùng',3),
 p('Một lượt thử thống nhất sẽ theo dõi cùng sản phẩm và cùng mã nghiệp vụ qua các phía người mua, người bán và người nhận. Người mua tạo yêu cầu; người bán nhận, xác nhận và cập nhật trạng thái; người mua theo dõi kết quả. Ca chat ghi việc gửi, nhận và đọc ở hai phiên. Các lần thử giữ dữ liệu đầu vào và ghi kết quả máy chủ cùng giao diện để có thể đối chiếu khi lỗi xảy ra.'),
 p('Đánh giá với người dùng sẽ tuyển người tham gia tự nguyện thuộc nhóm người mua, nhà vườn và người tạo nội dung. Nhiệm vụ, thời gian hoàn thành và phản hồi được ghi có sự đồng ý và được ẩn thông tin cá nhân. Số người và kết quả chỉ được bổ sung sau khi thực sự thực hiện nghiên cứu.')]
main += part(1387,1390) + part(1394,1414) + part(1415,1416)
main += [h('PHỤ LỤC A. QUY ƯỚC VÀ QUY TẮC NGHIỆP VỤ', 1),
 p('Phụ lục làm rõ những quy ước sử dụng khi đọc mô hình hệ thống. UID là định danh tài khoản đã xác thực; quan hệ giữa tài liệu là tham chiếu logic cần kiểm tra. Trạng thái hiển thị nội dung, trạng thái kiểm duyệt và trạng thái giao dịch biểu diễn những khía cạnh khác nhau của đối tượng.'),
 p('Tính lũy đẳng được hiểu là xử lý lại cùng một yêu cầu hợp lệ không làm phát sinh hiệu ứng nghiệp vụ thứ hai. Biên nhận xử lý lưu kết quả tương ứng với định danh và nội dung yêu cầu; nó không được đồng nhất với hóa đơn tài chính hoặc chứng từ thanh toán.'),
 p('Ảnh chụp thông tin đơn hàng giữ ngữ cảnh tại thời điểm giao dịch, trong khi giá và thông tin sản phẩm hiện tại có thể thay đổi. Trạng thái giữ tồn và đã giải phóng giúp việc hủy hoặc hoàn trả không hoàn tồn nhiều lần. Trạng thái đã đọc là dữ liệu của người nhận, được bảo toàn khi xử lý lại sự kiện.'),
 h('PHỤ LỤC B. GIAO THỨC VÀ ĐƠN VỊ ĐÁNH GIÁ NGHIÊN CỨU', 1)]
main += table(['Phép đánh giá','Đơn vị và điều kiện'], [
 ['Nhận diện tập biến đổi','83 truy vấn × 100 nguồn = 8.300 cặp; Precision, Recall và F1-score dùng nhãn cặp.'],
 ['Open-Set','20 truy vấn × 100 nguồn = 2.000 cặp; tách tỷ lệ chấp nhận sai theo truy vấn và số cặp dương sai.'],
 ['Âm khó','76 cặp có hướng, được báo cáo riêng với tập biến đổi.']
 ], 'Quy ước đọc kết quả thực nghiệm')
main += [h('PHỤ LỤC C. KHAI BÁO PHẠM VI SỬ DỤNG CÔNG CỤ AI',1),
 p('Nhóm sử dụng ChatGPT và Codex cho các dạng hỗ trợ tóm tắt dưới đây. Nội dung mô tả phạm vi công việc, không phải bản sao nguyên văn đầy đủ của lịch sử hội thoại. Nhóm chịu trách nhiệm kiểm tra, lựa chọn và giải trình các phần đã sử dụng.')]
main += table(['Phạm vi hỗ trợ','Dạng yêu cầu đã sử dụng','Cách nhóm kiểm tra đầu ra'],[
 ['Phân tích và lập trình','Đối chiếu yêu cầu với mã nguồn; tham khảo cách xử lý dữ liệu và lỗi.','Đọc lại mã, kiểm tra điều kiện nghiệp vụ và thực hiện các ca thử có liên quan.'],
 ['Kiểm thử và chẩn đoán','Đọc thông báo lỗi, đề xuất tình huống đúng/sai quyền và thao tác lặp.','Giữ kết quả chạy thực tế và phân biệt loại phép kiểm.'],
 ['Biên tập báo cáo','Rà bố cục, thuật ngữ, dẫn chiếu và sự thống nhất với mã nguồn.','Đối chiếu đề cương, nguồn số liệu và đóng góp của thành viên.'],
 ['Dữ liệu nghiên cứu','Hỗ trợ cách trình bày và diễn giải các kết quả đã lưu.','Giữ dữ liệu gốc, kiểm tra số học và không dùng nội dung sinh tự động làm quan sát thực nghiệm.']
 ],'Phạm vi sử dụng công cụ AI và trách nhiệm kiểm tra')

main=revise(main,part,p,h,table,original_text,set_text)

# Number references by their actual first use in the revised body, not by the old list.
bibliography={int(re.match(r'^\[(\d+)\]',original_text(n))[1]):n for n in main
              if n.tagName=='w:p' and re.match(r'^\[(\d+)\]',original_text(n))}
first_citations=[]
for node in main:
    if any(node is ref for ref in bibliography.values()):continue
    for match in re.finditer(r'\[(\d+)\]',original_text(node)):
        old=int(match[1])
        if old not in first_citations:first_citations.append(old)
assert set(first_citations)==set(bibliography),'Missing or unused bibliography reference'
main=[n for n in main if not any(n is ref for ref in bibliography.values())]
reference_heading=next(i for i,n in enumerate(main) if n.tagName=='w:p' and original_text(n)=='TÀI LIỆU THAM KHẢO')
main[reference_heading+1:reference_heading+1]=[bibliography[k] for k in first_citations]
citation_map={old:new for new,old in enumerate(first_citations,1)}
for node in main:
    for par in ([node] if node.tagName == 'w:p' else node.getElementsByTagName('w:p')):
        if par.getElementsByTagName('w:drawing'):continue
        if par.getElementsByTagName('m:oMath'):
            for label in par.getElementsByTagName('w:t'):
                if label.firstChild and label.firstChild.data.strip() in ['(7)','(8)']:
                    label.firstChild.data={'(7)':'(4)','(8)':'(5)'}[label.firstChild.data.strip()]
            continue
        text=original_text(par)
        text=re.sub(r'\[(\d+)\]',lambda m:'['+str(citation_map[int(m[1])])+']',text)
        if text!=original_text(par):set_text(par,text)

# Rewrite stale internal cross-references only; original outline stays untouched.
refs = {'4.3.1':'5.1','4.3.2':'5.2','4.3.3':'3.4','4.3.4':'3.4.1','4.3.5':'5.3','4.3.7':'5.4','4.3.8':'5.5','5.2.2':'5.6','4.2':'4.5','4.3':'5.1'}
for node in main:
    for par in ([node] if node.tagName == 'w:p' else node.getElementsByTagName('w:p')):
        if par.getElementsByTagName('w:drawing') or par.getElementsByTagName('m:oMath'): continue
        styles = par.getElementsByTagName('w:pStyle')
        if styles and styles[0].getAttribute('w:val').startswith('Heading'): continue
        s = original_text(par)
        if 'mục ' in s:
            s = re.sub(r'(?<=mục )(\d+\.\d+(?:\.\d+)?)', lambda m: refs.get(m[0], m[0]), s)
        s = s.replace('(xem Phụ lục B)', '').replace('(xem Phụ lục C)', '')
        s = s.replace('và Phụ lục C', '').replace('và Phụ lục B', '')
        s = s.replace('ở Chương IV', 'ở Chương V').replace('tại Chương IV', 'tại Chương V')
        if s != original_text(par): set_text(par, s)

# Consistent Vietnamese terminology; preserve literal field names and publication titles.
translations=[
 (r'\bUse case\b','ca sử dụng'),(r'\bOpen-Set\b','truy vấn ngoài kho tham chiếu'),
 (r'\bHard-Negative\b','cặp âm khó'),(r'\bE2E\b','kiểm thử xuyên suốt'),
 (r'\blistener\b','đăng ký theo dõi'),(r'\bprovider\b','bộ cung cấp trạng thái'),
 (r'\bcheckout\b','xác nhận mua hàng'),(r'\bWorker\b','tiến trình xử lý nền'),
 (r'\bpipeline\b','quy trình xử lý'),(r'\bmetadata\b','siêu dữ liệu'),
 (r'\bcontroller\b','bộ điều khiển'),(r'\bFeed\b','bảng tin'),
 (r'\bfollow\b','theo dõi'),(r'\bPrecision\b','độ chính xác'),
 (r'\bRecall\b','độ phủ'),(r'\bCandidate\b','ứng viên'),
 (r'\bunfiltered ranking\b','xếp hạng trước áp ngưỡng'),
 (r'\bcold start\b','khởi động nguội'),(r'\bswipe frame\b','độ trễ chuyển video'),
 (r'\bsurface frame\b','sự kiện khung hình bề mặt'),(r'\bframe\b','khung hình'),
 (r'\bready\b','sẵn sàng phát'),(r'\binit\b','khởi tạo'),
 (r'\bActive ExoPlayer\b','bộ phát ExoPlayer hoạt động'),(r'\bRX cả phiên\b','dữ liệu nhận cả phiên'),
  (r'\bhợp đồng dữ liệu\b','cấu trúc và quy tắc dữ liệu'),
  (r'\bhợp đồng phân quyền\b','quy tắc phân quyền'),
  (r'\bđáp ứng hợp đồng\b','đáp ứng quy tắc dữ liệu'),
  (r'\bbất biến\b','quy tắc cần duy trì'),
 (r'\bđịnh danh yêu cầu\b','mã yêu cầu'),(r'\bđịnh danh tài khoản\b','mã tài khoản'),
 (r'\bđịnh danh người dùng\b','mã người dùng'),
 (r'\bbất biến nghiệp vụ\b','quy tắc nghiệp vụ cần duy trì'),
]
in_references=False
for node in main:
    if node.tagName=='w:p' and original_text(node)=='TÀI LIỆU THAM KHẢO':in_references=True;continue
    if node.tagName=='w:p' and original_text(node).startswith('PHỤ LỤC '):in_references=False
    if in_references:continue
    for par in ([node] if node.tagName=='w:p' else node.getElementsByTagName('w:p')):
        if par.getElementsByTagName('w:drawing') or par.getElementsByTagName('m:oMath'):continue
        text=original_text(par)
        for pattern,replacement in translations:
            text=re.sub(pattern,lambda m,r=replacement:r.upper() if m[0].isupper() else r[0].upper()+r[1:] if m[0][0].isupper() else r,text,flags=re.IGNORECASE)
        text=text.replace('mục 3.4 và 4.3.5','mục 3.4 và 5.3')
        if text!=original_text(par):set_text(par,text)

# Renumber only retained academic captions; preserve research table cells and equations.
caption_maps = {'Hình': {}, 'Bảng': {}}
counters = {'Hình': 0, 'Bảng': 0}
captions = []
for block in main:
    for node in ([block] if block.tagName == 'w:p' else block.getElementsByTagName('w:p')):
        s = original_text(node)
        match = re.match(r'^(Hình|Bảng) (\d+|\*)\.\s*(.*)', s)
        if match:
            kind, old, title = match.groups(); counters[kind] += 1
            if old != '*': caption_maps[kind][old] = str(counters[kind])
            new = f'{kind} {counters[kind]}. {title}'
            set_text(node, new); captions.append((kind, new, node))
        elif s.startswith('Biểu đồ '): captions.append(('Biểu đồ', s, node))
for node in main:
    for par in ([node] if node.tagName == 'w:p' else node.getElementsByTagName('w:p')):
        if par.getElementsByTagName('w:drawing') or par.getElementsByTagName('m:oMath'): continue
        if any(par is c[2] for c in captions): continue
        s = original_text(par)
        s = re.sub(r'\b(Hình|Bảng) (\d+)(?:[––-](\d+))?', lambda m:
                   m[1] + ' ' + caption_maps[m[1]].get(m[2], m[2]) +
                   ('–' + caption_maps[m[1]].get(m[3], m[3]) if m[3] else ''), s)
        if s != original_text(par): set_text(par, s)

# Lossless replacement of three obsolete system diagrams; research images stay identical.
def diagram(kind):
    im = Image.new('RGB', (1800, 1100), 'white'); g = ImageDraw.Draw(im)
    regular = ImageFont.truetype('C:/Windows/Fonts/arial.ttf', 30)
    bold = ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', 35)
    small = ImageFont.truetype('C:/Windows/Fonts/arial.ttf', 26)
    def box(xy, title, lines):
        x1,y1,x2,y2=xy;g.rounded_rectangle(xy,18,fill='#eff6f1',outline='#35664b',width=3)
        g.text(((x1+x2)/2,y1+22),title,font=bold,fill='#224d36',anchor='mt')
        for j,line in enumerate(lines):g.text(((x1+x2)/2,y1+75+j*39),line,font=regular,fill='#253342',anchor='mt')
    def arrow(points,label='',at=None):
        g.line(points,fill='#546777',width=4)
        import math
        a,b=points[-2:];ang=math.atan2(b[1]-a[1],b[0]-a[0]);s=17
        g.polygon([b,(b[0]-s*math.cos(ang-.45),b[1]-s*math.sin(ang-.45)),(b[0]-s*math.cos(ang+.45),b[1]-s*math.sin(ang+.45))],fill='#546777')
        if label and at:
            bb=g.textbbox(at,label,font=small);g.rectangle((bb[0]-5,bb[1]-3,bb[2]+5,bb[3]+3),fill='white');g.text(at,label,font=small,fill='#34495e')
    if kind=='architecture':
        box((70,35,780,205),'Ứng dụng Flutter',['Giao diện • trạng thái • dữ liệu'])
        box((1020,35,1730,205),'Website quản trị React',['Phiên tài khoản • vai trò • quản trị'])
        box((70,325,570,500),'Firebase Authentication',['Danh tính và mã xác thực'])
        box((690,300,1730,515),'Node.js / Express.js',['Kiểm quyền • đơn hàng • tồn kho','Phiên chat • sự kiện • API nghiệp vụ'])
        box((70,645,1730,815),'Cloud Firestore và Realtime Database',['SDK máy khách + Security Rules; máy chủ + kiểm tra nghiệp vụ'])
        box((70,920,600,1080),'Cloudinary',['Tệp nguồn và bản phát'])
        box((670,920,1200,1080),'Python nhận diện',['Yêu cầu • phiên bản • kết quả'])
        box((1270,920,1730,1080),'Xếp hạng bên ngoài',['Dịch vụ của nhóm khác','Tích hợp tùy chọn'])
        arrow([(425,205),(425,325)],'Xác thực',(440,250))
        arrow([(1375,205),(1375,300)],'ID token',(1390,235))
        arrow([(650,205),(650,250),(950,250),(950,300)],'API',(760,215))
        arrow([(1200,515),(1200,645)],'Admin SDK',(1220,565))
        arrow([(690,410),(570,410)])
        arrow([(70,130),(25,130),(25,730),(70,730)])
        g.text((80,590),'Đọc và tương tác trực tiếp trong phạm vi Rules',font=small,fill='#34495e')
        arrow([(70,170),(5,170),(5,1000),(70,1000)])
        g.text((80,865),'Tải tệp và phân phối media',font=small,fill='#34495e')
        arrow([(935,815),(935,920)])
        arrow([(780,150),(850,150),(850,275),(1780,275),(1780,1000),(1730,1000)],'API bên ngoài tùy chọn',(1020,245))
    elif kind=='data':
        box((660,25,1140,200),'users / profiles',['UID • vai trò • hồ sơ'])
        box((65,340,545,540),'stores',['storeId • ownerId'])
        box((660,340,1140,540),'videos',['videoId • authorId','Trạng thái và quyền xem'])
        box((1255,340,1735,540),'carts / addresses',['Giỏ: theo UID','Địa chỉ: chủ sở hữu'])
        box((65,780,545,1000),'products',['productId • storeId • sellerId','Giá • đơn vị • tồn kho'])
        box((660,780,1140,1000),'comments / likes',['videoId • tác nhân','Bình luận / quan hệ thích'])
        box((1255,780,1735,1000),'orders / quote_requests',['buyerId • sellerId','checkoutId • receiptPath'])
        arrow([(730,200),(305,340)],'1 : N',(420,245))
        arrow([(900,200),(900,340)],'1 : N',(920,265))
        arrow([(1070,200),(1495,340)],'Chủ dữ liệu',(1260,240))
        arrow([(305,540),(305,780)],'1 : N',(325,645))
        arrow([(900,540),(900,780)],'1 : N / 1 : 0..1',(920,650))
        arrow([(1495,540),(1495,780)],'Biên nhận xử lý',(1510,650))
        g.text((65,1060),'Quan hệ logic được nghiệp vụ xác minh; mặt hàng trong đơn lưu ảnh chụp thông tin giao dịch.',font=small,fill='#34495e')
    elif kind=='commerce':
        box((70,20,690,190),'users',['UID • địa chỉ mặc định'])
        box((1110,20,1730,190),'stores',['ownerId • cấu hình giao hàng'])
        box((70,300,690,510),'addresses',['Chủ tài khoản • thông tin nhận','Địa chỉ mặc định nhất quán'])
        box((1110,300,1730,510),'products',['storeId • sellerId • listedPrice','stock • variants • đơn vị tính'])
        box((70,670,690,870),'carts',['UID • các dòng đã chọn','productId • variantId • quantity'])
        box((1110,670,1730,900),'orders',['buyerId • sellerId • items','checkoutId • receiptPath','inventoryState • status'])
        box((750,350,1050,650),'Node.js',['Kiểm tra','Giao dịch','Giữ tồn kho'])
        box((650,945,1150,1090),'checkouts',['Định danh • kết quả xử lý'])
        arrow([(380,190),(380,300)],'Sở hữu',(395,230))
        arrow([(1420,190),(1420,300)],'storeId',(1435,230))
        arrow([(690,420),(750,420)])
        arrow([(1110,420),(1050,420)])
        arrow([(690,740),(735,740),(735,590),(750,590)])
        arrow([(1050,590),(1080,590),(1080,760),(1110,760)])
        arrow([(900,650),(900,945)],'Cùng giao dịch',(915,790))
        arrow([(1150,1015),(1420,1015),(1420,900)],'Tham chiếu kết quả',(1190,1035))
    else:
        box((500,35,1300,205),'React Admin',['Xác thực • hiển thị nghiệp vụ theo vai trò'])
        box((70,380,800,600),'API Node.js / Express.js',['Xác minh mã xác thực và tài khoản','Kiểm tra vai trò cho từng nghiệp vụ'])
        box((1000,380,1730,600),'Firebase SDK + Security Rules',['Kiểm quyền đọc và kiểm duyệt','Theo UID, sở hữu và trạng thái'])
        box((400,850,1400,1040),'Dữ liệu nghiệp vụ và nhật ký',['Không cấp quyền chỉ dựa vào giao diện'])
        arrow([(700,205),(450,380)],'Yêu cầu API',(390,255))
        arrow([(1100,205),(1350,380)],'Truy cập SDK',(1210,255))
        arrow([(450,600),(700,850)],'Admin SDK sau kiểm quyền',(230,730))
        arrow([(1350,600),(1100,850)],'Rules xác định quyền',(1230,730))
    buff=io.BytesIO();im.save(buff,'PNG',optimize=True);return buff.getvalue()
entries['word/media/image15.png']=diagram('architecture')
entries['word/media/image11.png']=diagram('data')
entries['word/media/image10.png']=diagram('admin')
entries['word/media/image13.png']=diagram('commerce')
# Match the replacement raster aspect ratios without stretching text.
for node in main:
    for drawing in node.getElementsByTagName('w:drawing'):
        blips=drawing.getElementsByTagName('a:blip')
        if not blips or blips[0].getAttribute('r:embed') not in ['rId27','rId28','rId30','rId32']:continue
        for size in list(drawing.getElementsByTagName('wp:extent'))+list(drawing.getElementsByTagName('a:ext')):
            if size.hasAttribute('cx'):size.setAttribute('cy',str(round(int(size.getAttribute('cx'))*1100/1800)))

# Front matter retains the exact original outline and contribution statement.
front=part(0,44)+part(65,270)
# Limit Word's regenerated TOC to the revised body, excluding the attached outline.
main[0].insertBefore(el('w:bookmarkStart',{'w:id':'900000','w:name':'vf_report_body'}),main[0].getElementsByTagName('w:r')[0])
last_par=main[-1] if main[-1].tagName=='w:p' else main[-1].getElementsByTagName('w:p')[-1]
last_par.appendChild(el('w:bookmarkEnd',{'w:id':'900000'}))
toc_title=p('MỤC LỤC','TOCHeading')
toc_title.getElementsByTagName('w:pPr')[0].appendChild(el('w:pageBreakBefore'))
toc=el('w:sdt');sdtpr=el('w:sdtPr');toc.appendChild(sdtpr);content=el('w:sdtContent');toc.appendChild(content)
begin=p();begin.removeChild(begin.lastChild)
run=el('w:r');run.appendChild(el('w:fldChar',{'w:fldCharType':'begin','w:dirty':'true'}));begin.appendChild(run)
run=el('w:r');instr=el('w:instrText',{'xml:space':'preserve'});instr.appendChild(doc.createTextNode(' TOC \\o "1-4" \\h \\z \\u \\b vf_report_body '));run.appendChild(instr);begin.appendChild(run)
run=el('w:r');run.appendChild(el('w:fldChar',{'w:fldCharType':'separate'}));begin.appendChild(run);content.appendChild(begin)
bookmark_id=max([int(n.getAttribute('w:id')) for n in doc.getElementsByTagName('w:bookmarkStart')] or [0])+1
for node in main:
    if node.tagName!='w:p':continue
    styles=node.getElementsByTagName('w:pStyle')
    if not styles or not styles[0].getAttribute('w:val').startswith('Heading'):continue
    level=styles[0].getAttribute('w:val')[-1];name=f'vf_academic_{bookmark_id}'
    node.appendChild(el('w:bookmarkStart',{'w:id':bookmark_id,'w:name':name}));node.appendChild(el('w:bookmarkEnd',{'w:id':bookmark_id}));bookmark_id+=1
    entry=p('', 'TOC'+level);entry.removeChild(entry.lastChild)
    link=el('w:hyperlink',{'w:anchor':name});link.appendChild(text_node(original_text(node)));entry.appendChild(link);content.appendChild(entry)
end=p();end.removeChild(end.lastChild);run=el('w:r');run.appendChild(el('w:fldChar',{'w:fldCharType':'end'}));end.appendChild(run);content.appendChild(end)
lists=[h('DANH MỤC HÌNH VÀ BIỂU ĐỒ',1)]
lists += [p(s,'TableofFigures') for kind,s,_ in captions if kind!='Bảng']
lists += [h('DANH MỤC BẢNG',1)] + [p(s,'TableofFigures') for kind,s,_ in captions if kind=='Bảng']
lists += part(445,484)
for block in lists:
    for row in list(block.getElementsByTagName('w:tr')):
        cells=row.getElementsByTagName('w:tc')
        if cells and original_text(cells[0]) in ['NDCG@K','MF','iDCF / CDR','Bản đối chiếu / hồ sơ']:
            row.parentNode.removeChild(row)
section=blocks[-1].cloneNode(True)
assert section.tagName=='w:sectPr'
for n in list(body.childNodes):body.removeChild(n)
for n in front+[toc_title,toc]+lists+main+[section]:body.appendChild(n)
for i,node in enumerate(doc.getElementsByTagName('wp:docPr'),1):node.setAttribute('id',str(i))
entries['word/document.xml']=doc.toxml(encoding='UTF-8',standalone=True)
settings=D.parseString(entries['word/settings.xml'])
updates=settings.getElementsByTagName('w:updateFields')
if updates:updates[0].setAttribute('w:val','true')
else:
    u=settings.createElement('w:updateFields');u.setAttribute('w:val','true');settings.documentElement.appendChild(u)
entries['word/settings.xml']=settings.toxml(encoding='UTF-8',standalone=True)
# The removed study's figure is not retained as an unused embedded asset.
del entries['word/media/image38.png']
relationships=D.parseString(entries['word/_rels/document.xml.rels'])
for relationship in list(relationships.documentElement.childNodes):
    if relationship.nodeType==relationship.ELEMENT_NODE and relationship.getAttribute('Target')=='media/image38.png':
        relationships.documentElement.removeChild(relationship)
entries['word/_rels/document.xml.rels']=relationships.toxml(encoding='UTF-8',standalone=True)
generated=io.BytesIO()
with zipfile.ZipFile(generated,'w',zipfile.ZIP_DEFLATED) as z:
    for name,data in entries.items():z.writestr(name,data)

# Verify the delivered document before reporting success.
with zipfile.ZipFile(io.BytesIO(generated.getvalue())) as z:
    assert z.testzip() is None
    after=D.parseString(z.read('word/document.xml'))
    for name in z.namelist():
        if name.endswith('.xml') or name.endswith('.rels'):D.parseString(z.read(name))
    for name,data in entries.items():
        if name.startswith('word/media/') and name not in ['word/media/image15.png','word/media/image11.png','word/media/image10.png','word/media/image13.png']:
            with zipfile.ZipFile(SOURCE) as orig:assert z.read(name)==orig.read(name)
after_body=after.getElementsByTagName('w:body')[0]
after_blocks=[n for n in after_body.childNodes if n.nodeType==n.ELEMENT_NODE]
outline_start=next(i for i,n in enumerate(after_blocks) if n.tagName=='w:p' and original_text(n)=='ĐỀ CƯƠNG THỰC HIỆN ĐỒ ÁN')
outline_end=next(i for i in range(outline_start+1,len(after_blocks)) if after_blocks[i].tagName=='w:p' and original_text(after_blocks[i])=='MỤC LỤC')
assert ''.join(n.toxml() for n in after_blocks[outline_start:outline_end])==outline_xml, 'Original outline changed'
after_table_xml=[n.toxml() for n in after_body.getElementsByTagName('w:tbl')]
assert all(values in [re.findall(r'\d+(?:[.,]\d+)*',original_text(t)) for t in after_body.getElementsByTagName('w:tbl')] for values in research_numbers), 'Research numerical values changed'
assert [n.toxml() for n in after.getElementsByTagName('m:oMath')]==math_xml, 'Equations changed'
all_table_numbers=[re.findall(r'\d+(?:[.,]\d+)*',original_text(n)) for n in after_body.getElementsByTagName('w:tbl')]
assert len(performance_numbers)==2 and all(v in all_table_numbers for v in performance_numbers),'Original performance values changed'
main_text='\n'.join(original_text(n) for n in main)
for phrase in ['TC12','TC13','F01–F','Zenflow','_requireBackend','Chưa làm (giải pháp thay thế)','nghiệm thu production','D:\\Study','Coat','iDCF','CDR','H30','NDCG','RecEngine']:
    assert phrase not in main_text, f'Internal text remains: {phrase}'
assert 'không tạo thành thực nghiệm đối chứng' in main_text
assert 'Nhóm đề xuất một lượt kiểm thử thống nhất' in main_text
assert all(status in main_text for status in ['Đã làm','Làm một phần','Chưa làm','Thay đổi phạm vi'])
assert 'Ngoài phạm vi đối chiếu' not in main_text
assert 'Như vậy, gợi ý nội dung hỗ trợ khám phá' not in main_text
assert 'Chúng tôi' not in '\n'.join(original_text(n) for n in front+main)
assert 'PHỤ LỤC E. TUYÊN BỐ' in main_text
assert 'TUYÊN BỐ SỬ DỤNG AI' not in '\n'.join(original_text(n) for n in front)
assert 'PHÂN CÔNG VÀ ĐÓNG GÓP' not in '\n'.join(original_text(n) for n in front)
assert main_text.index('PHỤ LỤC D.') < main_text.index('PHỤ LỤC E.') < main_text.index('PHỤ LỤC F.')
chapter_five=main_text[main_text.index('CHƯƠNG V'):main_text.index('CHƯƠNG VI')]
assert 'Bảng 19.' not in chapter_five and 'Bảng 20.' not in chapter_five
assert all(value in chapter_five for value in ['3.046,4 ms','2/76','13,91%','chưa xác minh','một sản phẩm'])
assert '308' not in main_text and 'HTTP Coordinator' not in main_text and 'SQLite WAL' not in main_text
headings=set()
for par in after_body.getElementsByTagName('w:p'):
    styles=par.getElementsByTagName('w:pStyle')
    if styles and styles[0].getAttribute('w:val') in ['Heading2','Heading3']:
        match=re.match(r'^(\d+\.\d+(?:\.\d+)?)\s',original_text(par))
        if match:headings.add(match[1])
assert all(ref in headings for ref in re.findall(r'mục (\d+\.\d+(?:\.\d+)?)',main_text)), 'Missing section reference'
bookmark_names={n.getAttribute('w:name') for n in after.getElementsByTagName('w:bookmarkStart')}
assert all(n.getAttribute('w:anchor') in bookmark_names for n in after.getElementsByTagName('w:hyperlink') if n.hasAttribute('w:anchor'))
relationship_targets={n.getAttribute('Id'):n.getAttribute('Target') for n in relationships.documentElement.childNodes if n.nodeType==n.ELEMENT_NODE}
assert all('word/'+relationship_targets[n.getAttribute('r:embed')] in entries for n in after.getElementsByTagName('a:blip')),'Missing figure asset'
reference_labels=[int(re.match(r'^\[(\d+)\]',original_text(n))[1]) for n in main if n.tagName=='w:p' and re.match(r'^\[(\d+)\]',original_text(n))]
assert reference_labels==list(range(1,24)), 'Bibliography numbering is not continuous'
actual_first_use=[]
for match in re.finditer(r'\[(\d+)\]',main_text.split('TÀI LIỆU THAM KHẢO')[0]):
    number=int(match[1])
    if number not in actual_first_use:actual_first_use.append(number)
assert actual_first_use==list(range(1,24)), 'Citations do not follow first appearance'
assert all(key in headings for key in ['1.5.1','1.5.2','1.5.3','1.5.4','1.6','3.2.1','3.2.2','6.3.1','6.3.2'])
chapter_one=main_text.split('CHƯƠNG II')[0]
assert chapter_one.rfind('1.6 Bố cục báo cáo')>chapter_one.rfind('1.5.4')
for name,sha in original_hashes.items():assert hashlib.sha256((ROOT/name).read_bytes()).hexdigest()==sha,'Original DOCX changed'
protected=json.loads((ROOT/'docs/report-evidence/protected-before.json').read_text(encoding='utf-8-sig'))
protected_changed=[name for name,sha in protected.items() if not (ROOT/name).is_file() or hashlib.sha256((ROOT/name).read_bytes()).hexdigest()!=sha]
assert not protected_changed,'Protected research/reference source changed'
benchmark=json.loads((ROOT/'services/video-fingerprint/WORKER_BENCHMARK_RESULTS.json').read_text())
hybrid=benchmark['worker_metrics_stress_8300_pairs']['hybrid_post_topk']
assert [hybrid[k] for k in ['TP','FP','FN','TN']]==[74,9,25,8192]
assert [round(hybrid[k]*100,2) for k in ['precision','recall','f1']]==[89.16,74.75,81.32]
OUTPUT.write_bytes(generated.getvalue())
check={'source':SOURCE.name,'output':OUTPUT.name,'originalsUnchanged':True,'outlineObjectivesAndPlanPreserved':True,'outlineCopyEditedOnly':True,'recommendationResearchExcludedByUser':True,'externalRecommendationIntegrationAttributed':True,'researchTablesNumericallyVerified':len(research_tables),'equationsUnchanged':len(math_xml)-1,'equationsRetypesetSameMeaning':1,'performanceNumericalCellsUnchanged':True,'performanceInterpretation':'DESCRIPTIVE_NON_COMPARABLE_SESSIONS','fullApplicationE2EClaimed':False,'crossReferencesVerified':True,'bibliographyEntries':len(reference_labels),'mediaCount':len([n for n in entries if n.startswith('word/media/')]),'academicDiagramsUpdated':4,'chapters':6,'tables':counters['Bảng'],'figures':counters['Hình'],'protectedFilesChecked':len(protected),'protectedSourceChanges':protected_changed,'researchMetricsVerifiedAgainstArtifacts':True,'wordPaginationRendered':False,'originalHashes':original_hashes}
(INTERNAL/'document-integrity.json').write_text(json.dumps(check,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
(ROOT/'.tooling/report-review/academic-text.txt').write_text(main_text,encoding='utf8')
print(json.dumps(check,ensure_ascii=False))
