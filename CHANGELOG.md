# Lịch sử thay đổi

Tài liệu này ghi nhận các thay đổi đáng chú ý của dự án theo quy ước phiên bản (Semantic Versioning). Các thay đổi mới chưa gắn số phiên bản luôn đặt trong mục `Chưa phát hành` ở trên cùng.

## [Chưa phát hành]

## [0.1.1] - 2026-12-14

### Đã thêm

- Ứng dụng iPhone gốc viết bằng SwiftUI trong `Sources/GradeCalculatorIOS` và dự án `GradeCalculatorIOS.xcodeproj` (tương thích iOS 17 trở lên, biên dịch với SDK iOS 27), tái sử dụng toàn bộ phần lõi `GradeCalculatorCore` cùng biểu tượng `AppIcon.icon`.
- Giao diện iOS đầy đủ các màn hình: danh sách kỳ học thu gọn/mở rộng kèm tìm kiếm và GPA tích lũy, màn hình tổng quan kỳ học với thẻ môn và bộ lọc/sắp xếp, màn hình chi tiết môn cho cả 3 chế độ (kiểm tra lỗi điểm ngoài 0 đến 10, Gamify với nút cộng/trừ nhanh và bảng Rank, thử kịch bản điểm, sửa đầy đủ thông tin lớp kể cả lí thuyết và thực hành) và màn hình cài đặt Preset Mặc định, Gamify.
- Cơ chế đồng bộ tự động hai chiều giữa Mac và iPhone qua GitHub Secret Gist (lưu token trong Keychain, tự tìm hoặc tạo Secret Gist khi nhập token, tự gộp an toàn khi hai máy cùng sửa, chạy được với mọi chứng chỉ ký `.ipa`) cùng nút xuất/nhập thủ công tệp `store.json` trên iOS.
- Cơ chế đồng bộ hai chiều qua thư mục dùng chung trên iCloud Drive theo mô hình Obsidian (mặc định tự dùng thư mục `iCloud Drive/Grade Calculator` trên macOS nếu không tắt, lưu Security-Scoped Bookmark trên cả Mac và iPhone, đọc/ghi an toàn bằng File Coordination, tự nạp lại khi thiết bị kia cập nhật `store.json` và tự sao lưu khi phát sinh xung đột mà không ghi đè mất dữ liệu cục bộ).
- Mục Đồng bộ iCloud Drive trong cửa sổ Cài đặt của ứng dụng macOS kèm tùy chọn quay về dữ liệu cục bộ sẵn có tại `~/Library/Application Support/GradeCalculator/store.json`.
- Kịch bản `scripts/build_ipa.sh` xuất tệp `build/GradeCalculator-unsigned.ipa` chưa ký và bộ kiểm thử đồng bộ `SyncAndStorageTests.swift`.

### Đã sửa

- Chuyển trình chọn thư mục và tệp trên iOS sang mở trực tiếp toàn màn hình bằng UIKit (bỏ lớp sheet SwiftUI lồng nhau) để tránh xung đột hiển thị khiến nút Mở không phản hồi.
- Đổi tùy chọn nhập trực tiếp `store.json` sang chế độ sao chép bản tạm (`asCopy: true`), bổ sung dòng chẩn đoán trong Cài đặt > Đồng bộ và bật `UIFileSharingEnabled`.
- Giữ nguyên URL gốc từ trình chọn hệ thống khi mở quyền truy cập và tạo bookmark, chuyển toàn bộ bước đọc/nạp lại iCloud Drive sang chạy nền, đồng thời chặn ghi đè khi tệp `store.json` trên iCloud mới chỉ có placeholder chưa tải xong.

## [0.1.0] - 2026-12-14

### Đã thêm

- Phiên bản macOS gốc viết bằng SwiftUI với thanh bên danh sách kỳ học thu gọn/mở rộng được, tìm kiếm nhanh, nhân bản, kéo thả chuyển kỳ và đổi thứ tự lớp.
- Màn hình tổng quan kỳ học hiển thị GPA hệ 4 theo trọng số tín chỉ, trung bình hệ 10, tiến độ môn học, bộ lọc và sắp xếp thẻ môn.
- Ba chế độ tính điểm Mặc định, Gamify (hỗ trợ 1 chữ số thập phân cho cả XP và điểm, nút cộng/trừ nhanh, mục cộng dồn và bảng quy đổi hạng) và Custom.
- Phần thử kịch bản điểm trong màn hình chi tiết môn học để ước lượng kết quả mà không đổi dữ liệu thật.
- Hộp thoại cài đặt Preset Mặc định và Gamify cùng cơ chế lưu dữ liệu JSON cục bộ có sao lưu an toàn khi tệp hỏng và hoàn tác nhiều bước.
- Bộ biểu tượng ứng dụng `AppIcon.icon` và kịch bản đóng gói `scripts/build_app.sh` tạo `Grade Calculator.app`.
