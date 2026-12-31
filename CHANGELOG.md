# Lịch sử thay đổi

Tài liệu này ghi nhận các thay đổi đáng chú ý của dự án theo quy ước phiên bản (Semantic Versioning). Các thay đổi mới chưa gắn số phiên bản luôn đặt trong mục `Chưa phát hành` ở trên cùng.

## [0.3.0-rc.1] - 2026-12-31

### Đã thêm

- **Bộ 116 biểu tượng SF Giant đa nền tảng (macOS và iOS/iPadOS)**: Tích hợp 116 biểu tượng vector sắc nét cho điểm nhấn giao diện (Notion, Lịch tuần, Sự kiện nhiều ngày, Sổ tay, Hồ sơ sinh viên, Tiến độ, Lỗi đồng bộ, 4 chiều sắp xếp), tự động nhận diện logo liên kết trong Sổ tay (`GitHub`, `GitLab`, `Figma`, `Discord`, `Slack`, `YouTube`, `OpenAI`, `Claude`, `Notion`), bổ sung 92 biểu tượng môn học kèm thanh lọc nguồn (`Tất cả | SF Giant | Hệ thống`) trong Bộ chọn biểu tượng và nâng cấp luật gợi ý tự động theo mã môn và tên môn trọn bộ CTĐT FIT.HTTT cho các môn chưa chọn thủ công.
- **Sắp xếp môn học Tên Z đến A (macOS và iOS/iPadOS)**: Bổ sung kiểu sắp xếp giảm dần theo tên trong menu sắp xếp ở Tổng quan kỳ kèm bộ 4 biểu tượng chiều sắp xếp.
- **Nguồn IPA dùng chung (kênh Ổn định và Beta)**: Thiết lập 2 tệp nguồn chuẩn AltStore v2 mở rộng (`source.json` và `source-beta.json`) kèm khối `META`, `appPermissions` và biểu tượng ứng dụng tĩnh, tương thích LCSign (`sign.lc`), Feather, AltStore, SideStore, ESign, KSign, GBox, Scarlet và LiveContainer; tự động cập nhật trong quy trình đóng gói phát hành khi có `.ipa`, và bổ sung thao tác mở nhanh hoặc sao chép link nguồn trong **Cài đặt > Cập nhật** trên iOS/iPadOS.

### Đã thay đổi

- **Điều hướng và tab Học kỳ gọn trên iPadOS**: Khóa thanh tab trên iPad đúng 4 tab chính (`Tổng quan | Lịch biểu | Học kỳ | Cài đặt`), loại bỏ mục học kỳ trùng lặp ở thanh bên để không sinh tab thứ 5, và mở thẳng bố cục 2 cột Master-Detail khi vào tab Học kỳ trên màn hình iPad rộng (ẩn nút chuyển chế độ thừa trong khi vẫn giữ chế độ 1 cột trên iPhone và iPad chia màn hình hẹp).

- **Tăng tốc kiểm tra và thông báo cập nhật (macOS và iOS/iPadOS)**: Hiển thị ngay bản cập nhật đã lưu khi mở ứng dụng, giảm chu kỳ tự động kiểm tra với `ETag` (304 Not Modified), tự kiểm tra lại khi quay lại ứng dụng, khi đổi kênh Beta, khi máy tỉnh giấc (macOS) và định kỳ mỗi 15 phút khi đang mở, đồng thời tải song song thông tin phát hành.
- **Thẻ phiên bản mới trong Cài đặt Cập nhật (macOS và iOS/iPadOS)**: Đưa cụm nút thao tác lên phần trên ngay dưới thông tin phiên bản và dung lượng gói trước phần ghi chú thay đổi; trên macOS cuộn trực tiếp cùng tab thay vì cuộn lồng nhau và chỉ đặt liên kết **Mở trang Release** ở dưới cùng.

## [0.3.0-beta.7] - 2026-12-30

### Đã thêm

- **Chạm lại tab đang chọn (iOS)**: Chạm lần 1 quay về màn hình gốc của tab; chạm lần 2 cuộn mượt lên đầu trang (khôi phục tiêu đề lớn ở Tổng quan) hoặc nhảy về Hôm nay ở Lịch biểu mà không mất bộ lọc hay mức thu phóng.
- **Liên kết mở trang phát hành (macOS)**: Bổ sung nút **Mở trang Release** trong các trạng thái cập nhật ở Cài đặt macOS.

### Đã thay đổi

- **Tối ưu hiệu năng cuộn ngang và thu phóng lịch tuần dạng lưới giờ (macOS và iOS)**: Chuyển vẽ nền lưới ngày, vạch phân cách và vạch giờ hiện tại sang lớp GPU, thay dải **Cả ngày** sang thành phần gốc có tái sử dụng kèm chỉ mục tối ưu, áp dụng nạp thẻ cuốn chiếu theo khung hình và tối ưu thu phóng pinch trên macOS.
- **Chuẩn hóa thanh điều hướng và thanh công cụ (iOS)**: Cố định thanh điều hướng đáy mặc định trên cả 4 tab và giữ xuyên suốt khi vào **Chi tiết môn học** để loại bỏ hiện tượng biến mất, bật nảy khi vuốt quay lại. Đồng bộ tiêu đề tab đầu thành **Tổng quan**, chuyển ô tìm kiếm ở **Học kỳ** sang tự thu gọn, đưa thanh chuyển **Học kỳ này | Tất cả kỳ** cuộn cùng nội dung và gom nút quản lý kỳ về một thanh công cụ thống nhất.
- **Lưới giờ tràn sau thanh đáy (iOS)**: Cho lưới giờ Lịch biểu chạy tràn xuống phía sau thanh điều hướng kính mờ, đồng thời khi thu nhỏ tối đa vẫn giữ trọn khung `00:00` đến `24:00` gọn phía trên thanh đáy.
- **Gọn mục Tuần này trên Tổng quan (macOS và iOS)**: Đổi tên "Phần còn lại của tuần" thành **Tuần này**, tính đến hết Chủ nhật (trước 00:00 Thứ Hai tuần sau), kèm khoảng thứ gọn cạnh tiêu đề (như `T6 – CN`) và tự ẩn thẻ khi không có thêm sự kiện nào đến hết tuần.

### Đã sửa

- **Sự kiện cả ngày trên Lịch biểu (macOS)**: Sửa lỗi nhấp vào khe hẹp phía trên/dưới dải **Cả ngày** không mở khung tạo nhanh, chỉnh lại vị trí hiển thị của popup tạo sự kiện cả ngày, căn giữa tự động nhãn **Cả ngày** và giảm khựng khi cuộn qua đoạn nhiều dòng sự kiện cả ngày.

## [0.3.0-beta.6] - 2026-12-22

### Đã thêm

- Hiển thị trạng thái đồng bộ, thay đổi chờ tải và cảnh báo dữ liệu vượt 2 MB trên macOS và iOS.
- Giữ thay đổi khi ngoại tuyến, hỗ trợ thử lại và nhắc đăng nhập khi phiên hết hạn.

### Đã thay đổi

- **Cải thiện thanh công cụ Lịch biểu (macOS)**: Thiết kế lại các nút chọn chế độ xem theo phong cách trung tính gọn gàng, tự động bố trí lại 3 mức theo độ rộng cửa sổ và chuyển các nút lọc loại sự kiện (trừ **Tất cả**) sang biểu tượng kèm gợi ý khi không đủ chỗ trên một dòng.
- **Đồng nhất nền và tương phản Lịch biểu (iOS)**: Đưa hàng thứ, dải **Cả ngày** và lưới giờ về cùng một mặt nền phẳng kèm đường kẻ mảnh ngăn với cụm điều khiển phía trên, đồng thời tiết chế màu nhấn ở nút **Hôm nay** và **1N / 3N** để rõ ràng ở cả chế độ Sáng và Tối.

### Đã sửa

- Sửa lỗi phím mũi tên trái/phải không chuyển tuần hoặc tháng được trong Lịch biểu trên macOS.
- Bảo vệ dữ liệu khi lưu bản tải về thất bại, khi chỉnh sửa trong lúc tải và khi dữ liệu đồng bộ vượt giới hạn 2 MB.

## [0.3.0-beta.5] - 2026-12-21

### Đã thêm

- **Kéo thả dời giờ và chỉnh độ dài trên lưới giờ theo mốc 5 phút (macOS)**: Hỗ trợ kéo sự kiện sang giờ hoặc ngày khác, tự cuộn sát mép trái/phải, nhấn `Esc` để hủy kéo, và kéo mép dưới (tối thiểu 15 phút) để đổi độ dài theo mốc 5 phút phù hợp giờ học lẻ của HANU; mỗi thao tác thả tay gộp thành 1 bước Hoàn tác.
- **Phím tắt điều hướng lịch (macOS)**: Khi đang ở Lịch biểu và không nhập chữ hay mở cửa sổ con, hỗ trợ `T` (Hôm nay), `←`/`→` (lùi/tiến tuần hoặc tháng), `1`/`2`/`3` (Tuần/Tháng/Danh sách), và `⌘+`/`⌘-`/`⌘0` (thu phóng trục giờ).
- **Sự kiện cả ngày và quản lý Ngày nghỉ lễ/Tết (macOS và iOS)**: Bổ sung thanh sự kiện cả ngày nhiều ngày kiểu Notion Calendar ngay trên dải **Cả ngày** luôn hiển thị, cùng cờ đánh dấu **Ngày nghỉ lễ / Tết** (đồng bộ 2 chiều và 3 chiều, tương thích ngược dữ liệu cũ). Menu `+` tách thành **Sự kiện theo môn** và **Sự kiện cả ngày / Nghỉ lễ**. Trên macOS có thể nhấp hoặc kéo ngang trên dải **Cả ngày** để tạo nhanh; trên iOS chạm ô trống để tạo nhanh. Khi lưu kỳ nghỉ trùng buổi học đã có, ứng dụng hỏi gợi ý dời các chuỗi buổi bị trùng thoát khỏi kỳ nghỉ trong 1 bước Hoàn tác.
- **Đổi lịch học hàng loạt và Dời sang tuần sau +1 tuần (macOS và iOS)**: Khi sửa giờ, ca hoặc phòng của buổi Lý thuyết/Thực hành có các buổi cùng loại phía sau, ứng dụng hỏi áp dụng **Chỉ buổi này** hay **Buổi này và N buổi sau** (bảo toàn điểm danh, ghi chú và tiêu đề các buổi sau). Bổ sung thao tác **Dời sang tuần sau (+1 tuần)…** ở Lịch biểu và Chi tiết môn, tự động né các Ngày nghỉ lễ/Tết và không để các buổi đè lên nhau; sinh lịch định kỳ cũng tự bỏ qua ngày nghỉ lễ/Tết để sinh đủ số buổi.

### Đã thay đổi

- **Tăng tốc tải và cuộn lưới giờ Lịch biểu (macOS và iOS)**: Chuyển thẻ sự kiện lưới giờ sang giao diện gốc có bộ tái sử dụng khi cuộn, dựng lười menu ngữ cảnh khi bấm chuột phải (menu hệ thống trên macOS) hoặc nhấn giữ (iOS), tiền tính chuỗi giờ hiển thị, bỏ tính đúp chỉ mục và chỉ dựng dữ liệu nhóm ngày khi mở chế độ Tháng/Danh sách/Dạng thẻ. Ưu tiên hiện ngay các cột đang thấy trước khi nạp đệm hai bên và bỏ qua dựng lại thừa dải **Cả ngày** khi nội dung không đổi.
- **Nâng cấp Bảng điều khiển (macOS và iOS)**: Mục **Cần cập nhật trạng thái** gộp thêm checklist con chưa tích đã quá hạn (kể cả của deadline đã nộp) và thu gọn tối đa 5 dòng kèm nút **Xem tất cả / Thu gọn**. Thẻ **Deadline & Lịch thi** bổ sung nút chuyển gọn **Mốc hạn** / **Việc (N)** khi có việc sắp tới, cho phép tích trực tiếp tối đa 3 việc dưới từng mốc hạn (có nút mở rộng) hoặc xem danh sách phẳng theo hạn gần nhất.
- **Cuộn lịch tuần vô hạn, nạp buổi học theo sau và khóa cứng trục cuộn (macOS và iOS)**: Bỏ giới hạn vùng đệm 7 ngày khi cuộn ngang chế độ Tuần dạng lưới giờ để vuốt liên tiếp hoặc giữ `Shift + cuộn` mượt mà không bị chặn. Chỉ mục sự kiện theo ngày được dựng một lần khi dữ liệu hoặc bộ lọc thay đổi; trong lúc đang cuộn nhanh chỉ trượt lưới giờ và tiêu đề ngày (tái sử dụng view), giữ ổn định chiều cao dải **Cả ngày**, rồi nạp buổi học và cập nhật thanh tiêu đề ngay khi cuộn dừng hoặc tạm nghỉ. Đồng thời khóa cứng từng thao tác cuộn chỉ đi ngang hoặc dọc, không cuộn chéo tự do.

## [0.3.0-beta.4] - 2026-12-20

### Đã thêm

- **Kênh cập nhật thử nghiệm (Beta) (macOS và iOS)**: Thêm tùy chọn **Nhận bản cập nhật thử nghiệm (Beta)** trong Cài đặt (tự động bật khi đang dùng bản Beta), cho phép kiểm tra và tải các bản pre-release từ danh sách phát hành GitHub thay vì chỉ nhận bản chính thức.

### Đã thay đổi

- **Hiển thị đầy đủ 24 mốc giờ trên lưới giờ (macOS và iOS)**: Mở rộng khung giờ mặc định của chế độ xem Tuần dạng lưới giờ từ `05:00 - 23:00` sang `00:00 - 24:00` để luôn thấy toàn bộ các mốc giờ trong ngày.
- **Thu nhỏ lưới giờ vừa khít khung nhìn (macOS và iOS)**: Tính động giới hạn thu nhỏ tối thiểu theo chiều cao khung nhìn (kèm bộ đệm trên/dưới hiện có và ngưỡng sàn an toàn) để thao tác pinch hoặc `Command + cuộn` thu gọn được trọn bộ 24 giờ trên màn hình.
- **Chuẩn hóa đơn vị điểm Gamify thành `EXP` (macOS và iOS)**: Thống nhất toàn bộ chuỗi hiển thị, gợi ý mục tiêu, thông báo kiểm tra hợp lệ và nhãn trợ năng từ `XP`/`exp` sang `EXP`, giữ nguyên cấu trúc dữ liệu lưu trữ.
- **Tối ưu mật độ chữ và luật rút gọn/mở rộng thẻ sự kiện lưới giờ (macOS và iOS)**: Tính động cỡ chữ, khoảng đệm và số dòng tiêu đề (`1` đến `6` dòng) theo kích thước thực tế; trên iOS tự chuyển 3 mức hiển thị theo bề rộng và chiều cao khối (`alias` khi hẹp/thấp, `alias` + tên rút gọn ở chế độ 3 ngày thu nhỏ, và tự mở rộng sang tên đầy đủ cùng phòng học ngang hàng giờ khi phóng to hoặc ở chế độ 1 ngày).
- **Thay thế dấu phân tách `•` và `·` trong giao diện (macOS và iOS)**: Thay các dấu chấm giữa dòng bằng vạch ngăn màu gọn đồng bộ với thẻ sự kiện (hoặc dấu phẩy đối với chuỗi văn bản thuần).

### Đã sửa

- **Cập nhật macOS** hủy lượt tải và bỏ gói đã chuẩn bị khi đổi kênh. Trước khi cài, kiểm tra lại phiên bản, số build và kênh để tránh cài nhầm bản đã tải trước đó.
- **Quét QR trên iOS** cập nhật biểu tượng theo trạng thái đèn pin mà camera trả về khi thao tác thất bại. Người dùng có thể thử lại ngay.
- **Dọn dữ liệu hết hạn trên Worker** mỗi giờ, tối đa 1.000 bản ghi mỗi bảng cho phiên đăng nhập, yêu cầu xác minh và mã liên kết. Đã áp dụng `0002_expiry_indexes.sql` và triển khai trên Cloudflare. Lượt Cron lúc 00:00 ngày 20/12/2026 (giờ Việt Nam) đã dọn 4 mã liên kết hết hạn.
- **Sổ tay** giữ các trường vừa được cập nhật khi sửa một trường khác trên macOS và iOS.
- **Cài đặt macOS** giữ nháp hồ sơ và ca học khi đổi mục, nhận dữ liệu mới ở các trường chưa sửa và chặn lưu preset khi ô số còn lỗi. Nếu cùng một trường thay đổi ở cả hai nơi, ưu tiên bản nháp khi lưu.
- **Hoàn tác trên macOS** cho phép dùng Command+Z khi trình soạn văn bản có lịch sử riêng dù chưa có thay đổi điểm. Menu Hoàn tác tự tắt khi cả hai lịch sử đều trống.
- **Đồng bộ** hiển thị lỗi xác nhận ngay trong cửa sổ 2FA và cập nhật lại quyền camera khi quay về màn quét iOS.
- **Bảo vệ dữ liệu** khi nhập JSON, gộp thay đổi trong lúc đồng bộ và chuyển thông tin đăng nhập sang kho mới. Báo lỗi nếu thiếu phiên để gửi yêu cầu xóa dữ liệu đám mây.
- **Lịch học** giữ các buổi Notion trùng tên khác giờ, giữ nội dung khi mở rộng trình sửa nhanh trên macOS, khôi phục mức thu nhỏ theo khung nhìn và tránh ghi lại buổi học không đổi.
- **Chuyên cần iOS** dùng số buổi thực hành để tính tổng Tut, kể cả khi số buổi lý thuyết lớn hơn.
- **Môn học** giữ biểu tượng khi gộp thay đổi độc lập, thống nhất giới hạn mô phỏng EXP và phân biệt điểm 0 với môn chưa nhập điểm trên iOS.
- **Cập nhật ứng dụng** bỏ kết quả từ kênh cũ, tách thứ tự phiên bản khỏi điều kiện đề xuất cập nhật và kiểm tra gói khi tạo manifest. Chỉ dùng manifest và gói delta suy ra từ tên tệp khi phiên bản đích khớp với tag, kể cả hậu tố Beta. Trên macOS, chỉ chọn bản vá Delta có phiên bản nguồn khớp đầy đủ với bản đang chạy, tránh chọn nhầm giữa bản chính thức và các bản Beta.
- **iOS** sửa nhãn tiếng Anh ở tổng quan học kỳ và dừng cấu hình đèn khi không khóa được camera.

## [0.3.0-beta.3] - 2026-12-18

### Đã thêm

- **Biểu tượng SF Symbol cho từng môn học (macOS và iOS)**: Bổ sung danh mục 144 SF Symbols chia thành 6 nhóm (CNTT & Kỹ thuật, Toán & Khoa học, Kinh doanh & Xã hội, Ngôn ngữ & Sáng tạo, Thể chất & Sức khỏe, Khác), tự động gợi ý biểu tượng theo tên môn và cho phép chọn hoặc đặt lại nhanh ngay trên trang chi tiết môn, thẻ môn học, danh sách học kỳ và thanh bên macOS.

### Đã thay đổi

- **Rút gọn tiêu đề sự kiện khi môn đã có Alias (iOS)**: Tự động lược bỏ tên môn lặp lại và cặp ngoặc bao ngoài trên các thẻ ở tab Tổng quan và chế độ Danh sách Lịch biểu để hiển thị rõ chi tiết buổi học và hạn nộp, vẫn giữ nguyên tên đầy đủ trong dữ liệu gốc.
- **Tách mục Học kỳ hiện tại và Lưu trữ trên thanh bên macOS**: Chia danh sách học kỳ trên thanh bên thành **Học kỳ hiện tại** (gồm kỳ đang diễn ra và kỳ sắp tới, có chấm tròn đánh dấu kỳ hiện tại) và **Lưu trữ** (các kỳ đã kết thúc, mới nhất lên đầu), đồng thời lược bỏ dòng ngày tháng và biểu tượng lặp lại để thanh bên gọn hơn.

### Đã sửa

- **Đồng bộ kích thước nút cập nhật trạng thái trên Bảng điều khiển (iOS)**: Loại bỏ phần đệm dọc dư thừa trên các nút hành động chính (`Có mặt`, `Đã nộp`, `Đã thi`) để các nút cùng hàng có độ dày và chiều cao đồng nhất.

## [0.3.0-beta.2] - 2026-12-17

### Đã thêm

- **View lịch tuần theo lưới giờ kiểu Notion Calendar (macOS và iOS)**: Thay thế mặc định chế độ xem Tuần bằng lưới thời gian theo giờ (`05:00 - 23:00`, tự mở rộng khi có sự kiện ngoài khung giờ) kèm dải sự kiện cả ngày, đường chỉ thời gian hiện tại, tự chia cột khi trùng giờ và nút chuyển nhanh giữa **Lưới giờ** và **Dạng thẻ** cũ. Hỗ trợ nhấn khối để sửa hoặc mở popup nổi gọn bên trái/phải (macOS, có nút mở rộng sang biểu mẫu đầy đủ), nhấn giữ/chuột phải để đổi trạng thái nhanh, kéo chuột hoặc nhấn đúp ô trống (macOS) / chạm ô trống (iOS) để tạo sự kiện làm tròn theo mốc `00, 15, 30, 45` phút; hỗ trợ thu phóng trục giờ bằng pinch (macOS/iOS) hoặc `Command + cuộn` (macOS), trượt ngày bằng `Shift + cuộn` (macOS) hoặc vuốt ngang 1/3 ngày (iOS, cuộn/vuốt nhanh nhảy tối đa 1 tuần), cùng bộ chọn giờ dạng wheel trong lịch popover macOS.
- **Đánh dấu vắng không trừ chuyên cần**: Bổ sung tùy chọn `Không trừ CC` khi chọn vắng có phép hoặc vắng không phép, giúp theo dõi buổi nghỉ hợp lệ mà không làm giảm số buổi được phép vắng.
- **Trạng thái Nộp muộn cho Deadline**: Thêm tùy chọn **Nộp muộn** trên Bảng điều khiển, Lịch biểu, chi tiết môn học và hỗ trợ ánh xạ tự động khi nhập dữ liệu từ Notion.
- **Đổi trạng thái ngay trên Bảng điều khiển**: Cho phép bấm trực tiếp vào pill trạng thái ở các sự kiện trên Bảng điều khiển (macOS và iPhone) để cập nhật điểm danh, nộp bài hoặc trạng thái thi qua menu nhanh.

### Đã thay đổi

- **Cuộn ngang lưới giờ macOS mượt theo hướng iOS**: Dự phóng thẳng vận tốc vuốt trên trackpad về cột ngày đích ngay khi nhấc tay và hãm mượt liên tục bằng nhịp đồng bộ màn hình thay cho kiểu trôi tự do rồi mới giật làm tròn; hỗ trợ vuốt chồng giữa chừng và chuyển ngày mượt khi giữ `Shift + cuộn`.
- **Đường kẻ lưới mảnh đồng nhất và khối sự kiện mờ đục hoàn toàn (macOS và iOS)**: Bỏ các vạch chia 30 phút và đường kẻ trên hàng tiêu đề thứ, thống nhất một độ mảnh và sắc độ nhẹ cho toàn bộ đường kẻ dọc, ngang theo nền Sáng/Tối; phủ nền mờ đục 100% cho khối sự kiện và nhãn cả ngày để đường lưới không lộ xuyên qua khối lịch.
- **Lịch Tháng toàn khung kiểu Notion Calendar và Apple Calendar (macOS)**: Bỏ khung chi tiết ngày bên cạnh để lịch Tháng mở rộng toàn bộ chiều ngang và chiều cao khung nhìn, hiển thị đầy đủ các ngày trong tuần kèm thẻ sự kiện trực tiếp trong từng ô ngày, làm nổi bật ngày hôm nay và gộp nút xem thêm khi một ngày có nhiều sự kiện.
- **Đồng bộ tiêu đề thứ giữa chế độ Tuần và Tháng (macOS)**: Căn giữa chính xác số ngày trong vòng tròn đỏ và giữ cùng một đường baseline cho hàng tiêu đề thứ ở chế độ **Tuần**, đồng thời đồng bộ chiều cao, nền, nhãn thứ và màu sắc cho hàng tiêu đề thứ của chế độ **Tháng**.
- **Tự cuộn và tô đỏ ngày mục tiêu trong Danh sách (macOS và iOS)**: Khi mở chế độ **Danh sách**, khung nhìn tự động cuộn thẳng tới ngày hôm nay (hoặc sang ngày kế tiếp có lịch nếu toàn bộ sự kiện trong ngày hôm nay đã kết thúc) và tô đỏ tiêu đề của chính ngày mục tiêu đó.
- **Đồng nhất giao diện 3 chế độ Lịch biểu (macOS và iOS)**: Hợp nhất thanh điều khiển trên cùng cho cả **Tuần**, **Tháng** và **Danh sách** để chuyển chế độ không bị nhảy bố cục; cố định tiêu đề thanh điều hướng iPhone dạng gọn, bỏ tiêu đề tháng trùng lặp trên iOS, sửa lỗi viết hoa nhầm chữ `năm` trong tiêu đề tháng macOS và bổ sung nút **Hôm nay** cùng bộ đếm sự kiện cho **Danh sách**.
- **Tinh gọn thẻ chỉ số trên Bảng điều khiển (macOS và iOS)**: Giữ nguyên biểu tượng phân loại, đồng bộ chiều cao 4 thẻ chỉ số và rút gọn nhãn hiển thị, lược bỏ các dòng chữ giải thích dư thừa.
- **Ẩn chuyên cần cho môn đã hoàn tất hoặc chưa đạt**: Tự động ẩn dòng trạng thái chuyên cần trên thẻ môn học (macOS và iPhone) khi môn đã ghi đủ toàn bộ đầu điểm hoặc đã đánh dấu hoàn tất Gamify.
- **Lọc gọn Cảnh báo chuyên cần**: Các môn đã ghi hết đầu điểm hoặc đã hoàn tất sẽ không còn xuất hiện trong mục **Cảnh báo chuyên cần** trên Bảng điều khiển và bộ lọc **Nguy cơ chuyên cần** của học kỳ.
- **Gọn giao diện iPhone & thẻ môn học**: Đổi nhãn tab đầu tiên trên thanh điều hướng iPhone thành **Tổng quan**, đổi nhãn chữ `Gamify` trên thẻ môn học (macOS và iOS) thành biểu tượng tay cầm chơi game, bổ sung nhãn rõ ràng cho biểu mẫu thông tin lớp học và tự động điền **Alias** từ 3 ký tự cuối của mã môn học.

### Đã sửa

- **Tăng tốc tải Danh sách và giảm lag Lưới giờ (macOS và iOS)**: Chuyển danh sách sự kiện sang tải lười theo phần hiển thị, tính trước bản đồ sự kiện theo ngày kèm định dạng thời gian dùng chung thay cho lọc lặp nhiều lần; thu gọn vùng vẽ lưới giờ về đúng kích thước khung nhìn, chỉ cập nhật đúng trục đang cuộn, gộp lưu độ cao giờ khi thu phóng và dùng mã phiên bản dữ liệu gọn nhẹ để tránh so sánh lại toàn bộ danh sách sự kiện.

### Đã gỡ bỏ

- **Đồng bộ GitHub Secret Gist**: Gỡ bỏ hoàn toàn tùy chọn đồng bộ GitHub Gist cũ khỏi macOS và iOS, sử dụng đồng bộ đám mây mã hóa đầu cuối (E2EE) làm phương thức đồng bộ chính thức.

### Tài liệu & Bảo trì

- **Bản đồ mã nguồn & tối ưu truy vấn cho agent**: Bổ sung bản đồ giao diện, lõi nghiệp vụ, Worker và kiểm thử để rút ngắn thao tác định vị mã nguồn, tinh gọn chỉ dẫn đọc tài liệu đầu phiên, thêm các mốc phân vùng trong các tệp mã dài và bổ sung script kiểm tra đường dẫn bản đồ.

## [0.3.0-beta.1] - 2026-12-16

### Đã thêm

- **Bảng điều khiển sinh viên (macOS và iPhone)**: Màn hình trung tâm hiển thị GPA kỳ hiện tại, tình trạng chuyên cần an toàn, hộp **Cần cập nhật trạng thái** (điểm danh, xác nhận nộp bài, xác nhận thi chỉ với 1 chạm), lịch **Hai ngày tới**, **Phần còn lại của tuần**, danh sách môn cần chú ý chuyên cần, và thẻ hướng dẫn thiết lập kỳ học đầu tiên khi mới cài ứng dụng trên iPhone.
- **Lịch biểu & Thời gian biểu Ca học HANU**: Màn hình Lịch biểu hỗ trợ xem theo Tuần, Tháng và Danh sách với bộ lọc riêng cho Lí thuyết, Thực hành, Deadline và Thi; tích hợp bảng giờ Ca 1 đến Ca 7 cho 4 hệ đào tạo HANU (hỗ trợ ca ghép `Ca 4-5`, `Ca 6-7`) cùng nút **Tự sinh buổi học cả kỳ** bảo toàn các buổi đã điểm danh và chỉnh sửa thủ công.
- **Theo dõi chuyên cần độc lập & Giả lập lịch**: Tách biệt hoàn toàn nghiệp vụ điểm danh với tính điểm (điểm danh không làm thay đổi đầu điểm Chuyên cần hay GPA), bổ sung mục **Giả lập lịch chuyên cần** để thử nghỉ thêm/muộn thêm buổi sắp tới mà không làm thay đổi dữ liệu thật.
- **Deadline có Checklist & Trạng thái Thi riêng**: Tự động tính trạng thái `Quá hạn` theo thời gian thực khi quá hạn chưa nộp, hỗ trợ checklist công việc con trực tiếp trên sự kiện và bộ trạng thái thi riêng (`Sắp thi`, `Đã thi`, `Vắng thi`).
- **Sổ tay môn học & Nhập dữ liệu từ Notion**: Thêm phân khu **Sổ tay** trong chi tiết môn (mã ghi danh sao chép 1 chạm, liên kết LMS/Drive/Tài liệu, nhóm/clan & thành viên, ghi chú) và công cụ nhập dữ liệu CSV/JSON từ Notion có xem trước trong Cài đặt.

### Đã thay đổi

- **Đổi tên & Biểu tượng mới**: Đổi tên hoàn toàn ứng dụng thành **HANU Student Dashboard** (tên hiển thị thu gọn trên màn hình chính iPhone là **Dashboard**), cập nhật bộ biểu tượng Liquid Glass nền trắng mặc định trên macOS, iPhone và Launch Screen. Dữ liệu macOS lưu tại `~/Library/Application Support/HANUStudentDashboard/store.json` (tự sao chép 1 lần từ thư mục `GradeCalculator` cũ nếu chưa có tệp mới); người dùng đăng nhập lại Đồng bộ Đám mây (E2EE) sau khi chuyển sang phiên bản `0.3.0`.
- **Kiến trúc giao diện macOS & iPhone**: Tổ chức chi tiết môn học thành 2 phân khu **Điểm & Lịch** và **Sổ tay** trên cả hai nền tảng; mở rộng Cài đặt chuẩn Apple HIG; nâng cấp giao diện iPhone lên 4 tab (Bảng điều khiển, Lịch biểu, Học kỳ, Cài đặt) với một ngăn xếp điều hướng thống nhất cho tab Học kỳ (hỗ trợ tìm kiếm trực tiếp ở cả `Học kỳ này` và `Tất cả kỳ`), đồng bộ bộ chọn ca học dạng menu và bộ chọn năm học dạng cuộn.
- **Chuẩn hóa trải nghiệm & Trợ năng**: Đồng nhất tên mục `Lịch biểu` trên cả macOS và iOS; áp dụng hiệu ứng mép cuộn mềm Liquid Glass trên macOS 26/27; hợp nhất thẻ môn học thành một nút duy nhất cho bàn phím và VoiceOver, ẩn nhãn chế độ dư trên thẻ mặc định/custom, hiển thị `-` thay cho `0,0` khi chưa nhập điểm, khử trùng lặp deadline quá hạn trên Bảng điều khiển, đồng bộ ngày khi chuyển tháng/tuần trên lịch và mở rộng vùng chạm tối thiểu `44×44pt` trên iOS.
- **Đồng bộ đa thiết bị**: Nâng cấp cơ chế gộp đồng bộ ba chiều và hai chiều để tách riêng khối điểm số, điểm danh/sự kiện, sổ tay, hồ sơ và lịch ca học, tránh ghi đè lẫn nhau khi chỉnh sửa đồng thời trên nhiều thiết bị.

## [0.2.3] - 2026-12-16

### Đã thay đổi

- Tự động sắp xếp danh sách học kỳ theo thời gian (năm học, ngày bắt đầu và thứ tự kỳ học, không xếp theo chữ cái) và bổ sung bộ chọn khoảng năm học trên cả macOS và iOS.
- Trên macOS, mặc định thu gọn tất cả các học kỳ ở thanh bên trừ học kỳ đang trong thời gian mở.
- Hiển thị đồng thời `TC đã học` và `TC đã tích lũy` (tính các môn đạt từ `D+` trở lên) trong thẻ GPA tích lũy trên cả macOS và iOS.
- Thiết kế lại giao diện Cài đặt theo chuẩn Apple Human Interface Guidelines: dùng `Form` phân nhóm chuẩn trên cả macOS và iOS cùng 2 lối vào chỉnh sửa Preset Mặc định và Preset Gamify kèm tóm tắt cấu hình hiện tại.

## [0.2.2] - 2026-12-16

### Đã thêm

- Hỗ trợ cơ chế học cải thiện/học lại khi tính GPA tích lũy: tự động loại bỏ các lần học thấp điểm hơn của môn học có cùng mã môn khỏi GPA tích lũy (vẫn giữ nguyên trong GPA học kỳ).
- Bổ sung tùy chọn `Không tính vào GPA` trong biểu mẫu chỉnh sửa môn học trên cả macOS và iOS để loại trừ môn học khỏi cả GPA học kỳ và GPA tích lũy.

## [0.2.1] - 2026-12-15

### Đã thêm

- Hỗ trợ hiển thị định dạng Markdown (tiêu đề, danh sách gạch đầu dòng, chữ đậm và mã nội tuyến) cho phần ghi chú phát hành trong màn hình Cập nhật ứng dụng trên cả macOS và iPhone.
- Khi cập nhật vượt qua nhiều phiên bản (từ bản patch, minor hoặc major cũ lên bản mới hơn), tổng hợp và phân biệt rõ changelog của từng phiên bản trung gian (`Patch` / `Minor` / `Major`) trong ô ghi chú cập nhật.

### Đã sửa

- Sửa lỗi ứng dụng macOS bị treo ở trạng thái `Đang cài đặt cập nhật…` khi nhấn khởi động lại từ hộp thoại cập nhật (đóng sheet và thoát tiến trình dứt khoát sau khi lưu dữ liệu).

## [0.2.0] - 2026-12-15

### Đã thêm

- Đồng bộ Đám mây Mã hóa Đầu cuối (E2EE) qua Cloudflare Workers + D1 trên cả macOS và iPhone: đăng nhập bằng Email và Mật khẩu, tùy chọn xác thực 2 lớp (2FA TOTP 6 số kèm 8 mã khôi phục dùng 1 lần) và quét/tạo mã QR liên kết nhanh thiết bị.
- Tự động đẩy thay đổi sau 0,6 giây và tự kiểm tra cập nhật mỗi 4 giây khi đang mở ứng dụng (tự dừng khi ẩn ứng dụng), hỗ trợ gộp ba chiều tôn trọng thao tác xóa khi phát sinh xung đột và giữ nguyên mục di chuyển dữ liệu từ GitHub Secret Gist cũ.
- Hỗ trợ song ngữ **Tiếng Việt** và **English** trên cả macOS và iOS: mặc định nhận diện theo ngôn ngữ hệ thống, cho phép chuyển đổi trực tiếp trong Cài đặt mà không thay đổi dữ liệu học kỳ/môn học, đồng thời tách riêng tên 6 bậc hạng Gamify theo từng ngôn ngữ.
- Hỗ trợ chạy trên macOS 14 (Sonoma) trở lên song song với iOS 17 trở lên, kèm biểu tượng ứng dụng tương thích cả các bản macOS cũ hơn và mới hơn.
- Hiển thị điểm chữ theo dải màu chuyển dần từ Đỏ (`F`, `D`) qua Vàng (`D+` đến `B`) đến Xanh (`B+` đến `A+`) cho các môn đã hoàn thành đủ đầu điểm trên cả macOS và iPhone (riêng Gamify giữ màu Rank).
- Bổ sung nút đánh dấu hoàn tất bên trong chi tiết môn Gamify trên cả macOS và iPhone; tự động đánh dấu hoàn tất khi học kỳ kết thúc (không áp dụng cho môn đã đạt điểm A) nhưng vẫn cho phép chỉnh sửa XP.

### Đã thay đổi

- Tất cả các thẻ điểm (GPA học kỳ hệ 4, trung bình hệ 10 và GPA tích lũy) chỉ tính trên các môn học đã hoàn tất (nhập đủ đầu điểm đối với Mặc định/Custom hoặc đã đánh dấu hoàn tất đối với Gamify).
- Với môn Gamify đạt điểm A nhưng chưa đánh dấu hoàn tất, hiển thị trạng thái màu vàng `Chưa hoàn tất` kèm pill điểm chữ/thang 4; đồng thời hiển thị pill điểm chữ/thang 4 cho mọi môn Gamify từ mốc qua môn (50 XP) trở lên.
- Thống nhất một bộ khung cố định cho các thẻ môn học trong Tổng quan kỳ / Học kỳ này (căn dưới dòng dãy điểm thành phần thẳng hàng với số điểm tổng kết, đưa pill điểm chữ/hệ 4 xuống dòng dưới đường kẻ ngang, bỏ đóng mở ngoặc điểm chữ, thu gọn chiều dọc thẻ trên macOS) và thống nhất nhãn bộ lọc `Chưa nhập xong` giữa Mac và iPhone.
- Bổ sung nút Hủy và đặt cặp nút Hủy/Xong gọn gàng cho cả Mặc định và Gamify trên iPhone (ẩn thanh tab dưới khi vào chi tiết môn để tránh đè nút).
- Chuyển đổi vị trí đầu điểm trên iPhone sang kéo thả trực tiếp như trên macOS, bỏ nút mũi tên lên/xuống.
- Cập nhật bảng màu mặc định của 6 bậc hạng Gamify theo bảng màu hiện tại (`#E0EEDF`, `#B59600`, `#FFDE00`, `#2CF5F7`, `#38F942`, `#EC3D30`).
- Giữ nguyên giá trị người dùng nhập tại ô điểm (ví dụ `5,56` không bị sửa lại khi nhập), và thực hiện làm tròn 1 chữ số thập phân ở tầng tính toán khi nhân hệ số và cộng điểm tổng kết.
- Gợi ý điểm cần đạt (qua môn, đạt A) tính dựa trên tổng kết sau khi làm tròn 1 chữ số thập phân và suy ra mức điểm gần nhất; tối ưu thuật toán tìm XP mục tiêu để phản hồi tức thì ngay cả với ngưỡng XP lớn.
- Cập nhật các nút cộng trừ XP trực tiếp nhanh thành `-5`, `-1`, `+1`, `+2`, `+3`, `+5` trên cả macOS và iPhone.
- Dùng dấu phẩy `,` (Tiếng Việt) hoặc dấu chấm `.` (English) theo ngôn ngữ hiển thị khi định dạng số điểm, đồng thời vẫn cho phép nhập cả `,` và `.`.
- Cải thiện trợ năng và độ mượt giao diện: mở rộng vùng chạm tối thiểu `44×44pt` cho nút xóa trong chi tiết môn trên iPhone, bổ sung nhãn đọc VoiceOver cho các nút biểu tượng, chuyển dòng đóng/mở kỳ học trên iPhone sang nút bấm chuẩn và tiết chế cập nhật tiến độ khi tải bản cập nhật macOS.

### Đã sửa

- Chấm dứt hoàn toàn tình trạng macOS Keychain hiện hộp thoại hỏi mật khẩu sau mỗi lần đóng gói hoặc cập nhật bằng cách chuyển kho lưu bí mật trên macOS sang tệp cục bộ riêng quyền `0600` được mã hóa AES-256-GCM theo định danh phần cứng máy Mac (iOS vẫn dùng Apple Keychain).
- Sửa thanh menu macOS hiển thị đúng theo ngôn ngữ đang chọn trong ứng dụng (`Tiếng Việt` / `English`) và bổ sung thư mục bản địa hóa khi đóng gói.
- Sửa thanh bộ lọc trên macOS bị lệch sang trái so với lưới thẻ điểm và danh sách môn học.
- Chuyển thao tác Keychain trên iOS và đọc/ghi đồng bộ sang luồng nền để tránh khựng giao diện lúc khởi động hay mở cài đặt; đồng thời lưu trữ và cập nhật token GitHub Gist an toàn hơn, không tự ý xóa token cũ khi lưu lỗi.
- Chống ghi đè dữ liệu người dùng vừa chỉnh sửa khi đang đồng bộ GitHub Gist; chặn chuyển tiếp token Gist sang tên miền ngoài danh sách tin cậy.
- Chống kiểm tra cập nhật tự động làm mất kết quả khi người dùng đang kiểm tra thủ công, dọn sạch thư mục tạm khi vá Delta thất bại và chỉ bỏ qua kiểm tra chữ ký nhà phát triển trên bản build cục bộ chưa ký.

### Đã gỡ bỏ

- Xóa hoàn toàn tính năng đồng bộ qua thư mục iCloud Drive trên cả phần lõi, macOS và iOS; dữ liệu mặc định lưu cục bộ và đồng bộ qua Đồng bộ Đám mây (E2EE) hoặc di chuyển từ GitHub Secret Gist.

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
