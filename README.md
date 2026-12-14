# HANU Grade Calculator

Ứng dụng theo dõi môn học, tính điểm thành phần và quy đổi GPA theo hệ 4 và hệ 10 viết bằng SwiftUI cho macOS.

## Tính năng chính

Ứng dụng quản lý các kỳ học và lớp học cục bộ với ba chế độ tính điểm:

- Mặc định: tính điểm theo bộ đầu điểm chuẩn (Chuyên cần 10%, Giữa kỳ 30%, Cuối kỳ 60%, chỉnh sửa được trong Cài đặt), tự tính điểm cuối kỳ cần đạt để qua môn và đạt điểm A.
- Gamify: tính điểm từ tổng XP (hỗ trợ 1 chữ số thập phân cho cả XP và điểm), gồm ô nhập trực tiếp, nút cộng/trừ nhanh, danh sách mục cộng dồn và bảng quy đổi theo bậc hạng.
- Custom: cho phép thêm, xóa, đổi thứ tự và tùy chỉnh tỷ lệ phần trăm từng đầu điểm cho các lớp có cấu trúc riêng.

Màn hình tổng quan học kỳ hiển thị GPA hệ 4 theo trọng số tín chỉ, trung bình hệ 10, tiến độ hoàn thành môn học, bộ lọc và sắp xếp. Trong chi tiết từng môn có phần thử kịch bản điểm để mô phỏng kết quả dự kiến mà không làm đổi điểm thật.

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

- macOS 27 trở lên.
- Xcode 27 hoặc bộ công cụ Swift 6.4 trở lên.

## Chạy kiểm thử và đóng gói bản macOS

Chạy bộ kiểm thử phần lõi:

```bash
swift test
```

Đóng gói ứng dụng `Grade Calculator.app`:

```bash
./scripts/build_app.sh
```

Tệp ứng dụng xuất ra nằm tại `build/Grade Calculator.app`. Dữ liệu người dùng mặc định được lưu tại `~/Library/Application Support/GradeCalculator/store.json`.

## Giấy phép

Dự án phát hành theo giấy phép MIT. Xem chi tiết tại [LICENSE](LICENSE).
