"""Evidence-bounded editorial changes; never executes or modifies research code."""

PARAGRAPH_EDITS = {
 71: 'ViFarm được xây dựng nhằm hỗ trợ giới thiệu sản phẩm nông nghiệp qua video ngắn, liên kết nội dung với người sản xuất, gian hàng và trao đổi mua bán. Hệ thống sử dụng Flutter, React, Node.js/Express.js, Firebase và Cloudinary. Nhận diện nội dung đăng lại là một thành phần hỗ trợ quản lý nguồn video: cảnh quay canh tác hoặc thu hoạch bị gắn sang người bán khác có thể làm sai mối liên hệ giữa nội dung và sản phẩm. Vì vậy, báo cáo xem đối sánh video là biện pháp hỗ trợ tính nhất quán của thông tin quảng bá.',
 72: 'Kết quả xây dựng gồm mô hình nghiệp vụ, dữ liệu và các luồng liên kết video–tác giả–sản phẩm. Kiểm thử phần mềm được phân theo logic nghiệp vụ, giao diện, công cụ dữ liệu và tích hợp mô phỏng. Với nhận diện, Hybrid Union ghi nhận độ chính xác 89,16%, độ phủ 74,75% và điểm F1 81,32% trên 8.300 cặp của tập biến đổi. Trên tập âm khó được đánh giá riêng, phương pháp nhận nhầm 2/76 cặp. Tập ngoài kho gồm 20 truy vấn không ghi nhận trường hợp chấp nhận sai. Các kết quả này thuộc bộ dữ liệu nhỏ có 100 video tham chiếu; tính độc lập giữa dữ liệu chọn ngưỡng và dữ liệu đánh giá chưa được xác minh.',
 73: 'Bản phát của 17 tài sản có tổng dung lượng giảm 82,56% so với tệp nguồn. Kết quả này phản ánh dung lượng tài sản, chưa xác lập mức tăng tốc trên thiết bị thật. Đề tài hiện cung cấp một thiết kế và bản hiện thực phục vụ quảng bá nông sản; hiệu quả quảng bá, tỷ lệ chuyển sang tìm hiểu sản phẩm, thời gian hoàn thành nhiệm vụ và mức hài lòng chưa được đo với người dùng. Gemini, chiến dịch địa phương và các hành trình nhiều tác nhân mới được thực hiện một phần; gợi ý của nhóm khác chỉ còn ở phạm vi tích hợp tùy chọn.',
 528: 'Bài toán đặt ra yêu cầu kết nối nội dung mô tả sản xuất, danh tính người cung cấp và dữ liệu sản phẩm. Chẳng hạn, một video giới thiệu vườn dâu chỉ tạo được đường dẫn thông tin hữu ích khi người xem tìm đến đúng người đăng và sản phẩm liên quan. Nếu đoạn video bị đăng lại rồi gắn với gian hàng khác, mối liên hệ đó có thể bị sai lệch. Đối sánh nội dung giúp phát hiện trường hợp cần xem xét; hồ sơ tác giả, chứng cứ nguồn và quyết định của người kiểm duyệt vẫn cần thiết để xử lý. Đây là lý do tích hợp nhận diện video vào nền tảng quảng bá, thay vì coi điểm nhận diện là chỉ số đo hiệu quả quảng bá.',
 531: 'Mục tiêu tổng quát là xây dựng nền tảng hỗ trợ quảng bá nông sản bằng cách nối video giới thiệu với hồ sơ người sản xuất, thông tin sản phẩm và kênh trao đổi. Trong mục tiêu đó, quản lý nội dung đăng lại hỗ trợ duy trì đúng nguồn thông tin và hạn chế việc dùng lại hình ảnh gây nhầm lẫn giữa các gian hàng. Báo cáo đánh giá thiết kế, một số hành vi phần mềm và khả năng đối sánh video; tác động quảng bá tới người xem và hoạt động kinh doanh chưa được đo.',
 555: 'Đánh giá phần mềm tách kiểm thử nghiệp vụ, giao diện, công cụ dữ liệu và tích hợp cơ sở dữ liệu. Đánh giá nhận diện sử dụng nhãn từng cặp video, ghi rõ kho tham chiếu và tập truy vấn. Việc chọn ngưỡng cần được phân biệt với bước đánh giá; khi chưa xác minh được hai tập độc lập, số đo được diễn giải trong phạm vi dữ liệu đã dùng.',
 652: 'Độ trễ khung hình đầu và độ trễ chuyển video cần ghi rõ mốc thao tác và sự kiện hiển thị tương ứng. PSS (Proportional Set Size) là lượng bộ nhớ được quy cho tiến trình sau khi phân bổ phần dùng chung; lưu lượng theo mã ứng dụng phản ánh dữ liệu mạng của cả phiên.',
 666: 'Mã tài khoản xác thực hợp lệ; hồ sơ và quyền phù hợp',
 670: 'Kiểm duyệt viên và quản trị viên',
 671: 'Xem xét nội dung, khiếu nại và quản trị theo vai trò',
 672: 'Giới hạn theo quyền được cấp ở máy chủ và quy tắc dữ liệu',
 673: 'Dịch vụ bên ngoài',
 674: 'Cung cấp xác thực, tài nguyên video hoặc dữ liệu thời tiết',
 675: 'Là hệ thống hỗ trợ; tiến trình nội bộ không được mô hình hóa như tác nhân con người',
 692: '1. Chọn tệp. 2. Tải lên và hiển thị tiến trình. 3. Nhận đường dẫn tệp nguồn, bản phát và ảnh bìa. 4. Lưu video ở trạng thái chờ xử lý để phân tích và kiểm duyệt trước khi công khai.',
 746: 'Năm chỉ tiêu sau được giữ làm mục tiêu thiết kế và đối chiếu với kết quả ở Chương V. Trường hợp mới có phép đo ở API hoặc môi trường mô phỏng được ghi đúng mức, thay vì quy đổi thành kết quả giao diện hoặc thiết bị thật.',
 768: 'Mỗi người dùng quản lý địa chỉ của mình. Đơn được xác nhận sau khi máy chủ kiểm tra giao dịch. Với video, kết quả đối sánh tạo ứng viên để người có thẩm quyền xem xét. Mã nguồn có nhánh hạn chế công khai cho tệp trùng byte với nguồn bảo vệ đủ điều kiện; nhánh này giữ lại video để xử lý, không phải thao tác xóa tệp. Kiểm tra phát hiện trùng byte và kiểm tra chính sách hạn chế là hai phép kiểm riêng.',
 1164: 'Quy trình đọc tệp theo khối để tính mã băm, đồng thời lấy mẫu một khung hình mỗi giây để trích xuất mã băm cảm nhận và đặc trưng DINOv2. Căn chỉnh thời gian thử bảy mức tốc độ, yêu cầu ít nhất ba vị trí hợp lệ và độ phủ 80%. Ánh xạ thời gian affine gồm thay đổi tỷ lệ thời gian và độ lệch điểm bắt đầu, nhằm đối chiếu video có tốc độ hoặc đoạn mở đầu khác nhau.',
 1165: 'Mỗi phương pháp giữ tối đa năm ứng viên đạt ngưỡng. Kết quả được gộp theo video nguồn và phiên bản tệp, tối đa 15 ứng viên, ưu tiên trùng byte rồi đến DINOv2 và pHash. Hai tín hiệu thị giác được xét độc lập để giữ những trường hợp một phương pháp có thể bỏ sót.',
 1192: 'Tiến trình xử lý nền nhận yêu cầu phân tích, kiểm tra quyền xử lý tạm thời và phiên bản tệp trước khi lưu kết quả. Kho tham chiếu gồm bộ video cố định và những nguồn được bảo vệ đã được bổ sung. Khi một nguồn bị thu hồi hoặc thay phiên bản, kết quả cũ cần được đánh giá lại. Luồng xử lý kết nối cơ sở dữ liệu, chương trình phân tích và người kiểm duyệt.',
 1193: 'Nhánh tự động hạn chế công khai chỉ được thiết kế cho tệp trùng byte với nguồn bảo vệ đủ điều kiện, gồm xác minh quyền và cho phép tạm giữ. Các ứng viên pHash hoặc DINOv2 chuyển đến kiểm duyệt viên. Hồ sơ hiện có minh họa phát hiện bản sao byte; chưa đủ bằng chứng để xác nhận toàn bộ nhánh chính sách trên bản triển khai Firebase hiện hành. Vì vậy, báo cáo không kết luận cơ chế tự động hạn chế đã được kiểm chứng đầy đủ.',
 1198: 'Kho tham chiếu gồm 100 video, trong đó 50 video nông nghiệp và 50 video ngoài nông nghiệp. Có 83 truy vấn biến đổi đối chiếu với kho này, tạo 8.300 cặp; 20 truy vấn ngoài kho tạo 2.000 cặp khác. Bộ 76 cặp âm khó được đánh giá riêng. Các truy vấn dùng chung video tham chiếu nên số cặp lớn hơn số video độc lập; độ chính xác 89,16% bên dưới chỉ áp dụng cho tập biến đổi, chưa bao gồm tập âm khó hoặc tập ngoài kho.',
 1275: 'Để giảm dung lượng tài nguyên phân phối, nhóm tạo bản phát H.264 độ phân giải 720p, bitrate 1.500 kbps và ảnh bìa riêng, đồng thời giữ tệp nguồn cho đối sánh. Tổng dung lượng của 17 tài sản giảm từ 521,685 MB xuống 90,994 MB, tương ứng 82,56% (khoảng 5,73 lần). Đây là kết quả về dung lượng của tập tài sản đã đo; thời gian phát thực tế còn phụ thuộc mạng, bộ nhớ đệm và thiết bị.',
 1328: 'Nhóm đề xuất một thực nghiệm tiếp theo với cùng thiết bị thật, chế độ Profile hoặc Release, mạng, tập và thứ tự video, bộ nhớ đệm và số thao tác dự kiến. Các vị trí nội dung xen kẽ cần được cố định trước khi đo. Hai phiên dùng cùng mốc bắt đầu, kết thúc và cách tính; báo cáo tổng số lần thử, số phát thành công, lỗi và quá thời gian. Cần đủ mẫu lặp để ước lượng các phân vị và theo dõi bộ nhớ trong thời gian dài.',
 1375: 'Đề tài đã xây dựng mô hình và bản hiện thực ViFarm để liên kết video giới thiệu nông sản với tác giả, gian hàng, sản phẩm và kênh trao đổi. Điểm mở rộng so với nền tảng mã nguồn kế thừa là tổ chức nghiệp vụ nông nghiệp, nhật ký mùa vụ, khám phá địa phương, luồng giao dịch qua máy chủ và tích hợp đối sánh nội dung. Các thành phần này thể hiện phạm vi công việc của đồ án; chưa có thực nghiệm so sánh để kết luận tốt hơn nền tảng gốc.',
 1376: 'Các phép kiểm đã lưu xác nhận một số hành vi nghiệp vụ và trạng thái dữ liệu trong điều kiện mô phỏng. Đối chiếu năm chỉ tiêu phi chức năng cho thấy chưa đủ cơ sở xác nhận toàn bộ đạt: phiên Profile A có độ trễ chuyển video P95 3.046,4 ms, lớn hơn mốc 3 giây; bài thử 20 phiên chỉ kiểm tra API trên dữ liệu nhỏ; các mục tiêu giao diện, ổn định và tỷ lệ từ chối trái quyền còn thiếu phép đo đầy đủ.',
 1377: 'Hybrid Union ghi nhận điểm F1 81,32% trên 8.300 cặp biến đổi, đồng thời nhận nhầm 2/76 cặp âm khó ở bộ đánh giá riêng. Tính độc lập của dữ liệu hiệu chỉnh ngưỡng chưa được xác minh, nên kết quả được giới hạn ở bộ dữ liệu đã dùng. Dung lượng 17 tài sản giảm 82,56% sau tạo bản phát. Những kết quả kỹ thuật này chưa đo được hiệu quả quảng bá, mức hài lòng hay tác động tới tiêu thụ nông sản.',
 1378: '6.2 Kết quả xây dựng và phạm vi đóng góp',
 1379: '6.2.1 Phần mở rộng của hệ thống',
 1380: 'Nhóm tổ chức lại ứng dụng theo hành trình khám phá video–xem sản phẩm–trao đổi–giao dịch; bổ sung các ràng buộc giá, tồn kho, báo giá và quyền thành viên. Về nhận diện, nhóm tích hợp các phương pháp công khai và đánh giá cách hợp tập ứng viên trên bộ dữ liệu đã xác định. Đây là đóng góp thiết kế, hiện thực và thực nghiệm trong phạm vi đồ án, không phải đề xuất mô hình học sâu mới hay bằng chứng vượt trội so với các hệ thống thương mại.',
 1381: '6.2.2 Khả năng ứng dụng và câu hỏi còn mở',
 1382: 'ViFarm cung cấp đường dẫn từ nội dung mô tả sản xuất tới thông tin người bán và sản phẩm, cùng tiện ích lưu tri thức canh tác. Đối sánh video bổ sung tín hiệu cho việc xem xét nguồn nội dung. Để xác định khả năng quảng bá có chuyển thành lợi ích thực tế hay không, cần quan sát tỷ lệ mở sản phẩm từ video, liên hệ người bán và hoàn thành nhiệm vụ, kết hợp phản hồi của người mua và nhà vườn. Báo cáo hiện chưa có dữ liệu người dùng cho những chỉ số này.',
}


def revise(main, part, p, h, table, text, set_text):
    def locate(prefix):
        return next(i for i,n in enumerate(main) if n.tagName=='w:p' and text(n).startswith(prefix))

    def replace_section(start,end,nodes):
        a,b=locate(start),locate(end)
        main[a:b]=nodes

    # Replace the three-column objective table while keeping its original caption number.
    i=locate('Bảng 8. Chỉ tiêu')
    main[i:i+2]=table(['Tiêu chí','Mục tiêu thiết kế','Kết quả đối chiếu','Đạt?'],[
      ['Tìm kiếm','Trạng thái tải trong 1 giây; P95 kết quả trên giao diện ≤3 giây.','API Emulator: P95 101,77 ms với một sản phẩm khớp. Chưa đo từ thao tác đến kết quả trên giao diện.','Chưa xác nhận'],
      ['Phát video','P95 khung hình đầu khi chuyển video có tải trước ≤3 giây.','Phiên Profile A: P95 độ trễ chuyển video 3.046,4 ms >3.000 ms; phiên B 8 lần sẵn sàng phát. Mốc sự kiện và cỡ mẫu chưa đồng nhất.','Không đạt mốc 3 giây ở số đo A; chưa xác nhận toàn chỉ tiêu'],
      ['Ổn định','30 lượt vuốt liên tiếp không dừng ứng dụng bất thường.','Có phiên ghi 30 thao tác nhưng thiếu nhật ký xác nhận đầy đủ 30 lần phát và tình trạng tiến trình.','Chưa xác nhận'],
      ['Phân quyền','Từ chối 100% ca trái quyền trong bộ thử được xác định.','Có các ca sai quyền trong Emulator; chưa tổng hợp riêng mẫu số toàn bộ yêu cầu trái quyền.','Chưa xác nhận tỷ lệ 100%'],
      ['Tải đồng thời','Thử 20 phiên đồng thời trên dữ liệu mẫu.','Một kịch bản tìm kiếm API: 5 đợt ×20 phiên, 100 yêu cầu, 0 lỗi, dữ liệu rất nhỏ.','Đạt ở bài thử API nhỏ; chưa xác nhận tải thực tế'],
    ],'Chỉ tiêu phi chức năng và kết quả đối chiếu')
    # Existing cross-references still address the original number before final renumbering.
    set_text(main[i],text(main[i]).replace('Bảng *.','Bảng 8.'))

    # Complete the use-case table with agricultural and moderation activities.
    i=locate('Bảng 6. Đặc tả')
    old=main[i+1]
    extra=table(['Ca sử dụng / tác nhân','Điều kiện','Luồng chính và kết quả'],[
      ['Tìm kiếm / người xem','Nội dung được phép hiển thị; có từ khóa.','Chuẩn hóa từ khóa, đọc tập có giới hạn, lọc và hiển thị kết quả; mở đúng hồ sơ, video hoặc sản phẩm.'],
      ['Nhật ký mùa vụ / người sản xuất','Đăng nhập và sở hữu nhật ký.','Tạo vụ, ghi hoạt động canh tác, cập nhật thông tin và chọn phạm vi chia sẻ.'],
      ['Thời tiết và quanh đây / người dùng','Có vị trí được người dùng cho phép hoặc lựa chọn.','Lấy dự báo theo vị trí; lọc gian hàng có tọa độ hợp lệ trong bán kính đã chọn.'],
      ['Kiểm duyệt / kiểm duyệt viên','Có vai trò và nội dung thuộc phạm vi xử lý.','Xem video, nguồn đối chiếu và lịch sử; quyết định trạng thái, lưu nhật ký theo quyền.'],
      ['Khiếu nại / tác giả và kiểm duyệt viên','Tác giả liên quan đến video; người xử lý có thẩm quyền.','Tác giả gửi giải trình; người xử lý đối chiếu và ra quyết định có ghi nhận.'],
    ],'')[1]
    for row in list(extra.getElementsByTagName('w:tr'))[1:]:old.appendChild(row)

    # Methods: show rounded thresholds in the body; retain exact locked values later.
    i=locate('Bảng 15. Cấu hình')
    config_detail=main[i:i+2]
    main[i:i+2]=table(['Thành phần','Ngưỡng hoặc điều kiện','Vai trò'],[
      ['Trùng byte SHA-256','1,0000','So sánh tệp nguyên bản.'],
      ['pHash','≈0,6825','Đối sánh thị giác sau căn chỉnh.'],
      ['DINOv2','≈0,7463','Đối sánh đặc trưng sau căn chỉnh.'],
      ['Thời gian và ứng viên','1 khung hình/giây; ≥3 vị trí; ≥80% độ phủ; tối đa 5 ứng viên mỗi nhánh.','Hợp tối đa 15 ứng viên.'],
    ],'Cấu hình nhận diện và vai trò các thành phần')
    set_text(main[i],text(main[i]).replace('Bảng *.','Bảng 15.'))
    main[i+2:i+2]=[p('Các ngưỡng được kế thừa từ cấu hình nghiên cứu đã khóa; giá trị đầy đủ nằm ở Phụ lục E. Hồ sơ hiện có xác nhận không điều chỉnh ngưỡng ở bước minh họa và tính lại kết quả. Tuy nhiên, chưa tìm được tập hiệu chỉnh, tiêu chí chọn ngưỡng và đối chiếu nguồn video giữa tập hiệu chỉnh với 83 truy vấn đánh giá. Vì vậy, báo cáo chưa xác minh được việc tách tập độc lập và không diễn giải F1 hiện có như ước lượng chất lượng trên dữ liệu mới.')]

    # Describe a small API exercise as such; remove unexplained historical prototypes.
    replace_section('5.2.3 ','5.3 ',[
      h('5.2.3 Phép thử truy vấn API trên dữ liệu nhỏ',3),
      p('Phép thử tìm kiếm sản phẩm sử dụng Firebase Emulator, 5 đợt với 20 phiên xác thực đồng thời mỗi đợt, tổng 100 yêu cầu HTTP. Bộ dữ liệu chỉ có một sản phẩm phù hợp; P50 là 68,48 ms, P95 là 101,77 ms và không ghi nhận lỗi. Kết quả cho thấy API đáp ứng được bài thử nhỏ đã thực hiện, chưa phản ánh dữ liệu hoặc tải của ứng dụng thực tế.'),
      p('Luồng tìm kiếm ở ứng dụng đọc một cửa sổ tài liệu rồi lọc chuỗi con. Số tài liệu phải đọc, số cửa sổ cần duyệt và độ phủ kết quả có thể thay đổi theo kích thước dữ liệu. Vì vậy, phép thử hiện tại chưa đánh giá chi phí khi mở rộng kho video/sản phẩm, cũng chưa đo thời gian từ nhập từ khóa đến kết quả trên giao diện. Đối chiếu năm chỉ tiêu thiết kế được ghi tại Bảng 8.'),
    ])
    # Do not frame byte equality as a failed perceptual matching algorithm.
    i=locate('Bảng 16. Kết quả')
    complete_detection=main[i:i+2]
    main[i:i+2]=table(['Phương pháp thị giác / hợp tập','Độ chính xác','Độ phủ','Điểm F1'],[
      ['pHash','86,15%','56,57%','68,29%'],
      ['DINOv2','100,00%','63,64%','77,78%'],
      ['Hybrid Union','89,16%','74,75%','81,32%'],
    ],'Kết quả trên 8.300 cặp biến đổi theo nhãn từng cặp')
    set_text(main[i],text(main[i]).replace('Bảng *.','Bảng 16.'))
    # The chart includes the byte-only baseline, so retain it with the full raw table.
    j=next(i for i,n in enumerate(main) if n.tagName=='w:p' and text(n).startswith('Biểu đồ 1.'))
    chart_start=j-1 if main[j-1].getElementsByTagName('w:drawing') else j
    research_chart=main[chart_start:j+1];del main[chart_start:j+1]
    j=next(i for i,n in enumerate(main) if n.tagName=='w:p' and text(n).startswith('SHA-256 phù hợp'))
    main[j:j+1]=[
      p('SHA-256 kiểm tra tệp nguyên bản, còn tập 83 truy vấn ở trên gồm các biến đổi làm thay đổi byte. Vì thế, nhánh trùng byte được tách khỏi bảng so sánh phương pháp thị giác. Bảng kết quả đầy đủ của hồ sơ gốc được giữ tại Phụ lục E.'),
      h('5.3.1 Minh họa trùng byte và giới hạn kiểm tra chính sách',3),
      p('Hồ sơ minh họa có một ca sao chép nguyên tệp: điểm trùng byte với nguồn bằng 1,0, nhánh trùng byte xuất hiện trong kết quả và trạng thái chuyển sang chờ người kiểm duyệt. Ca này kiểm tra phát hiện bản sao tệp; không phải một bộ đo độ chính xác trên nhiều bản sao và cũng không kiểm tra đầy đủ các điều kiện tự động hạn chế công khai.'),
      p('Để xác nhận nhánh tự động hạn chế, cần kiểm tra riêng các tổ hợp quyền nguồn đã/chưa xác minh, có/không cho phép tạm giữ, thay phiên bản, thu hồi bảo vệ và khiếu nại. Chưa có kết quả đầy đủ cho chính sách đó trong hồ sơ của bản triển khai hiện hành. Báo cáo vì vậy chỉ ghi nhận ca minh họa phát hiện trùng byte.'),
      h('5.3.2 Kết quả ngoài kho và cặp âm khó',3),
    ]
    # Qualified inference, without merging overlapping evaluation sets.
    j=locate('Khả năng tổng quát hóa')
    main[j:j+1]=[p('Hybrid Union nhận nhầm 2 trong 76 cặp âm khó có hướng; các cặp này không nằm trong mẫu số tính độ chính xác 89,16% của tập biến đổi. Bộ ngoài kho có 0/20 truy vấn bị chấp nhận sai, tương ứng 0/2.000 cặp dương sai đã quan sát. Hai nghìn cặp dùng chung 20 truy vấn và kho tham chiếu, nên không được coi là 2.000 phép thử độc lập. Nếu giả định 20 truy vấn độc lập cùng phân phối, cận trên nhị thức chính xác một phía 95% cho tỷ lệ chấp nhận sai là 1−0,05^(1/20) ≈13,91%. Đây là giới hạn suy luận theo giả định, không phải tỷ lệ lỗi đo được của toàn hệ thống.')]

    # Keep the asset-size finding; relocate non-comparable playback measurements.
    a,b=locate('5.4 '),locate('5.5 ')
    playback=main[a:b]
    main[a:b]=[h('5.4 Dung lượng bản phát và phạm vi đo trải nghiệm'),playback[1],
      p('Ứng dụng có các cơ chế giới hạn bộ điều khiển, tải trước và giải phóng tài nguyên. Những cơ chế này được trình bày như lựa chọn thiết kế; mức tăng tốc do từng cơ chế chưa được xác lập bằng một thực nghiệm đối chứng. Hai phiên quan sát trên LDPlayer Android 14 x86_64 dùng chế độ Debug và Profile được chuyển đến Phụ lục D để tham khảo.'),
      p('Phiên Profile A ghi P95 độ trễ chuyển video 3.046,4 ms, vượt mốc 3.000 ms của mục tiêu thiết kế. Các phiên có 8–15 sự kiện phát, khác số thao tác và khác loại sự kiện; với số mẫu ít, P95 phụ thuộc mạnh vào những quan sát lớn nhất. Số đo này chưa đủ để xác nhận tốc độ trên thiết bị thật hoặc mức cải thiện giữa hai bản. Kết quả đối chiếu chỉ tiêu được ghi tại Bảng 8.')]
    # More precise conclusions rather than software-completion assertions.
    for node in main:
        if node.tagName!='w:p':continue
        s=text(node)
        if s.startswith('Ở mức giao diện Flutter,'):
            set_text(node,'Ở mức giao diện Flutter, ca kiểm tra trang xác nhận mua hàng ghi nhận nút đặt hàng bị khóa khi chưa xác định phương thức giao, số lần gọi tạo đơn bằng 0 và hai dòng giỏ được giữ nguyên. Phép kiểm vòng đời hồ sơ ghi 40 đăng ký theo dõi còn hoạt động trước điều chỉnh và 0 sau điều chỉnh khi đóng các dòng của 20 tài khoản. Hai phép kiểm này đánh giá hành vi cụ thể; báo cáo không sử dụng tổng ca Flutter từ những lần chạy khác làm thước đo hoàn thiện ứng dụng.')
        elif s.startswith('Bộ kiểm thử Node.js/Express.js ghi nhận'):
            set_text(node,'Bộ kiểm thử Node.js/Express.js có 28 ca đạt. Trong đó, 4 ca thuộc logic đơn hàng/tồn kho; 3 ca kiểm tra đầu vào dịch vụ AI; 4 ca kiểm tra HTTP và nguồn truy cập; 17 ca còn lại thuộc công cụ đọc dữ liệu và chuyển đổi dữ liệu cũ. Số tổng hợp mô tả thành phần của bộ thử, không phải 28 chức năng người dùng đã hoạt động xuyên suốt.')
        elif s.startswith('Về nghiên cứu, Hybrid Union tăng'):
            set_text(node,'Đối sánh video hỗ trợ phát hiện nội dung có thể bị dùng lại giữa các tài khoản, giúp người kiểm duyệt kiểm tra mối liên hệ với tác giả và sản phẩm. Kết quả mới đánh giá khả năng phát hiện cặp tương đồng, chưa đo việc giảm mạo nhận nguồn, tăng niềm tin hoặc cải thiện quảng bá. Những kết quả kinh doanh và trải nghiệm cần được thu thập trực tiếp với người dùng.')
        elif s.startswith('Đối với nhận diện video, kho tham chiếu'):
            set_text(node,'Nghiên cứu nhận diện giới hạn ở 100 video tham chiếu và các truy vấn đã mô tả. Chưa xác minh được tách tập hiệu chỉnh ngưỡng độc lập; cảnh cùng chủ đề và đoạn chèn ngắn còn gây lỗi. Đánh giá âm khó và ngoài kho được giữ riêng vì đơn vị mẫu khác nhau. Tín hiệu tương đồng giúp lựa chọn trường hợp xem xét, còn quyền sử dụng và quyền sở hữu cần căn cứ khác.')
        elif s.startswith('Với phát video, hai phiên khác nhau'):
            set_text(node,'Dữ liệu hiệu năng hiện gồm phép thử API trên kho nhỏ và phiên phát trên giả lập có ít mẫu. Kết quả dung lượng 17 tài sản phản ánh tập tài nguyên đã đo; tốc độ giao diện, bộ nhớ dài hạn và tải trên kho lớn cần thực nghiệm tiếp theo ở mục 6.3.1.')
        elif s.startswith('Một lượt thử thống nhất sẽ'):
            set_text(node,'Nhóm đề xuất một lượt kiểm thử thống nhất để theo dõi cùng sản phẩm và mã giao dịch qua người mua, người bán và người nhận. Các tác nhân thực hiện tạo yêu cầu, xác nhận, cập nhật và theo dõi kết quả ở những phiên riêng. Ca chat dự kiến ghi gửi, nhận và đọc ở hai phiên. Mỗi lần thử cần lưu đầu vào, kết quả máy chủ và giao diện tương ứng.')
        elif s.startswith('Đánh giá với người dùng sẽ'):
            set_text(node,'Nhóm đề xuất nghiên cứu với người mua, nhà vườn và người tạo nội dung tham gia tự nguyện. Chỉ số dự kiến gồm tỷ lệ mở sản phẩm từ video, liên hệ người bán, hoàn thành nhiệm vụ, thời gian thao tác và mức hài lòng. Dữ liệu cá nhân cần được bảo vệ và việc thu thập cần có đồng ý; số người và kết quả chỉ được bổ sung sau khi thực hiện.')

    # The backend is implemented, but deployment/adapter validation remains partial.
    for node in main:
        for row in node.getElementsByTagName('w:tr'):
            cells=row.getElementsByTagName('w:tc')
            if cells and text(cells[0])=='Backend Node.js/Express.js':
                set_text(cells[1].getElementsByTagName('w:p')[0],'Có mã API giao dịch, tồn kho và phiên chat; kiểm thử đơn vị và tích hợp mô phỏng. Adapter triển khai và hành trình nhiều phía chưa được kiểm chứng đầy đủ.')
                set_text(cells[2].getElementsByTagName('w:p')[0],'Làm một phần')

    # AI declaration and contributions are academic back matter, not front matter.
    i=locate('PHỤ LỤC C.')
    ai_nodes=main[i:]
    del main[i:]
    set_text(ai_nodes[0],'PHỤ LỤC E. TUYÊN BỐ SỬ DỤNG CÔNG CỤ AI')
    ai_declaration=part(45,48)
    for node in ai_declaration:
        if 'Phụ lục C' in text(node):set_text(node,'Phạm vi hỗ trợ và trách nhiệm kiểm tra đầu ra được trình bày ngay trong bảng dưới đây.')
    ai_nodes[1:1]=ai_declaration
    main += [h('PHỤ LỤC C. SỐ ĐO PHÁT VIDEO THAM KHẢO',1),
      p('Các số đo dưới đây được giữ từ các phiên quan sát trên giả lập LDPlayer Android 14 x86_64. Chế độ Debug có chi phí kiểm tra và công cụ phát triển nên chỉ phục vụ chẩn đoán. Phiên Profile có 16 và 30 thao tác nhưng chỉ ghi 15 và 8 sự kiện phát tương ứng; tiêu chí loại quá thời gian và mốc sự kiện cũng khác nhau. Cỡ mẫu nhỏ khiến P95 gần các quan sát lớn nhất. Các bảng không tạo thành thực nghiệm đối chứng và không đại diện cho thiết bị thật.'),
      *playback[2:],
      h('PHỤ LỤC D. CHI TIẾT CẤU HÌNH VÀ KẾT QUẢ NHẬN DIỆN',1),
      p('Giữ giá trị cấu hình đầy đủ để đối chiếu kết quả nghiên cứu; các chữ số thập phân không thể hiện độ chắc chắn thống kê hoặc bằng chứng tối ưu hóa độc lập. Bảng đầy đủ có nhánh SHA-256 để lưu hồ sơ, không dùng điểm 0 trên tập biến đổi để kết luận nhánh này kém hơn phương pháp thị giác.'),
      *config_detail,*complete_detection,*research_chart,*ai_nodes,
      h('PHỤ LỤC F. PHÂN CÔNG VÀ ĐÓNG GÓP',1),*part(51,64)]

    # One terminology for the initial nonpublic video state, without renaming code fields.
    replacements={
      'chờ duyệt':'chờ xử lý', 'Moderator / Admin':'Kiểm duyệt viên / quản trị viên',
      'Worker / API':'Dịch vụ bên ngoài',
      'lịch quảng cáo':'vị trí nội dung xen kẽ','ranh giới quảng cáo':'vị trí nội dung xen kẽ',
      'Vị trí quảng cáo':'Vị trí nội dung xen kẽ','vị trí quảng cáo':'vị trí nội dung xen kẽ',
      'ảnh QA lịch sử':'ảnh giao diện đã lưu','sau restart':'sau khi khởi động lại',
      'DeliveryRepository':'lớp xử lý địa chỉ giao hàng',
      'analysis_requests':'yêu cầu phân tích','protected_sources':'nguồn được bảo vệ',
      'sourceVideoId':'mã video nguồn','assetVersion':'phiên bản tệp',
      'UID là':'UID (mã tài khoản Firebase) là',
      'Phụ lục E':'Phụ lục D',
      'Phụ lục D để tham khảo':'Phụ lục C để tham khảo',
      'F1-score':'điểm F1',
      'State, route, lifecycle media, trải nghiệm Android':'Trạng thái giao diện, điều hướng, vòng đời tài nguyên và trải nghiệm Android',
      'UID, Rules, query/index, quyền và tính nhất quán':'Mã tài khoản, quy tắc truy cập, truy vấn/chỉ mục và tính nhất quán',
      'Upload, URL gốc/phát, dữ liệu riêng và giới hạn lưu trữ':'Tải tệp, đường dẫn nguồn/bản phát, dữ liệu riêng và giới hạn lưu trữ',
      'Phiên staff':'Phiên nhân sự quản trị',
    }
    for node in main:
        for par in ([node] if node.tagName=='w:p' else node.getElementsByTagName('w:p')):
            if par.getElementsByTagName('w:drawing') or par.getElementsByTagName('m:oMath'):continue
            s=text(par)
            for old,new in replacements.items():s=s.replace(old,new)
            if s!=text(par):set_text(par,s)
            styles=par.getElementsByTagName('w:pStyle')
            if styles and styles[0].getAttribute('w:val').startswith('Heading'):
                import re
                section=re.match(r'^(\d+(?:\.\d+)+)\s',s)
                if section:styles[0].setAttribute('w:val','Heading'+str(len(section[1].split('.'))))
    # Define abbreviations at their first use in the body, before schema details.
    i=locate('1.5.2 ')
    main[i+1:i+1]=[p('UID là mã tài khoản do Firebase Authentication cấp, được dùng để liên kết dữ liệu của cùng người dùng. Trong báo cáo, tính lũy đẳng nghĩa là xử lý lại cùng một yêu cầu hợp lệ trả về cùng kết quả và không tạo thêm đơn, trừ thêm hàng hoặc gửi thêm thông báo.')]
    # Explain the architectural choice without inventing a comparative benchmark.
    i=locate('3.2.1 ')
    main[i+1:i+1]=[p('Nhóm lựa chọn Flutter để dùng chung mã giao diện và quản lý trạng thái cho Android và Web trong cây mã nguồn hiện tại. React Native được đưa vào bảng so sánh như một phương án phát triển ứng dụng; lựa chọn Flutter dựa vào mức phù hợp với cấu trúc hiện thực và kinh nghiệm triển khai của nhóm, chưa có phép đo đối chứng để khẳng định nhanh hơn React Native.')]
    return main
