# APP-MAP

Bản đồ ứng dụng: màn hình, phân vùng, nút bấm (trái sang phải) -> file sở hữu

## macOS (`Sources/GradeCalculator/`)

- Menu bar (toàn ứng dụng): Kiểm tra cập nhật…; Tệp (Lớp học mới, Kỳ học mới, Sự kiện / Hạn nộp mới); Hoàn tác; Tìm kiếm môn học; Lớp học (Chỉnh sửa lớp đang xem); Cài đặt… -> `Sources/GradeCalculator/App/GradeCalculatorApp.swift`
- Khung chính & Toolbar: NavigationSplitView, tiêu đề trang, trạng thái đồng bộ đám mây (ngoại tuyến, chờ tải, lỗi), nút Có bản cập nhật (khi có bản mới), menu Tạo mới (+) [Thêm sự kiện mới, Thêm lớp học mới, Tạo kỳ học mới], nút Cài đặt; cảnh báo bảo vệ tệp lưu trữ -> `Sources/GradeCalculator/Views/MainSplitView.swift`
- Thanh bên (Sidebar): thẻ Hồ sơ sinh viên (mở sheet sửa), mục Tổng quan (Bảng điều khiển, Lịch biểu), danh sách Học kỳ (nút thu gọn/mở rộng, menu ngữ cảnh: Mở rộng/Thu gọn, Xem tổng quan kỳ, Thêm lớp học, Sửa kỳ học, Xóa kỳ học), danh sách Lớp học (menu ngữ cảnh: Nhân bản lớp, Chuyển sang kỳ khác, Xóa lớp học), nút Kỳ học mới -> `Sources/GradeCalculator/Views/SidebarView.swift`
- Bảng điều khiển (Dashboard): nút Tổng quan kỳ, Sự kiện mới; hộp Cần cập nhật trạng thái (nút thao tác nhanh, gộp checklist quá hạn, thu gọn 5 dòng kèm Xem tất cả); danh sách sự kiện hôm nay / sắp tới (nút Xem lịch đầy đủ, Sửa, pill đổi trạng thái); Cảnh báo chuyên cần; Deadline & Lịch thi (nút chuyển Mốc hạn / Việc, tích checklist trực tiếp) -> `Sources/GradeCalculator/Views/StudentDashboardHomeView.swift`
- Lịch biểu (Schedule): thanh công cụ chọn chế độ (Tuần / Tháng / Danh sách), nút Bảng Ca học (popover), menu Thêm sự kiện [Sự kiện theo môn, Sự kiện cả ngày / Nghỉ lễ], bộ lọc loại sự kiện & Học kỳ; điều hướng Tuần/Tháng trước, Hôm nay, Tuần/Tháng sau; phím tắt điều hướng (T, mũi tên trái/phải, 1/2/3, Cmd+/Cmd-/Cmd0); nút chuyển nhanh Lưới giờ / Dạng thẻ (dải Cả ngày luôn hiển thị thanh nhiều ngày kèm tạo nhanh bằng nhấp/kéo ngang, kéo thả dời giờ và chỉnh độ dài mép dưới theo mốc 5 phút, cuộn ngang vô hạn khóa cứng trục ngang/dọc, nạp buổi học theo sau, thu phóng pinch/Command+cuộn, Shift+cuộn đổi ngày); menu ngữ cảnh sự kiện (đổi trạng thái, Dời sang tuần sau +1 tuần, Mở lớp học, Chỉnh sửa sự kiện, Xóa sự kiện) và cảnh báo buổi học trùng ngày nghỉ -> `Sources/GradeCalculator/Views/ScheduleCalendarView.swift`, `Sources/GradeCalculator/Views/MacWeekTimelineView.swift`, `Sources/GradeCalculator/Views/MacNativeTimelineContainer.swift`, `Sources/GradeCalculator/Views/MacTimelineEventCard.swift`
- Tổng quan kỳ (Semester Overview): nút Sửa kỳ, Thêm lớp học; thanh lọc & Picker Sắp xếp; lưới thẻ lớp học (nhấn mở chi tiết, menu ngữ cảnh: Mở chi tiết, Sửa thông tin lớp, Nhân bản lớp, Xóa lớp học) -> `Sources/GradeCalculator/Views/SemesterDashboardView.swift`, `Sources/GradeCalculator/Views/CourseOverviewCard.swift`
- Chi tiết lớp (Course Detail): thẻ điểm tổng & thông tin lớp (`MetadataStripView.swift`), Picker phân khu (Điểm & Lịch / Sổ tay), nút Chỉnh sửa / Xong (panel sửa thông tin lớp, Hệ ca học, Thứ LT/TH, Tính vắng có phép 0,5), giả lập điểm What-If (nút Đặt lại, +EXP) -> `Sources/GradeCalculator/Views/CourseDetailView.swift`, `Sources/GradeCalculator/Views/MetadataStripView.swift`
- Chi tiết lớp / Bảng điểm thường (Mặc định & Custom): nút Chỉnh trọng số, Thêm đầu điểm, menu ngữ cảnh Di chuyển lên/xuống, nút Xóa đầu điểm -> `Sources/GradeCalculator/Views/WeightedComponentsView.swift`
- Chi tiết lớp / Gamify: nút cộng/trừ EXP nhanh, thêm mục EXP (nút Thêm), nút Xóa từng mục -> `Sources/GradeCalculator/Views/GamifyView.swift`
- Chi tiết lớp / Chuyên cần & Lịch học: tiến độ Lec và Tut theo từng loại buổi, nút Tự sinh buổi học cả kỳ (tự né ngày nghỉ lễ/Tết), menu Thêm sự kiện (+), Giả lập lịch chuyên cần (nút Đặt lại), Picker Lọc sự kiện, từng dòng sự kiện (Checklist, Mở liên kết, Sửa, Dời sang tuần sau +1 tuần, pill đổi trạng thái, thêm/xóa mục checklist) -> `Sources/GradeCalculator/Views/CourseAttendanceAndEventsView.swift`
- Chi tiết lớp / Sổ tay: Mã ghi danh (nút sao chép), Liên kết nhanh (Loại, Mở, Xóa, Thêm), Nhóm / Clan & Thành viên (Xóa, Thêm), Ghi chú đề cương & môn học -> `Sources/GradeCalculator/Views/CourseNotebookView.swift`
- Cài đặt (Settings): thanh bên 7 mục [Chung & Hồ sơ, Ca học HANU, Nhập từ Notion, Preset Mặc định, Preset Gamify, Đồng bộ, Cập nhật], nút Đóng -> `Sources/GradeCalculator/Views/Settings/PresetSettingsView.swift`
- Cài đặt / Chung & Hồ sơ, Ca học HANU, Nhập từ Notion: giữ nháp khi đổi mục và nhận dữ liệu mới ở trường chưa sửa, Ngôn ngữ, Thông tin sinh viên, Hệ ca học mặc định, Lưu hồ sơ; Hệ ca học, bật/tắt Ca 1-7, Khôi phục bảng HANU gốc, Lưu bảng ca học; Chọn tệp hoặc thư mục Notion…, Hủy xem trước, Xác nhận nhập vào ứng dụng -> `Sources/GradeCalculator/Views/Settings/ProfileAndScheduleSettingsView.swift`
- Cài đặt / Preset Mặc định: lên/xuống/xóa đầu điểm, Thêm đầu điểm, Khôi phục gốc (10 / 30 / 60), Hủy, Lưu Preset -> `Sources/GradeCalculator/Views/Settings/StandardPresetTab.swift`
- Cài đặt / Preset Gamify: màu/xóa hạng, Thêm hạng, Khôi phục bảng gốc, Hủy, Lưu Preset -> `Sources/GradeCalculator/Views/Settings/GamifyPresetTab.swift`
- Cài đặt / Đồng bộ đám mây: URL máy chủ (Lưu URL, Mặc định), đăng nhập/đăng ký, xác nhận 2FA, Liên kết máy khác (QR), Đồng bộ ngay, Bật/Tắt 2FA, Đăng xuất -> `Sources/GradeCalculator/Views/Settings/SyncSettingsTab.swift`
- Cài đặt / Cập nhật & Sheet bản mới: Tự động kiểm tra, Nhận bản cập nhật thử nghiệm (Beta), Kiểm tra cập nhật ngay, Bỏ qua bản này, Tải & Cập nhật ngay, Hủy, Khởi động lại để hoàn tất cập nhật (kiểm tra phiên bản, build và kênh trước khi cài), Đóng -> `Sources/GradeCalculator/Views/Settings/UpdateSettingsAndSheetView.swift`
- Sheets biểu mẫu (macOS): Tạo/Sửa kỳ học (Hủy, Tạo/Lưu) -> `Sources/GradeCalculator/Views/Sheets/SemesterFormSheet.swift`; Tạo/Sửa lớp học (Hủy, Thêm/Lưu, đầu điểm) -> `Sources/GradeCalculator/Views/Sheets/CourseFormSheet.swift`; Popover chọn biểu tượng môn học -> `Sources/GradeCalculator/Views/Sheets/MacCourseSymbolPickerPopover.swift`; Tạo/Sửa sự kiện (Áp giờ ca, đổi lịch hàng loạt, checklist, Xóa sự kiện, Hủy, Thêm/Lưu) -> `Sources/GradeCalculator/Views/Sheets/EventFormSheet.swift`; Popover tạo/sửa nhanh sự kiện và sự kiện cả ngày / nghỉ lễ trên lưới giờ -> `Sources/GradeCalculator/Views/Sheets/MacEventQuickPopover.swift`; Hồ sơ sinh viên nhanh (Hủy, Lưu) -> `Sources/GradeCalculator/Views/Sheets/StudentProfileSheet.swift`

## iOS (`Sources/GradeCalculatorIOS/`)

- Thanh Tab gốc (toàn ứng dụng): 4 tab [Tổng quan, Lịch biểu, Học kỳ, Cài đặt] -> `Sources/GradeCalculatorIOS/Views/IOSRootTabView.swift` (khởi chạy từ `Sources/GradeCalculatorIOS/App/GradeCalculatorIOSApp.swift`)
- Tab Tổng quan (Dashboard): banner cập nhật, toolbar trạng thái đồng bộ, Hoàn tác & Sự kiện mới (+), thẻ hồ sơ, hộp Cần cập nhật trạng thái (nút thao tác nhanh, gộp checklist quá hạn, thu gọn 5 dòng kèm Xem tất cả), danh sách sự kiện (nút Xem lịch, pill đổi trạng thái), Cảnh báo chuyên cần, Deadline & Lịch thi sắp tới (nút chuyển Mốc hạn / Việc, tích checklist trực tiếp) -> `Sources/GradeCalculatorIOS/Views/IOSStudentDashboardView.swift`
- Tab Lịch biểu (Schedule): Picker chế độ (Tuần / Tháng / Danh sách), toolbar trạng thái đồng bộ, menu Học kỳ, Bảng Ca học (sheet), menu Thêm sự kiện (+) [Sự kiện theo môn, Sự kiện cả ngày / Nghỉ lễ]; điều hướng Tuần/Tháng trước, Hôm nay, Tuần/Tháng sau; nút chuyển Lưới giờ / Dạng thẻ và chuyển mật độ 1 ngày / 3 ngày trên iPhone (7 ngày trên iPad, dải Cả ngày luôn hiển thị thanh nhiều ngày và chạm ô trống để tạo nhanh, cuộn ngang vô hạn khóa cứng trục ngang/dọc, nạp buổi học theo sau, thu phóng bằng pinch); menu sự kiện (đổi trạng thái, Dời sang tuần sau +1 tuần, Mở lớp học, Sửa sự kiện, Xóa sự kiện) và cảnh báo buổi học trùng ngày nghỉ -> `Sources/GradeCalculatorIOS/Views/IOSScheduleView.swift`, `Sources/GradeCalculatorIOS/Views/IOSWeekTimelineView.swift`, `Sources/GradeCalculatorIOS/Views/IOSNativeTimelineContainer.swift`, `Sources/GradeCalculatorIOS/Views/IOSTimelineEventCard.swift`
- Tab Học kỳ (Semesters Hub): thanh tìm kiếm, Picker chế độ (Học kỳ này / Tất cả kỳ), điều hướng tới Tổng quan kỳ và Chi tiết lớp -> `Sources/GradeCalculatorIOS/Views/IOSSemestersHubView.swift`
- Tab Học kỳ / Học kỳ này: menu chọn/quản lý kỳ (Tự động theo thời gian kỳ, danh sách kỳ, Thêm kỳ học mới, Xóa kỳ học này), Hoàn tác -> `Sources/GradeCalculatorIOS/Views/IOSCurrentSemesterView.swift`
- Tab Học kỳ / Tất cả kỳ: toolbar Hoàn tác & menu Thêm (+) [Lớp học mới, Kỳ học mới], danh sách kỳ & lớp (`IOSCourseListRow.swift`), swipe Xóa/Nhân bản, menu ngữ cảnh (Sửa, Nhân bản, Chuyển sang kỳ khác, Xóa) -> `Sources/GradeCalculatorIOS/Views/IOSSemesterListView.swift`, `Sources/GradeCalculatorIOS/Views/IOSCourseListRow.swift`
- Tab Học kỳ / Tổng quan kỳ: toolbar Sửa kỳ, Thêm lớp học (+); menu Lọc & Sắp xếp; lưới thẻ lớp học (`IOSCourseOverviewCard.swift`) -> `Sources/GradeCalculatorIOS/Views/IOSSemesterOverviewView.swift`, `Sources/GradeCalculatorIOS/Views/IOSCourseOverviewCard.swift`
- Chi tiết lớp (Course Detail): toolbar Sửa (mở `IOSCourseFormSheet`), Picker phân khu (Điểm & Lịch / Sổ tay) -> `Sources/GradeCalculatorIOS/Views/IOSCourseDetailView.swift`
- Chi tiết lớp / Điểm thường: Chỉnh đầu điểm, Hủy/Xong, Thêm đầu điểm, Xóa -> `Sources/GradeCalculatorIOS/Views/IOSWeightedComponentsSection.swift`
- Chi tiết lớp / Gamify: Chỉnh sửa, Hủy/Xong, nút EXP nhanh, Thêm, Xóa -> `Sources/GradeCalculatorIOS/Views/IOSGamifySection.swift`
- Chi tiết lớp / Giả lập What-If: Đặt lại, +EXP -> `Sources/GradeCalculatorIOS/Views/IOSWhatIfSection.swift`
- Chi tiết lớp / Chuyên cần & Lịch học: tiến độ Lec và Tut theo từng loại buổi, Sinh buổi học (tự né ngày nghỉ lễ/Tết), menu Thêm sự kiện, Giả lập lịch chuyên cần, checklist, menu trạng thái/Dời sang tuần sau +1 tuần/Chỉnh sửa/Xóa -> `Sources/GradeCalculatorIOS/Views/IOSCourseAttendanceSection.swift`
- Chi tiết lớp / Sổ tay: Mã ghi danh, Liên kết nhanh, Nhóm/Clan & Thành viên, Ghi chú -> `Sources/GradeCalculatorIOS/Views/IOSCourseNotebookSection.swift`
- Tab Cài đặt (Settings): Ngôn ngữ, Hồ sơ sinh viên, Thời gian biểu Ca học HANU, Nhập dữ liệu từ Notion, Preset Mặc định, Preset Gamify, Đồng bộ đám mây (Đồng bộ ngay, Hiện/Quét mã QR, bật/tắt đèn pin và thử lại khi lỗi, 2FA, Đăng xuất), Nhập/Xuất `store.json`, Cập nhật (Nhận bản thử nghiệm (Beta)) -> `Sources/GradeCalculatorIOS/Views/IOSSettingsView.swift`, `Sources/GradeCalculatorIOS/Views/IOSProfileAndScheduleSettingsViews.swift`, `Sources/GradeCalculatorIOS/Views/IOSUpdateView.swift`, `Sources/GradeCalculatorIOS/Views/IOSQRScannerSheet.swift`, `Sources/GradeCalculatorIOS/Views/IOSDocumentPickerPresenter.swift`
- Sheets biểu mẫu (iOS): Kỳ học -> `Sources/GradeCalculatorIOS/Views/IOSSemesterFormSheet.swift`; Lớp học -> `Sources/GradeCalculatorIOS/Views/IOSCourseFormSheet.swift`; Chọn biểu tượng môn học -> `Sources/GradeCalculatorIOS/Views/IOSCourseSymbolPickerSheet.swift`; Sự kiện & Sự kiện cả ngày / Nghỉ lễ (kèm đổi lịch hàng loạt) -> `Sources/GradeCalculatorIOS/Views/IOSEventFormSheet.swift`

## Core, Sync Worker & Tests

| Nghiệp vụ | Điểm vào xử lý | Kiểm thử |
| --- | --- | --- |
| Điểm, GPA, Gamify EXP | `Sources/GradeCalculatorCore/GradeCalculatorEngine.swift`, `Sources/GradeCalculatorCore/Models.swift` | `Tests/GradeCalculatorTests/GradeCalculatorEngineTests.swift` |
| Kỳ học, lớp học (CRUD) | `Sources/GradeCalculatorCore/GradeStore+CurriculumCRUD.swift` | `Tests/GradeCalculatorTests/CoreRefactorTests.swift`, `Tests/GradeCalculatorTests/SemesterDateTests.swift`, `Tests/GradeCalculatorTests/CourseSymbolTests.swift` |
| Điểm danh, lịch biểu, ca học, nhập Notion | `Sources/GradeCalculatorCore/GradeStore+StudentDashboard.swift`, `Sources/GradeCalculatorCore/StudentDashboardEngine.swift`, `Sources/GradeCalculatorCore/StudentDashboardModels.swift`, `Sources/GradeCalculatorCore/ScheduleTimelineLayout.swift`, `Sources/GradeCalculatorCore/NotionImportService.swift` | `Tests/GradeCalculatorTests/StudentDashboardTests.swift`, `Tests/GradeCalculatorTests/ScheduleTimelineLayoutTests.swift` |
| Lưu trữ & làm sạch dữ liệu | `Sources/GradeCalculatorCore/GradeStore.swift`, `Sources/GradeCalculatorCore/AppDataSanitizer.swift`, `Sources/GradeCalculatorCore/SyncedFolderManager.swift` | `Tests/GradeCalculatorTests/SyncAndStorageTests.swift` |
| Đèn pin khi quét QR trên iOS | `Sources/GradeCalculatorIOS/Views/IOSQRScannerSheet.swift`, `Sources/GradeCalculatorCore/StudentDashboardModels.swift` (TorchRequestTracker) | `Tests/GradeCalculatorTests/CoreRefactorTests.swift` |
| Đồng bộ đám mây E2EE | `Sources/GradeCalculatorCore/GradeStore+CloudSync.swift`, `Sources/GradeCalculatorCore/CloudVaultSync.swift`, `Sources/GradeCalculatorCore/CloudSyncCrypto.swift`, `Sources/GradeCalculatorCore/MacLocalSecretStorage.swift` | `Tests/GradeCalculatorTests/CloudSyncTests.swift` |
| Cập nhật & bản vá Delta (macOS chọn đúng phiên bản nguồn, kể cả hậu tố Beta, rồi ưu tiên build khớp) | `Sources/GradeCalculatorCore/AppUpdateService.swift`, `Sources/GradeCalculatorCore/AppUpdateModels.swift`, `Sources/GradeCalculatorCore/MacDeltaPatcher.swift`, `Sources/GradeCalculator/Helpers/MacUpdateCoordinator.swift` | `Tests/GradeCalculatorTests/UpdateAndDeltaTests.swift`, `Tests/GradeCalculatorTests/CoreRefactorTests.swift` |
| Cloudflare Worker (Backend đồng bộ) | `sync-worker/src/index.ts`, `sync-worker/migrations/0001_init.sql`, `sync-worker/migrations/0002_expiry_indexes.sql`, `sync-worker/wrangler.toml` | `sync-worker/test/worker.test.ts` |

- Luồng điểm danh (độc lập hoàn toàn với đầu điểm Chuyên cần và GPA): `View -> GradeStore+StudentDashboard -> StudentDashboardEngine -> store.json`.
- Luồng tính điểm & GPA: `View -> GradeCalculatorEngine (làm tròn 1 chữ số thập phân nửa lên) -> kết quả hiển thị`.
- Luồng đồng bộ E2EE: `GradeStore+CloudSync -> CloudVaultSync + CloudSyncCrypto -> sync-worker/src/index.ts -> D1`.

## Đối chiếu nhanh macOS / iOS (các cặp khác quy luật tên)

| Tính năng | macOS (`Sources/GradeCalculator/Views/`) | iOS (`Sources/GradeCalculatorIOS/Views/`) |
| --- | --- | --- |
| Khung gốc | `MainSplitView.swift`, `SidebarView.swift` | `IOSRootTabView.swift` |
| Bảng điều khiển | `StudentDashboardHomeView.swift` | `IOSStudentDashboardView.swift` |
| Lịch biểu | `ScheduleCalendarView.swift`, `MacWeekTimelineView.swift`, `MacNativeTimelineContainer.swift`, `MacTimelineEventCard.swift` | `IOSScheduleView.swift`, `IOSWeekTimelineView.swift`, `IOSNativeTimelineContainer.swift`, `IOSTimelineEventCard.swift` |
| Học kỳ & Tổng quan kỳ | `SemesterDashboardView.swift` | `IOSSemestersHubView.swift`, `IOSCurrentSemesterView.swift`, `IOSSemesterListView.swift`, `IOSSemesterOverviewView.swift` |
| Giả lập What-If | `CourseDetailView.swift` | `IOSWhatIfSection.swift` |
| Điểm danh & Sự kiện môn | `CourseAttendanceAndEventsView.swift` | `IOSCourseAttendanceSection.swift` |
| Cài đặt & Preset | `Settings/PresetSettingsView.swift`, `Settings/StandardPresetTab.swift`, `Settings/GamifyPresetTab.swift`, `Settings/SyncSettingsTab.swift` | `IOSSettingsView.swift` |

## Build, đóng gói & kiểm tra

- `Package.swift` chỉ khai báo `GradeCalculatorCore`, ứng dụng macOS (`GradeCalculator`) và `GradeCalculatorTests`; không khai báo target ứng dụng iOS.
- Core tests: `swift test` | macOS bundle: `./scripts/build_app.sh` | iOS IPA: `scripts/build_ipa.sh` (dùng `GradeCalculatorIOS.xcodeproj`) | Delta & Release: `scripts/build_delta.sh`, `scripts/build_release_manifest.sh` | Worker tests: `npm test` trong `sync-worker/` | Kiểm tra bản đồ: `./scripts/check_app_map.sh`.

## Quy ước dùng chung

- Nhãn giao diện song ngữ VI/EN được lấy qua `store.L(...)` / `AppLocalization.pick(...)` trong `Sources/GradeCalculatorCore/AppLocalization.swift`.
- Thành phần & token giao diện dùng chung nằm tại `Sources/GradeCalculator/Helpers/` (`DesignTokens.swift`, `NumberInputField.swift`, `StudentDashboardUIHelpers.swift`, `MacNativeTimeWheel.swift`, `ColorHex.swift`, `QRCodeGenerator.swift`).
- Các file dài (`IOSSettingsView.swift`, `Models.swift`, `CloudVaultSync.swift`, `StudentDashboardUIHelpers.swift`, `CourseDetailView.swift`) có chia mốc `// MARK:` theo nghiệp vụ để nhảy thẳng tới đúng vùng cần đọc.
