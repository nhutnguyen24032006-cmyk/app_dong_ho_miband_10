# MiBand10Controller (iOS SwiftUI)

Ứng dụng iPhone native viết bằng **SwiftUI (iOS 17+)** để kết nối và điều khiển đồng hồ **Xiaomi Smart Band 10** qua giao thức **BLE `0xFE95` (Xiaomi Protobuf v2 + AES-128-CCM)**. Không phụ thuộc thư viện bên thứ ba (zero-dependency).

## Tính năng chính

- **Tổng quan sức khỏe & Biểu đồ (`Swift Charts`)**
  - Vòng mục tiêu bước chân, calo, quãng đường, số giờ đứng.
  - Nhịp tim (hiện tại / nghỉ / biểu đồ ngày), SpO2, giấc ngủ (Deep / Light / REM / Awake + điểm giấc ngủ), mức độ căng thẳng.
  - Biểu đồ bước chân theo giờ và xu hướng 7 ngày.
- **Đồng bộ Apple Health (`HealthKit`)**
  - Ghi bước chân, năng lượng tiêu thụ, nhịp tim, SpO2 và các giai đoạn giấc ngủ (`asleepDeep`, `asleepCore`, `asleepREM`, `awake`) sang ứng dụng Sức khỏe của Apple.
- **Quản lý Mặt đồng hồ & Hình nền**
  - **Tạo Photo Watchface từ ảnh iPhone:** cắt/kéo/zoom trực tiếp trên khung AMOLED **212 × 520 px**, chọn kiểu đồng hồ, vị trí, màu chữ, widget phụ, làm tối nền, hỗ trợ **Template Patch Mode** cho file `.bin` gốc.
  - **Nạp file `.face` / `.bin`** từ ứng dụng Tệp với thanh tiến độ truyền BLE theo thời gian thực (KB/s, kiểm tra CRC32).
  - Xem danh sách, chuyển đổi, xóa mặt đồng hồ trên Band 10 và quản lý thư viện cục bộ (`ShareLink`).
- **Điều khiển thiết bị**
  - Tìm đồng hồ (rung), đồng bộ ngày giờ, lấy & đẩy thời tiết **Open-Meteo** (không cần API key).
  - Quản lý báo thức (giờ, nhãn, lặp lại T2–CN, báo thức thông minh).
  - Tùy chỉnh nâng cổ tay sáng màn hình, DND, chu kỳ đo nhịp tim, SpO2 khi ngủ, cường độ rung, cảnh báo cuộc gọi/tin nhắn/ứng dụng (lưu ý iOS ANCS).
- **Bảo mật & Chẩn đoán**
  - Lưu **Auth Key (32 ký tự hex)** và Device ID an toàn trong **iOS Keychain**.
  - **BLE Packet Inspector** xem trực tiếp các khung TX/RX hex.
  - **Chế độ giả lập (Demo Band 10)** để trải nghiệm đầy đủ giao diện trước khi kết nối đồng hồ thật.

## Cấu trúc dự án

```text
MiBand10Controller/
├── App/          # MiBand10ControllerApp, ContentView, AppState
├── Models/       # BandDevice, HealthMetrics, WatchfaceModels, DeviceControlModels
├── Protocol/     # XiaomiConstants, ProtobufCodec, AESCCM, XiaomiCrypto, XiaomiWearPacket, XiaomiTransportFramer
├── Services/     # StorageService (Keychain + JSON), BLEManager, WatchfaceTransferService, PhotoWatchfaceBuilder, HealthKitManager, WeatherService, MockBandEngine
├── Views/        # Dashboard/, Watchfaces/, Device/, Settings/
└── Resources/    # Info.plist, MiBand10Controller.entitlements, Assets.xcassets
MiBand10ControllerTests/   # XCTest: Protobuf, RFC 3610 AES-CCM, WearPacket, PhotoWatchfaceBuilder
.github/workflows/ios-build.yml  # CI macOS build + unit test + đóng gói .ipa
project.yml                # Cấu hình XcodeGen
scripts/validate_project.py # Kiểm tra cú pháp tĩnh trên Windows/Linux/macOS
```

## Cách lấy Auth Key (32 ký tự hex) của Mi Band 10

1. Ghép đôi **Xiaomi Smart Band 10** với ứng dụng **Mi Fitness** chính thức (đăng nhập tài khoản Xiaomi).
2. Trên máy tính, chạy công cụ **Xiaomi Cloud Tokens Extractor** (`token_extractor.exe`) và đăng nhập cùng tài khoản Xiaomi.
3. Tìm thiết bị `Xiaomi Smart Band 10` và sao chép giá trị **TOKEN** (32 ký tự hex).
4. Tắt chạy nền hoặc gỡ app **Mi Fitness** để tránh xung đột Bluetooth với app này.
5. Mở app → **Kết nối đồng hồ** → dán Auth Key → **Lưu vào Keychain** → quét và kết nối.

## Cách build & cài lên iPhone

### Cách 1: Build trên macOS bằng Xcode + XcodeGen
```bash
brew install xcodegen
xcodegen generate
open MiBand10Controller.xcodeproj
```
Chọn Team Apple ID của bạn trong **Signing & Capabilities** rồi bấm Run lên iPhone.

### Cách 2: Build `.ipa` tự động từ Windows bằng GitHub Actions
1. Push mã nguồn này lên một repository GitHub (có thể để Private).
2. Vào tab **Actions** → chạy workflow **Build iOS App** (`ios-build.yml`).
3. Khi chạy xong, tải Artifact **`MiBand10Controller-unsigned-ipa`**.
4. Cài file `MiBand10Controller-unsigned.ipa` lên iPhone bằng **Sideloadly**, **AltStore**, hoặc **SideStore**.

## Lưu ý về định dạng Photo Watchface

- Ứng dụng xuất ảnh đúng chuẩn **212 × 520 px**, mã hóa **RGB565 little-endian (220.480 byte)** bên trong container `MB10WF01` kèm checksum **CRC32**.
- Nếu firmware Mi Band 10 của bạn yêu cầu cấu trúc tài nguyên đóng gói gốc của hãng, hãy chọn một file mặt đồng hồ ảnh mẫu (`.bin`) trong mục **Template .bin gốc (tùy chọn)** ở trình chỉnh sửa Photo Watchface để thay thế trực tiếp vùng ảnh nền RGB565.

## Kiểm tra nhanh trên Windows

```powershell
python scripts/validate_project.py
```
