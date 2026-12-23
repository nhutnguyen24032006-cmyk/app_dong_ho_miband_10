import Foundation
import CoreGraphics

struct BandWatchface: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var isActive: Bool
    var canRemove: Bool
    var sizeBytes: Int?
    var isCustom: Bool
    var previewColorHex: String?
}

struct SavedWatchfaceFile: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var fileName: String
    var sizeBytes: Int
    var createdAt: Date
    var isPhotoGenerated: Bool

    init(
        id: UUID = UUID(),
        name: String,
        fileName: String,
        sizeBytes: Int,
        createdAt: Date = Date(),
        isPhotoGenerated: Bool
    ) {
        self.id = id
        self.name = name
        self.fileName = fileName
        self.sizeBytes = sizeBytes
        self.createdAt = createdAt
        self.isPhotoGenerated = isPhotoGenerated
    }
}

enum WatchfaceTransferPhase: Equatable {
    case idle
    case preparing
    case transferring(sentBytes: Int, totalBytes: Int, bytesPerSecond: Double)
    case verifying
    case activating
    case completed
    case failed(String)

    var isActive: Bool {
        switch self {
        case .preparing, .transferring, .verifying, .activating:
            return true
        case .idle, .completed, .failed:
            return false
        }
    }

    var progress: Double {
        switch self {
        case .idle:
            return 0
        case .preparing:
            return 0.03
        case .transferring(let sent, let total, _):
            guard total > 0 else { return 0 }
            return 0.05 + (Double(sent) / Double(total)) * 0.85
        case .verifying:
            return 0.94
        case .activating:
            return 0.98
        case .completed:
            return 1.0
        case .failed:
            return 0
        }
    }

    var statusText: String {
        switch self {
        case .idle:
            return "Sẵn sàng"
        case .preparing:
            return "Đang chuẩn bị gói dữ liệu..."
        case .transferring(let sent, let total, let bps):
            let kbSent = Double(sent) / 1024.0
            let kbTotal = Double(total) / 1024.0
            let speed = bps / 1024.0
            return String(format: "Đang truyền %.1f / %.1f KB (%.1f KB/s)", kbSent, kbTotal, speed)
        case .verifying:
            return "Đang kiểm tra mã CRC32..."
        case .activating:
            return "Đang kích hoạt mặt đồng hồ..."
        case .completed:
            return "Cài đặt hoàn tất!"
        case .failed(let message):
            return "Thất bại: \(message)"
        }
    }
}

enum PhotoClockStyle: String, CaseIterable, Codable, Identifiable {
    case minimal
    case boldDigital
    case verticalStack
    case classicPill

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .minimal: return "Tối giản"
        case .boldDigital: return "Đậm nét"
        case .verticalStack: return "Xếp dọc"
        case .classicPill: return "Nhãn bo tròn"
        }
    }

    var code: UInt8 {
        switch self {
        case .minimal: return 0
        case .boldDigital: return 1
        case .verticalStack: return 2
        case .classicPill: return 3
        }
    }
}

enum PhotoClockPosition: String, CaseIterable, Codable, Identifiable {
    case top
    case center
    case bottom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .top: return "Trên"
        case .center: return "Giữa"
        case .bottom: return "Dưới"
        }
    }

    var code: UInt8 {
        switch self {
        case .top: return 0
        case .center: return 1
        case .bottom: return 2
        }
    }
}

enum PhotoWatchfaceWidget: String, CaseIterable, Codable, Identifiable {
    case none
    case steps
    case heartRate
    case battery
    case dateAndSteps

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "Không"
        case .steps: return "Bước chân"
        case .heartRate: return "Nhịp tim"
        case .battery: return "Pin"
        case .dateAndSteps: return "Ngày & Bước"
        }
    }

    var code: UInt8 {
        switch self {
        case .none: return 0
        case .steps: return 1
        case .heartRate: return 2
        case .battery: return 3
        case .dateAndSteps: return 4
        }
    }
}

struct PhotoWatchfaceConfig: Codable, Equatable {
    var clockStyle: PhotoClockStyle = .verticalStack
    var position: PhotoClockPosition = .top
    var textColorHex: String = "#FFFFFF"
    var widget: PhotoWatchfaceWidget = .dateAndSteps
    var dimOverlay: Double = 0.25
    var zoomScale: CGFloat = 1.0
    var offsetX: CGFloat = 0.0
    var offsetY: CGFloat = 0.0
    var title: String = "Hình nền tùy chỉnh"
}
