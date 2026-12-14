# HANU Grade Calculator

Ứng dụng theo dõi môn học, tính điểm thành phần và quy đổi GPA theo hệ 4 và hệ 10 viết bằng SwiftUI cho macOS và iPhone, hỗ trợ đồng bộ tự động hai chiều qua GitHub Secret Gist (hoạt động với mọi chứng chỉ ký `.ipa`) và thư mục iCloud Drive.

## Tính năng chính

Ứng dụng quản lý các kỳ học và lớp học trên cả Mac lẫn iPhone với chung một tầng tính toán cốt lõi và ba chế độ tính điểm:

- Mặc định: tính điểm theo bộ đầu điểm chuẩn (Chuyên cần 10%, Giữa kỳ 30%, Cuối kỳ 60%, chỉnh sửa được trong Cài đặt), tự tính điểm cuối kỳ cần đạt để qua môn và đạt điểm A.
- Gamify: tính điểm từ tổng XP (hỗ trợ 1 chữ số thập phân cho cả XP và điểm), gồm ô nhập trực tiếp, nút cộng/trừ nhanh, danh sách mục cộng dồn và bảng quy đổi theo bậc hạng.
- Custom: cho phép thêm, xóa, đổi thứ tự và tùy chỉnh tỷ lệ phần trăm từng đầu điểm cho các lớp có cấu trúc riêng.

Màn hình tổng quan học kỳ hiển thị GPA hệ 4 theo trọng số tín chỉ, trung bình hệ 10, tiến độ hoàn thành môn học, bộ lọc và sắp xếp. Chi tiết từng môn hỗ trợ thông tin lớp lí thuyết và thực hành riêng biệt, kiểm tra đầu vào trong khoảng 0 đến 10 và phần thử kịch bản điểm để mô phỏng kết quả dự kiến mà không đổi điểm thật.

Ứng dụng kiểm tra phiên bản mới tự động hoặc theo yêu cầu trong Cài đặt. Trên macOS, bản cập nhật Delta giúp giảm dung lượng tải và có thể dùng gói đầy đủ nếu cần. Trên iPhone, ứng dụng mở trang phát hành để tải và cài bản mới.

## Đồng bộ hai chiều giữa Mac và iPhone

### 1. Đồng bộ tự động qua GitHub Secret Gist (khuyên dùng cho bản tự ký `.ipa`)

Cơ chế này dùng kết nối HTTPS trực tiếp nên hoạt động ổn định trên mọi chứng chỉ ký `.ipa` và hoàn toàn tách biệt khỏi mọi repository mã nguồn:

1. Tạo một GitHub Personal Access Token (Classic) chỉ bật duy nhất quyền `gist` tại mục Settings > Developer settings > Personal access tokens trên GitHub (ứng dụng có sẵn nút mở thẳng trang tạo token với quyền `gist` được tích sẵn).
2. Trên máy Mac, mở Cài đặt (`Command + ,`), chọn mục Đồng bộ, dán token vào ô GitHub Token (để trống Gist ID) rồi bấm Kết nối & Đồng bộ Gist. Ứng dụng tự tạo một Secret Gist riêng và tải dữ liệu hiện có lên.
3. Trên iPhone, mở Cài đặt > Đồng bộ, dán cùng token đó (có thể để trống Gist ID để ứng dụng tự tìm đúng Secret Gist vừa tạo) rồi bấm Kết nối & Đồng bộ ngay.
4. Token chỉ lưu trong Keychain của từng thiết bị, không lưu vào tệp `store.json`. Mọi thay đổi điểm số được tự động đồng bộ hai chiều và tự gộp an toàn (kèm bản sao lưu cục bộ) nếu hai thiết bị cùng chỉnh sửa.

### 2. Đồng bộ qua thư mục iCloud Drive và Nhập / Xuất `store.json`

1. Trên máy Mac, ứng dụng mặc định dùng thư mục `iCloud Drive/Grade Calculator` (hoặc bạn có thể đổi sang thư mục khác trong Cài đặt). Dữ liệu cục bộ gốc tại `~/Library/Application Support/GradeCalculator/store.json` luôn được giữ nguyên để có thể quay về bất cứ lúc nào.
2. Trên iPhone, bạn có thể dùng nút Nhập / Xuất tệp `store.json` thủ công hoặc chọn thư mục iCloud Drive trực tiếp (chọn thư mục tại chỗ yêu cầu bản cài ký trực tiếp từ Xcode).

## Thang quy đổi điểm chữ và GPA hệ 4

Mọi đầu điểm thành phần, điểm tổng kết môn (cả Mặc định, Custom lẫn Gamify) luôn được làm tròn đến 1 chữ số thập phân theo quy tắc nửa lên (phần trăm `< 5` làm tròn xuống, `>= 5` làm tròn lên; ví dụ `4.95` làm tròn thành `5.0` và tính Đạt) trước khi quy đổi điểm chữ và GPA hệ 4.

| Điểm hệ 10 | Điểm chữ | GPA hệ 4 | Kết quả |
| --- | --- | --- | --- |
| 9.0 đến 10.0 | A+ | 4.0 | Đạt |
| 8.5 đến 8.9 | A | 3.7 | Đạt |
| 8.0 đến 8.4 | B+ | 3.5 | Đạt |
| 7.0 đến 7.9 | B | 3.0 | Đạt |
| 6.0 đến 6.9 | C+ | 2.5 | Đạt |
| 5.5 đến 5.9 | C | 2.0 | Đạt |
| 5.0 đến 5.4 | D+ | 1.5 | Đạt |
| 4.0 đến 4.9 | D | 1.0 | Không đạt |
| Dưới 4.0 | F | 0.0 | Không đạt |

## Yêu cầu môi trường

- macOS 27 trở lên (cho bản Mac) và iOS 17 trở lên (cho bản iPhone).
- Xcode 27 và Swift 6.4 trở lên khi biên dịch từ mã nguồn.

## Chạy kiểm thử và đóng gói

Chạy toàn bộ kiểm thử phần lõi và logic đồng bộ:

```bash
swift test
```

Đóng gói ứng dụng macOS `build/Grade Calculator.app` và tệp nén `build/GradeCalculator-0.1.2-macOS.zip`:

```bash
./scripts/build_app.sh
```

Đóng gói tệp iOS chưa ký `build/GradeCalculator-0.1.2-unsigned.ipa`:

```bash
./scripts/build_ipa.sh
```

Sau khi đóng gói, tạo gói Delta từ bản macOS cũ và mới, rồi tạo tệp mô tả bản phát hành:

```bash
./scripts/build_delta.sh --old "ban-cu.zip" --new "ban-moi.zip"
./scripts/build_release_manifest.sh
```

## Ký và cài đặt tệp `.ipa` lên iPhone

Tệp xuất ra tại `build/GradeCalculator-0.1.2-unsigned.ipa` chưa ký mã để bạn tự ký bằng chứng chỉ sẵn có:

1. Ký trực tiếp bằng công cụ trên iPhone hoặc máy tính như Feather, ESign, Sideloadly, SideStore hoặc AltStore bằng cách nạp tệp `build/GradeCalculator-0.1.2-unsigned.ipa`, chọn chứng chỉ `.p12` cùng `.mobileprovision` (hoặc tài khoản Apple ID) rồi cài đặt.
2. Ký bằng Xcode: mở `GradeCalculatorIOS.xcodeproj`, chọn target `GradeCalculatorIOS`, vào mục Signing & Capabilities để chọn Team của bạn, cắm iPhone rồi nhấn Run.
3. Ký bằng dòng lệnh trên Mac (khi đã nhập chứng chỉ vào Keychain và có tệp `embedded.mobileprovision`): giải nén `.ipa`, chép hồ sơ vào `Payload/Grade Calculator.app/embedded.mobileprovision`, chạy `codesign -f -s "<Tên chứng chỉ>" --entitlements entitlements.plist "Payload/Grade Calculator.app"` rồi nén lại thư mục `Payload` thành tệp `.ipa` đã ký.

## Giấy phép

Dự án phát hành theo giấy phép MIT. Xem chi tiết tại [LICENSE](LICENSE).
