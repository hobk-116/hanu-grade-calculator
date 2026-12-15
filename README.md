# HANU Grade Calculator

Ứng dụng theo dõi môn học, tính điểm thành phần và quy đổi GPA theo hệ 4 và hệ 10 viết bằng SwiftUI cho macOS và iPhone, hỗ trợ đồng bộ đám mây mã hóa đầu cuối (E2EE) thời gian thực qua Cloudflare Workers + D1 và di chuyển dữ liệu từ GitHub Secret Gist.

## Tính năng chính

Ứng dụng quản lý các kỳ học và lớp học trên cả Mac lẫn iPhone với chung một tầng tính toán cốt lõi và ba chế độ tính điểm:

- Mặc định: tính điểm theo bộ đầu điểm chuẩn (Chuyên cần 10%, Giữa kỳ 30%, Cuối kỳ 60%, chỉnh sửa được trong Cài đặt), tự tính điểm cuối kỳ cần đạt để qua môn và đạt điểm A.
- Gamify: tính điểm từ tổng XP (hỗ trợ 1 chữ số thập phân cho cả XP và điểm), gồm ô nhập trực tiếp, nút cộng/trừ nhanh, danh sách mục cộng dồn, bảng quy đổi theo bậc hạng và nút đánh dấu hoàn tất môn học (tự động đánh dấu khi hết kỳ đối với môn chưa đạt A, vẫn sửa được XP).
- Custom: cho phép thêm, xóa, đổi thứ tự và tùy chỉnh tỷ lệ phần trăm từng đầu điểm cho các lớp có cấu trúc riêng.

Màn hình tổng quan học kỳ hiển thị GPA hệ 4 theo trọng số tín chỉ, trung bình hệ 10, GPA tích lũy (đều chỉ tính trên các môn đã hoàn tất), tiến độ hoàn thành môn học, bộ lọc và sắp xếp. Chi tiết từng môn hỗ trợ thông tin lớp lí thuyết và thực hành riêng biệt, kiểm tra đầu vào trong khoảng 0 đến 10 và phần thử kịch bản điểm để mô phỏng kết quả dự kiến mà không đổi điểm thật.

Ứng dụng kiểm tra phiên bản mới tự động hoặc theo yêu cầu trong Cài đặt. Trên macOS, bản cập nhật Delta giúp giảm dung lượng tải và có thể dùng gói đầy đủ nếu cần. Trên iPhone, ứng dụng mở trang phát hành để tải và cài bản mới.

## Đồng bộ hai chiều giữa Mac và iPhone

### 1. Đồng bộ Đám mây Mã hóa Đầu cuối (E2EE) qua Cloudflare Workers + D1 (khuyên dùng)

Cơ chế này hoạt động ổn định trên mọi chứng chỉ ký `.ipa`, mã hóa dữ liệu bằng AES-256-GCM ngay trên thiết bị trước khi đồng bộ:

1. Mở **Cài đặt > Đồng bộ** trên máy đầu tiên, đăng ký tài khoản bằng **Email + Mật khẩu** (có thể bật thêm **2FA TOTP 6 số** bằng Apple Passwords / Authenticator và lưu 8 mã khôi phục).
2. Trên thiết bị thứ hai, đăng nhập cùng tài khoản hoặc bấm **Liên kết máy khác (QR)** để quét mã QR liên kết nhanh trong 2 phút.
3. Khi đang mở ứng dụng, thay đổi được tự động đẩy sau 0,6 giây và máy kia tự cập nhật trong khoảng 1 đến 5 giây (tự gộp ba chiều an toàn kèm bản sao lưu cục bộ nếu hai máy cùng sửa).

### 2. Di chuyển dữ liệu từ GitHub Secret Gist và Nhập / Xuất `store.json`

1. Người dùng đang sử dụng GitHub Secret Gist vẫn có thể mở mục **Di chuyển dữ liệu cũ (GitHub Gist)** ngay trong Cài đặt Đồng bộ để kéo dữ liệu sang tài khoản mới.
2. Trên iPhone, bạn có thể dùng nút Nhập / Xuất tệp `store.json` thủ công để sao lưu hoặc khôi phục dữ liệu.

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

- macOS 14 trở lên (cho bản Mac) và iOS 17 trở lên (cho bản iPhone).
- Xcode 27 và Swift 6.4 trở lên khi biên dịch từ mã nguồn.

## Chạy kiểm thử và đóng gói

Chạy toàn bộ kiểm thử phần lõi và logic đồng bộ:

```bash
swift test
```

Đóng gói ứng dụng macOS `build/Grade Calculator.app` và tệp nén `build/GradeCalculator-0.2.0-macOS.zip`:

```bash
./scripts/build_app.sh
```

Đóng gói tệp iOS chưa ký `build/GradeCalculator-0.2.0-unsigned.ipa`:

```bash
./scripts/build_ipa.sh
```

Sau khi đóng gói, tạo gói Delta từ bản macOS cũ và mới, rồi tạo tệp mô tả bản phát hành:

```bash
./scripts/build_delta.sh --old "ban-cu.zip" --new "ban-moi.zip"
./scripts/build_release_manifest.sh
```

## Ký và cài đặt tệp `.ipa` lên iPhone

Tệp xuất ra tại `build/GradeCalculator-0.2.0-unsigned.ipa` chưa ký mã để bạn tự ký bằng chứng chỉ sẵn có:

1. Ký trực tiếp bằng công cụ trên iPhone hoặc máy tính như Feather, ESign, Sideloadly, SideStore hoặc AltStore bằng cách nạp tệp `build/GradeCalculator-0.2.0-unsigned.ipa`, chọn chứng chỉ `.p12` cùng `.mobileprovision` (hoặc tài khoản Apple ID) rồi cài đặt.
2. Ký bằng Xcode: mở `GradeCalculatorIOS.xcodeproj`, chọn target `GradeCalculatorIOS`, vào mục Signing & Capabilities để chọn Team của bạn, cắm iPhone rồi nhấn Run.
3. Ký bằng dòng lệnh trên Mac (khi đã nhập chứng chỉ vào Keychain và có tệp `embedded.mobileprovision`): giải nén `.ipa`, chép hồ sơ vào `Payload/Grade Calculator.app/embedded.mobileprovision`, chạy `codesign -f -s "<Tên chứng chỉ>" --entitlements entitlements.plist "Payload/Grade Calculator.app"` rồi nén lại thư mục `Payload` thành tệp `.ipa` đã ký.

## Giấy phép

Dự án phát hành theo giấy phép MIT. Xem chi tiết tại [LICENSE](LICENSE).
