# Lịch sử thay đổi

Tài liệu này ghi nhận các thay đổi đáng chú ý của dự án theo quy ước phiên bản (Semantic Versioning). Các thay đổi mới chưa gắn số phiên bản luôn đặt trong mục `Chưa phát hành` ở trên cùng.

## [Chưa phát hành]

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
