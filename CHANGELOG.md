# Lịch sử thay đổi

Tài liệu này ghi nhận các thay đổi đáng chú ý của dự án theo quy ước phiên bản (Semantic Versioning). Các thay đổi mới chưa gắn số phiên bản luôn đặt trong mục `Chưa phát hành` ở trên cùng.

## [Chưa phát hành]

## [0.2.0] - 2026-12-15

### Đã thêm

- Hỗ trợ song ngữ **Tiếng Việt** và **English** trên cả macOS và iOS: mặc định nhận diện theo ngôn ngữ hệ thống, cho phép chuyển đổi trực tiếp trong Cài đặt mà không thay đổi dữ liệu học kỳ/môn học, đồng thời tách riêng tên 6 bậc hạng Gamify theo từng ngôn ngữ.
- Hỗ trợ chạy trên macOS 14 (Sonoma) trở lên song song với iOS 17 trở lên, kèm biểu tượng ứng dụng tương thích cả các bản macOS cũ hơn và mới hơn.
- Hiển thị điểm chữ theo dải màu chuyển dần từ Đỏ (`F`, `D`) qua Vàng (`D+` đến `B`) đến Xanh (`B+` đến `A+`) cho các môn đã hoàn thành đủ đầu điểm trên cả macOS và iPhone (riêng Gamify giữ màu Rank).
- Hiển thị pill điểm chữ và trạng thái đạt/chưa đạt cho môn Gamify khi đạt điểm A hoặc khi hết kỳ học.

### Đã thay đổi

- Thống nhất một bộ khung cố định cho các thẻ môn học trong Tổng quan kỳ / Học kỳ này (đưa pill điểm chữ/hệ 4 xuống dòng dưới đường kẻ ngang, bỏ đóng mở ngoặc điểm chữ) và thống nhất nhãn bộ lọc `Chưa nhập xong` giữa Mac và iPhone.
- Bổ sung nút Hủy và đặt cặp nút Hủy/Xong gọn gàng cho cả Mặc định và Gamify trên iPhone (ẩn thanh tab dưới khi vào chi tiết môn để tránh đè nút).
- Chuyển đổi vị trí đầu điểm trên iPhone sang kéo thả trực tiếp như trên macOS, bỏ nút mũi tên lên/xuống.
- Cập nhật bảng màu mặc định của 6 bậc hạng Gamify theo bảng màu hiện tại (`#E0EEDF`, `#B59600`, `#FFDE00`, `#2CF5F7`, `#38F942`, `#EC3D30`).
- Giữ nguyên giá trị người dùng nhập tại ô điểm (ví dụ `5,56` không bị sửa lại khi nhập), và thực hiện làm tròn 1 chữ số thập phân ở tầng tính toán khi nhân hệ số và cộng điểm tổng kết.
- Gợi ý điểm cần đạt (qua môn, đạt A) tính dựa trên tổng kết sau khi làm tròn 1 chữ số thập phân và suy ra mức điểm gần nhất; tối ưu thuật toán tìm XP mục tiêu để phản hồi tức thì ngay cả với ngưỡng XP lớn.
- Cập nhật các nút cộng trừ XP trực tiếp nhanh thành `-5`, `-1`, `+1`, `+2`, `+3`, `+5` trên cả macOS và iPhone.
- Dùng dấu phẩy `,` (Tiếng Việt) hoặc dấu chấm `.` (English) theo ngôn ngữ hiển thị khi định dạng số điểm, đồng thời vẫn cho phép nhập cả `,` và `.`.
- Cải thiện trợ năng và độ mượt giao diện: mở rộng vùng chạm tối thiểu `44×44pt` cho nút xóa trong chi tiết môn trên iPhone, bổ sung nhãn đọc VoiceOver cho các nút biểu tượng, chuyển dòng đóng/mở kỳ học trên iPhone sang nút bấm chuẩn và tiết chế cập nhật tiến độ khi tải bản cập nhật macOS.

### Đã sửa

- Chuyển thao tác Keychain và đọc/ghi đồng bộ sang luồng nền để tránh khựng giao diện lúc khởi động hay mở cài đặt; đồng thời lưu trữ và cập nhật token GitHub Gist an toàn hơn, không tự ý xóa token cũ khi lưu lỗi.
- Chống ghi đè dữ liệu người dùng vừa chỉnh sửa khi đang đồng bộ GitHub Gist hoặc nạp lại dữ liệu từ iCloud Drive; chặn chuyển tiếp token Gist sang tên miền ngoài danh sách tin cậy.
- Chống kiểm tra cập nhật tự động làm mất kết quả khi người dùng đang kiểm tra thủ công, dọn sạch thư mục tạm khi vá Delta thất bại và chỉ bỏ qua kiểm tra chữ ký nhà phát triển trên bản build cục bộ chưa ký.

## [0.1.2] - 2026-12-15

### Đã thêm

- Kiểm tra cập nhật tự động hoặc thủ công từ GitHub Releases: hỗ trợ cập nhật Delta tiết kiệm dung lượng trên macOS (có tự động chuyển sang gói đầy đủ khi cần, xác minh SHA-256 và hoán đổi nguyên tử) và mở trực tiếp trang phát hành trên iPhone.
- Đặt ngày bắt đầu và ngày kết thúc cho từng kỳ học trên cả macOS và iOS để tự nhận diện học kỳ hiện tại.
- Giao diện iPhone 3 tab mới (`Tổng quan`, `Học kỳ này`, `Cài đặt`), mặc định mở thẳng tab `Học kỳ này` khi khởi chạy ứng dụng mới (giữ nguyên tab đang xem khi chuyển đa nhiệm).
- Bổ sung logo ứng dụng cho màn hình khởi động (Launch Screen) trên iPhone hỗ trợ cả chế độ Sáng và Tối.
- Thêm nút đổi vị trí đầu điểm (lên/xuống), nút xóa đầu điểm trên iPhone và cặp nút Lưu/Hủy cho phần cài đặt Preset trên cả macOS lẫn iOS.
- Thêm kịch bản đóng gói bản vá Delta (`scripts/build_delta.sh`) và tạo tệp mô tả bản phát hành (`scripts/build_release_manifest.sh`).

### Đã thay đổi

- Đổi tên hiển thị ứng dụng trên macOS và iOS thành **Tính điểm** (tạm giữ nguyên tên tệp đóng gói hiện tại).
- Chuẩn hóa quy tắc làm tròn: mọi đầu điểm thành phần, điểm tổng kết môn và điểm quy đổi Gamify luôn làm tròn đến 1 chữ số thập phân (quy tắc nửa lên, ví dụ `4.95` thành `5.0` và tính Đạt) trước khi quy đổi điểm chữ và tính GPA.
- Trên tab `Tổng quan` của iPhone, giữ thẻ kỳ học có thể bấm trực tiếp để đóng/mở danh sách lớp bên dưới, giữ nút `Tổng quan` ở từng kỳ và ấn giữ kỳ học để thêm, sửa, xóa hoặc đặt làm học kỳ này.
- Trên màn hình Tổng quan kỳ / `Học kỳ này`, gộp năm học và khoảng thời gian thành một dòng gọn dưới tiêu đề, đồng thời đặt bộ lọc và sắp xếp trên cùng một hàng ngang gọn gàng.
- Chuyển nút Đóng lên hàng tiêu đề riêng trong Cài đặt macOS để tránh bấm nhầm khi chuyển tab.

### Đã sửa

- Kiểm tra đường dẫn và symlink trước khi giải nén tệp cập nhật, bắt buộc kiểm tra SHA-256, xác thực tên miền chuyển hướng, so khớp số build khi cài đặt và chuẩn hóa khoảng ngày khi đọc dữ liệu hoặc đồng bộ.
- Căn chỉnh thẳng hàng và khoảng cách đều giữa tiêu đề phụ, thẻ kỳ học, thanh lọc và nút sắp xếp trên iPhone.

## [0.1.1] - 2026-12-14

### Đã thêm

- Ứng dụng iPhone gốc viết bằng SwiftUI (tương thích iOS 17 trở lên), tái sử dụng toàn bộ phần lõi tính toán và dữ liệu của bản macOS.
- Đầy đủ màn hình iOS cho danh sách kỳ học, tổng quan kỳ học (GPA hệ 4, trung bình hệ 10, lọc và sắp xếp), chi tiết môn học cho cả 3 chế độ (Mặc định, Gamify hỗ trợ 1 chữ số thập phân và bảng Rank, Custom), thử kịch bản điểm, chỉnh sửa lớp lí thuyết/thực hành và cài đặt Preset.
- Đồng bộ tự động hai chiều giữa Mac và iPhone qua GitHub Secret Gist (lưu token trong Keychain, tự tìm hoặc tạo Secret Gist khi nhập token, tự gộp an toàn kèm sao lưu khi hai máy cùng sửa, hoạt động trên mọi chứng chỉ ký `.ipa`).
- Đồng bộ qua thư mục dùng chung trên iCloud Drive (mặc định `iCloud Drive/Grade Calculator` trên macOS, giữ nguyên dữ liệu cục bộ gốc tại `~/Library/Application Support/GradeCalculator/store.json`) cùng tùy chọn nhập/xuất tệp `store.json` thủ công trên iPhone.
- Kịch bản đóng gói ứng dụng macOS (`.app` và `.zip`), xuất `.ipa` chưa ký gắn sẵn số phiên bản và bộ kiểm thử tự động cho phần đồng bộ.

### Đã sửa

- Chuyển trình chọn tệp trên iOS sang mở toàn màn hình trực tiếp bằng UIKit và dùng chế độ sao chép tệp khi nhập/xuất `store.json`.
- Chuyển các tác vụ đọc và nạp dữ liệu iCloud Drive sang luồng nền để tránh đứng giao diện, đồng thời chặn ghi đè khi tệp trên iCloud mới chỉ có bản giữ chỗ chưa tải xong về máy.

## [0.1.0] - 2026-12-14

### Đã thêm

- Phiên bản macOS gốc viết bằng SwiftUI với thanh bên danh sách kỳ học thu gọn/mở rộng được, tìm kiếm nhanh, nhân bản, kéo thả chuyển kỳ và đổi thứ tự lớp.
- Màn hình tổng quan kỳ học hiển thị GPA hệ 4 theo trọng số tín chỉ, trung bình hệ 10, tiến độ môn học, bộ lọc và sắp xếp thẻ môn.
- Ba chế độ tính điểm Mặc định, Gamify (hỗ trợ 1 chữ số thập phân cho cả XP và điểm, nút cộng/trừ nhanh, mục cộng dồn và bảng quy đổi hạng) và Custom.
- Phần thử kịch bản điểm trong màn hình chi tiết môn học để ước lượng kết quả mà không đổi dữ liệu thật.
- Hộp thoại cài đặt Preset Mặc định và Gamify cùng cơ chế lưu dữ liệu JSON cục bộ có sao lưu an toàn khi tệp hỏng và hoàn tác nhiều bước.
- Bộ biểu tượng ứng dụng `AppIcon.icon` và kịch bản đóng gói `scripts/build_app.sh` tạo `Grade Calculator.app`.
