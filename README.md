# HANU Student Dashboard

Ứng dụng quản lý học tập toàn diện cho sinh viên HANU trên macOS và iPhone (viết bằng SwiftUI thuần), kết hợp Bảng điều khiển lịch học, điểm danh, hạn nộp bài tập, lịch thi và Sổ tay môn học với nền tảng tính điểm, quy đổi GPA hệ 4/hệ 10, chế độ Gamify XP và đồng bộ đám mây mã hóa đầu cuối (E2EE) qua Cloudflare Workers + D1.

## Tính năng chính

### 1. Bảng điều khiển, Lịch học, Chuyên cần và Sổ tay môn học

- **Bảng điều khiển trung tâm**: Hiển thị nhanh GPA học kỳ hiện tại, tình trạng chuyên cần an toàn, hộp **Cần cập nhật trạng thái** (điểm danh, nộp bài, xác nhận thi chỉ với 1 chạm), lịch **Hai ngày tới**, **Tuần này** (tính đến hết Chủ nhật, tự ẩn khi trống) và danh sách môn cảnh báo chuyên cần.
- **Lịch biểu**: Hỗ trợ xem theo Tuần, Tháng và Danh sách với bộ lọc `Tất cả`, `Lí thuyết`, `Thực hành`, `Deadline`, `Thi` và `Deadline & Thi`, kèm bảng tra cứu **Thời Gian Biểu Ca Học HANU** (Ca 1 đến Ca 7 cho 4 hệ `FIT (2,5)`, `Tiêu Chuẩn (2)`, `Tiêu Chuẩn (2,5)`, `GDTC - QP (2)`, hỗ trợ cả ca ghép như `Ca 4-5`, `Ca 6-7`).
- **Điểm danh độc lập hoàn toàn với tính điểm**: Quy tắc theo dõi chuyên cần (`Vắng không phép = 1,0`, `Muộn = 0,5`, `Vắng có phép = 0,0` có thể tùy chỉnh theo môn, ngưỡng vắng tùy chỉnh mặc định `20%`) chỉ phục vụ theo dõi điều kiện dự thi và **không** tự động thay đổi đầu điểm Chuyên cần hay GPA.
- **Giả lập lịch chuyên cần & Tự sinh buổi học**: Mô phỏng nghỉ thêm/muộn thêm buổi sắp tới mà không thay đổi dữ liệu thật; tự sinh buổi học định kỳ cả kỳ theo Thứ và Ca học mà vẫn bảo toàn các buổi đã điểm danh hoặc chỉnh sửa tay.
- **Deadline có Checklist & Trạng thái Thi riêng biệt**: Tự động nhận diện `Quá hạn` theo thời gian thực khi quá hạn nộp, hỗ trợ danh sách công việc con trực tiếp trên sự kiện, và tách riêng trạng thái thi (`Sắp thi`, `Đã thi`, `Vắng thi`).
- **Sổ tay môn học & Nhập dữ liệu từ Notion**: Lưu mã ghi danh (sao chép 1 chạm), liên kết LMS/Drive/Tài liệu, Nhóm/Clan & thành viên, ghi chú môn học, và hỗ trợ nhập dữ liệu CSV/JSON từ Notion (`Main Database` & `Nhật ký điểm danh & deadlines`) có xem trước.

### 2. Tính điểm và quy đổi GPA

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

### 2. Nhập / Xuất `store.json`

Trên iPhone, bạn có thể dùng nút Nhập / Xuất tệp `store.json` thủ công để sao lưu hoặc khôi phục dữ liệu.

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

Dùng cùng phiên bản phát hành và số build với cấu hình iOS trong Xcode. Phiên bản phải có mục tương ứng trong `CHANGELOG.md`. Ví dụ cho bản `0.3.0-rc.1`

```bash
export RELEASE_VERSION=0.3.0-rc.1
VERSION=0.3.0 BUILD_NUMBER=19 ./scripts/build_app.sh
```

Nếu phát hành cho iOS, đóng gói tệp chưa ký theo phiên bản cấu hình trong Xcode.

```bash
./scripts/build_ipa.sh
```

Trong cùng phiên terminal, tạo manifest từ Info.plist của ứng dụng macOS vừa đóng gói. Thư mục `build/` cần có ít nhất một ZIP macOS hoặc IPA. Phiên bản và số build trong từng gói phải khớp với ứng dụng macOS.

```bash
# Chỉ chạy dòng sau nếu cần bản vá Delta
# ./scripts/build_delta.sh --old "ban-cu.zip" --new "ban-moi.zip"
./scripts/build_release_manifest.sh
```

Khi thư mục `build/` có tệp `.ipa`, lệnh `./scripts/build_release_manifest.sh` cũng tự động cập nhật nguồn IPA dùng chung tương ứng (`source.json` và `source-beta.json` cho bản ổn định, hoặc chỉ `source-beta.json` cho bản thử nghiệm Beta).

## Nâng cấp từ bản Tính điểm (`0.2.x`) sang HANU Student Dashboard (`0.3.0`)

- **macOS**: Do đổi tên gói ứng dụng và định danh gói sang `HANU Student Dashboard`, người dùng bản `0.2.x` cài trực tiếp tệp `HANUStudentDashboard-0.3.0-macOS.zip` một lần. Ở lần mở đầu tiên, ứng dụng tự sao chép dữ liệu cục bộ từ `~/Library/Application Support/GradeCalculator/store.json` sang `~/Library/Application Support/HANUStudentDashboard/store.json` (giữ nguyên bản cũ làm dự phòng) và yêu cầu đăng nhập lại Đồng bộ Đám mây.
- **iPhone**: Do đổi định danh gói (`com.local.hanustudentdashboard`, tên hiển thị thu gọn trên màn hình chính là **Dashboard**), ứng dụng cài song song như ứng dụng mới; hãy đăng nhập lại Đồng bộ Đám mây (E2EE) hoặc xuất/nhập tệp `store.json` để đưa dữ liệu sang.

## Ký và cài đặt tệp `.ipa` lên iPhone

### Cài đặt và cập nhật qua nguồn IPA (LCSign, Feather, AltStore, SideStore, ESign...)

Bạn có thể thêm nguồn ứng dụng dùng chung (chuẩn AltStore v2 mở rộng kèm `META` và `appPermissions`) để tự nhận các bản phát hành `.ipa` mới nhất trên iPhone/iPad:

- **Kênh ổn định (Stable)**: `https://raw.githubusercontent.com/hobk-116/hanu-grade-calculator/main/source.json`
- **Kênh thử nghiệm (Beta)**: `https://raw.githubusercontent.com/hobk-116/hanu-grade-calculator/main/source-beta.json`

Cách dùng nhanh theo từng công cụ:

- **LCSign (`https://www.sign.lc/`)**: sao chép link nguồn để dán vào mục nguồn ứng dụng trong LCSign, hoặc tải tệp `.ipa` từ trang phát hành rồi mở/chia sẻ sang LCSign để ký và cài đặt.
- **Feather, AltStore, SideStore**: có thể thêm nhanh 1 chạm từ **Cài đặt > Cập nhật** ngay trong ứng dụng iOS (tự khớp với công tắc **Nhận bản thử nghiệm (Beta)**), hoặc dán link trực tiếp vào mục Sources của ứng dụng.
- **ESign, KSign, GBox, Scarlet, LiveContainer**: dán trực tiếp link nguồn JSON vào mục Nguồn / Repo trong ứng dụng.

### Ký thủ công tệp `.ipa`

Tệp xuất ra tại `build/HANUStudentDashboard-<phiên-bản>-unsigned.ipa` chưa ký mã để bạn tự ký bằng chứng chỉ sẵn có:

1. Ký trực tiếp bằng công cụ trên iPhone hoặc máy tính như LCSign (`https://www.sign.lc/`), Feather, ESign, KSign, Sideloadly, SideStore hoặc AltStore bằng cách nạp tệp `build/HANUStudentDashboard-<phiên-bản>-unsigned.ipa`, chọn chứng chỉ `.p12` cùng `.mobileprovision` (hoặc tài khoản Apple ID) rồi cài đặt.
2. Ký bằng Xcode: mở `GradeCalculatorIOS.xcodeproj`, chọn target `GradeCalculatorIOS`, vào mục Signing & Capabilities để chọn Team của bạn, cắm iPhone rồi nhấn Run.
3. Ký bằng dòng lệnh trên Mac (khi đã nhập chứng chỉ vào Keychain và có tệp `embedded.mobileprovision`): giải nén `.ipa`, chép hồ sơ vào `Payload/HANU Student Dashboard.app/embedded.mobileprovision`, chạy `codesign -f -s "<Tên chứng chỉ>" --entitlements entitlements.plist "Payload/HANU Student Dashboard.app"` rồi nén lại thư mục `Payload` thành tệp `.ipa` đã ký.

## Giấy phép

Dự án phát hành theo giấy phép MIT. Xem chi tiết tại [LICENSE](LICENSE).
