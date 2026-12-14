# HANU Grade Calculator

Ứng dụng theo dõi môn học, tính điểm thành phần và quy đổi GPA theo hệ 4 và hệ 10 viết bằng SwiftUI cho macOS và iPhone, hỗ trợ đồng bộ hai chiều qua thư mục dùng chung trên iCloud Drive.

## Tính năng chính

Ứng dụng quản lý các kỳ học và lớp học trên cả Mac lẫn iPhone với chung một tầng tính toán cốt lõi và ba chế độ tính điểm:

- Mặc định: tính điểm theo bộ đầu điểm chuẩn (Chuyên cần 10%, Giữa kỳ 30%, Cuối kỳ 60%, chỉnh sửa được trong Cài đặt), tự tính điểm cuối kỳ cần đạt để qua môn và đạt điểm A.
- Gamify: tính điểm từ tổng XP (hỗ trợ 1 chữ số thập phân cho cả XP và điểm), gồm ô nhập trực tiếp, nút cộng/trừ nhanh, danh sách mục cộng dồn và bảng quy đổi theo bậc hạng.
- Custom: cho phép thêm, xóa, đổi thứ tự và tùy chỉnh tỷ lệ phần trăm từng đầu điểm cho các lớp có cấu trúc riêng.

Màn hình tổng quan học kỳ hiển thị GPA hệ 4 theo trọng số tín chỉ, trung bình hệ 10, tiến độ hoàn thành môn học, bộ lọc và sắp xếp. Chi tiết từng môn hỗ trợ thông tin lớp lí thuyết và thực hành riêng biệt, kiểm tra đầu vào trong khoảng 0 đến 10 và phần thử kịch bản điểm để mô phỏng kết quả dự kiến mà không đổi điểm thật.

## Đồng bộ hai chiều giữa Mac và iPhone qua iCloud Drive

Ứng dụng dùng mô hình thư mục dùng chung giống Obsidian, tương thích mọi loại chứng chỉ ký `.ipa` mà không cần quyền iCloud Container độc quyền:

1. Trên máy Mac, ứng dụng mặc định dùng thư mục `iCloud Drive/Grade Calculator` (hoặc bạn có thể đổi sang thư mục khác trong Cài đặt, phím tắt `Command + ,`, mục Đồng bộ iCloud Drive). Dữ liệu cục bộ gốc tại `~/Library/Application Support/GradeCalculator/store.json` luôn được giữ nguyên để có thể quay về bất cứ lúc nào.
2. Trên iPhone, mở Cài đặt, chọn mục Đồng bộ rồi chạm Chọn thư mục trên iCloud Drive và chọn cùng thư mục `iCloud Drive/Grade Calculator` đó.
3. Quyền truy cập thư mục được lưu lâu dài qua Security-Scoped Bookmark. Mọi thao tác đọc và ghi đi qua cơ chế File Coordination; khi thiết bị kia cập nhật `store.json`, ứng dụng tự nạp lại hoặc nạp ngay khi bạn mở ứng dụng và kéo làm mới.
4. Nếu hai thiết bị có dữ liệu khác nhau tại thời điểm kết nối, ứng dụng luôn tự tạo bản sao lưu trước rồi để bạn chọn gộp hai bên, dùng bản trên iCloud Drive hoặc ghi bản hiện tại lên.

## Thang quy đổi điểm chữ và GPA hệ 4

| Điểm hệ 10 | Điểm chữ | GPA hệ 4 | Kết quả |
| --- | --- | --- | --- |
| 9.0 đến 10.0 | A+ | 4.0 | Đạt |
| 8.5 đến 8.99 | A | 3.7 | Đạt |
| 8.0 đến 8.49 | B+ | 3.5 | Đạt |
| 7.0 đến 7.99 | B | 3.0 | Đạt |
| 6.0 đến 6.99 | C+ | 2.5 | Đạt |
| 5.5 đến 5.99 | C | 2.0 | Đạt |
| 5.0 đến 5.49 | D+ | 1.5 | Đạt |
| 4.0 đến 4.99 | D | 1.0 | Không đạt |
| Dưới 4.0 | F | 0.0 | Không đạt |

## Yêu cầu môi trường

- macOS 27 trở lên (cho bản Mac) và iOS 17 trở lên (cho bản iPhone).
- Xcode 27 và Swift 6.4 trở lên khi biên dịch từ mã nguồn.

## Chạy kiểm thử và đóng gói

Chạy toàn bộ kiểm thử phần lõi và logic đồng bộ:

```bash
swift test
```

Đóng gói ứng dụng macOS `build/Grade Calculator.app`:

```bash
./scripts/build_app.sh
```

Đóng gói tệp iOS chưa ký `build/GradeCalculator-unsigned.ipa`:

```bash
./scripts/build_ipa.sh
```

## Ký và cài đặt tệp `.ipa` lên iPhone

Tệp xuất ra tại `build/GradeCalculator-unsigned.ipa` chưa ký mã để bạn tự ký bằng chứng chỉ sẵn có:

1. Ký trực tiếp bằng công cụ trên iPhone hoặc máy tính như Feather, ESign, Sideloadly, SideStore hoặc AltStore bằng cách nạp tệp `build/GradeCalculator-unsigned.ipa`, chọn chứng chỉ `.p12` cùng `.mobileprovision` (hoặc tài khoản Apple ID) rồi cài đặt.
2. Ký bằng Xcode: mở `GradeCalculatorIOS.xcodeproj`, chọn target `GradeCalculatorIOS`, vào mục Signing & Capabilities để chọn Team của bạn, cắm iPhone rồi nhấn Run.
3. Ký bằng dòng lệnh trên Mac (khi đã nhập chứng chỉ vào Keychain và có tệp `embedded.mobileprovision`): giải nén `.ipa`, chép hồ sơ vào `Payload/Grade Calculator.app/embedded.mobileprovision`, chạy `codesign -f -s "<Tên chứng chỉ>" --entitlements entitlements.plist "Payload/Grade Calculator.app"` rồi nén lại thư mục `Payload` thành tệp `.ipa` đã ký.

## Giấy phép

Dự án phát hành theo giấy phép MIT. Xem chi tiết tại [LICENSE](LICENSE).
