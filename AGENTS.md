# Chỉ dẫn cho agent

## Bắt đầu mỗi tác vụ

- Đọc file này và [APP-MAP.md](APP-MAP.md) trước khi làm việc; chỉ đọc thêm [README.md](README.md), [CHANGELOG.md](CHANGELOG.md) hoặc `Package.swift` khi tác vụ liên quan đến tài liệu, cài đặt, phát hành hoặc cấu hình gói. Tuân thủ chỉ dẫn có thẩm quyền cao hơn và quy tắc môi trường đang sử dụng.
- Tra cứu [APP-MAP.md](APP-MAP.md) để đi thẳng tới file sở hữu UI, Core, Worker và Tests tương ứng thay vì quét toàn repo; cập nhật lại `APP-MAP.md` (và chạy `./scripts/check_app_map.sh`) khi thêm, đổi tên hoặc xóa màn hình, điều khiển UI hay module chính.
- Chỉ thực hiện thay đổi khi người dùng trực tiếp yêu cầu; câu hỏi chỉ cần trả lời. Nếu ý định chưa rõ, hỏi lại trước khi hành động.
- Viết mọi câu trả lời cho người dùng, tài liệu dự án và thông điệp commit (tiêu đề lẫn nội dung) bằng tiếng Việt, ngắn gọn và rõ ràng. Giữ nguyên tên riêng, định danh mã, lệnh và thuật ngữ kỹ thuật khi cần. Không dùng dấu gạch ngang dài.
- Nêu giả định, chỉ ra điểm chưa rõ và hỏi khi cần. Chọn giải pháp đơn giản, chỉ sửa phần liên quan và giữ nguyên thay đổi có sẵn.

## Nghiệp vụ lõi và dữ liệu

- `Sources/GradeCalculatorCore` là nguồn quy tắc tính toán duy nhất cho cả macOS và iOS. Mọi thay đổi công thức tính điểm, quy đổi GPA hệ 4, quy tắc chuyên cần/lịch biểu hoặc cơ chế lưu trữ phải nằm trong module này kèm kiểm thử đơn vị trong `Tests/GradeCalculatorTests`.
- Giữ nguyên ba chế độ tính điểm (Mặc định, Gamify hỗ trợ 1 chữ số thập phân cho cả điểm và XP, Custom) cùng thang quy đổi điểm chữ và GPA hệ 4 hiện hành trừ khi người dùng yêu cầu đổi. Ghi điểm và điểm danh là 2 tính năng hoàn toàn độc lập: trạng thái điểm danh không bao giờ tự tính hay tác động đến đầu điểm Chuyên cần hoặc GPA.
- Mọi đầu điểm thành phần, điểm tổng kết môn và điểm quy đổi Gamify khi tính toán luôn được làm tròn đến 1 chữ số thập phân theo quy tắc nửa lên (`< 0.05` làm tròn xuống, `>= 0.05` làm tròn lên, ví dụ `4.95 -> 5.0 -> Đạt`) trước khi nhân hệ số, quy đổi điểm chữ và tính GPA; giá trị người dùng nhập ở ô điểm thành phần vẫn giữ nguyên không tự sửa khi lưu.
- Bảo toàn tương thích ngược với tệp `store.json` hiện có (`~/Library/Application Support/HANUStudentDashboard/store.json` trên Mac, tự sao chép 1 lần từ `GradeCalculator/store.json` cũ nếu chưa có tệp mới). Khi thêm trường mới vào mô hình, luôn dùng `decodeIfPresent` với giá trị mặc định an toàn; không tự ý ghi đè khi tệp bị lỗi đọc.
- Không đưa dữ liệu điểm cá nhân (`store.json`), bí mật, token, file `.env` hay chứng chỉ ký (`.p12`, `.mobileprovision`) vào kho Git. Dùng dữ liệu giả khi viết kiểm thử.

## Giao diện SwiftUI

- Tuân thủ Apple Human Interface Guidelines trên từng nền tảng: dùng SwiftUI thuần, kiểu chữ hệ thống, `monospacedDigit()` cho mọi con số, lưới khoảng cách 8pt trong `DesignTokens`, biểu tượng SF Symbols (không dùng emoji làm icon), và hỗ trợ chế độ Sáng/Tối tự động.
- Không tạo giao diện rườm rà kiểu thẻ lồng thẻ, dải màu tím xanh hoặc thành phần trang trí không mang thông tin.
- Giữ mã tuân thủ Swift 6 (`Sendable`, `@MainActor`), tránh xung đột truy cập `inout` đồng thời trên `GradeStore`, và dùng biên dịch có điều kiện (`#if canImport(AppKit)` / `#elseif canImport(UIKit)`) cho mã chia sẻ giữa macOS và iOS.

## Sửa đổi, tài liệu và xác minh

- Trước khi sửa, đọc mã nguồn hiện tại và chốt phạm vi, giả định cùng tiêu chí kiểm tra. Không thêm tính năng, phụ thuộc hoặc cấu hình ngoài yêu cầu.
- Chủ động cập nhật `CHANGELOG.md` ngay khi có thay đổi chức năng, giao diện hoặc sửa lỗi đáng kể, không đợi người dùng phải yêu cầu. Ghi theo chuẩn phiên bản: đặt các thay đổi mới chưa gắn phiên bản ở mục `Chưa phát hành` trên cùng (hoặc vào mục phiên bản đang phát triển nếu đã có), và nhóm các thay đổi đã gắn phiên bản từ mới đến cũ (bản đầu tiên là `0.1.0`).
- Luôn chạy kiểm tra phù hợp sau khi sửa đổi: `swift test` cho phần lõi, `./scripts/build_app.sh` khi chạm vào ứng dụng macOS, và kịch bản đóng gói iOS khi chạm vào phần iOS.
- Khi build để chạy thử hoặc mở ứng dụng macOS, luôn đóng gói qua `./scripts/build_app.sh` (giữ cờ `-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$MACOS_SDK_VERSION"` theo macOS SDK hiện tại) và mở bundle `build/HANU Student Dashboard.app`. Không chạy trực tiếp binary từ `swift build` vì thiếu SDK platform version và `Info.plist`, khiến giao diện bị fallback về kiểu macOS cũ.
- Báo rõ đã làm gì, đã chạy phép kiểm nào kèm kết quả thực tế, và phần nào chưa xác minh. Không coi kiểm tra đề xuất là kiểm tra đã chạy.
- Với sửa đổi lớn hoặc khi nhiều agent cùng làm việc, phân chia phạm vi rõ ràng và giữ nguyên thay đổi của nhau. Không tự thực hiện thao tác phá hủy khi chưa được phép.

## Chỉ dẫn môi trường

Khi làm việc trên máy của chủ dự án, đọc và tuân thủ các tệp quy tắc môi trường hiện có (như `~/.gemini/AGENTS.md` hoặc `~/.codex/AGENTS.md`) nếu có thể truy cập. Các đường dẫn cá nhân này có thể không tồn tại ở môi trường khác; khi đó không giả định đã đọc và không sao chép cấu hình riêng vào kho mã nguồn.
