# Lịch sử thay đổi

Tài liệu này ghi nhận các thay đổi đáng chú ý của dự án theo quy ước phiên bản (Semantic Versioning). Các thay đổi mới chưa gắn số phiên bản luôn đặt trong mục `Chưa phát hành` ở trên cùng.

## [Chưa phát hành]

## [0.1.0] - 2026-12-14

### Đã thêm

- Phiên bản macOS gốc viết bằng SwiftUI với thanh bên danh sách kỳ học thu gọn/mở rộng được, tìm kiếm nhanh, nhân bản, kéo thả chuyển kỳ và đổi thứ tự lớp.
- Màn hình tổng quan kỳ học hiển thị GPA hệ 4 theo trọng số tín chỉ, trung bình hệ 10, tiến độ môn học, bộ lọc và sắp xếp thẻ môn.
- Ba chế độ tính điểm Mặc định, Gamify (hỗ trợ 1 chữ số thập phân cho cả XP và điểm, nút cộng/trừ nhanh, mục cộng dồn và bảng quy đổi hạng) và Custom.
- Phần thử kịch bản điểm trong màn hình chi tiết môn học để ước lượng kết quả mà không đổi dữ liệu thật.
- Hộp thoại cài đặt Preset Mặc định và Gamify cùng cơ chế lưu dữ liệu JSON cục bộ có sao lưu an toàn khi tệp hỏng và hoàn tác nhiều bước.
- Bộ biểu tượng ứng dụng `AppIcon.icon` và kịch bản đóng gói `scripts/build_app.sh` tạo `Grade Calculator.app`.
