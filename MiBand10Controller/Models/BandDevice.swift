import Foundation

enum ConnectionState: Equatable {
    case disconnected
    case scanning
    case connecting
    case authenticating
    case connected
    case error(String)

    var displayText: String {
        switch self {
        case .disconnected:
            return "Chưa kết nối"
        case .scanning:
            return "Đang quét..."
        case .connecting:
            return "Đang kết nối..."
        case .authenticating:
            return "Đang xác thực..."
        case .connected:
            return "Đã kết nối"
        case .error(let message):
            return "Lỗi: \(message)"
        }
    }

    var isConnected: Bool {
        if case .connected = self {
            return true
        }
        return false
    }
}

struct DiscoveredBand: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
    let macAddressHint: String?

    var signalLevel: Int {
        switch rssi {
        case -60...0: return 4
        case -72 ..< -60: return 3
        case -84 ..< -72: return 2
        default: return 1
        }
    }
}

struct BandDeviceInfo: Codable, Equatable {
    var name: String
    var model: String
    var firmwareVersion: String
    var hardwareVersion: String
    var macAddress: String
    var batteryLevel: Int
    var isCharging: Bool
    var lastSyncDate: Date?

    static let defaultBand = BandDeviceInfo(
        name: "Xiaomi Smart Band 10",
        model: "Xiaomi Smart Band 10",
        firmwareVersion: "—",
        hardwareVersion: "M2457B1",
        macAddress: "—",
        batteryLevel: 0,
        isCharging: false,
        lastSyncDate: nil
    )
}

struct AuthCredentials: Codable, Equatable {
    var authKeyHex: String
    var deviceId: String

    var normalizedAuthKeyHex: String {
        authKeyHex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ":", with: "")
    }

    var authKeyBytes: Data? {
        let cleaned = normalizedAuthKeyHex
        guard cleaned.count == 32 else { return nil }
        return Data(hexString: cleaned)
    }

    var isValid: Bool {
        guard let bytes = authKeyBytes else { return false }
        return bytes.count == 16
    }

    var maskedKey: String {
        let cleaned = normalizedAuthKeyHex
        guard cleaned.count >= 8 else { return "Chưa thiết lập" }
        let prefix = cleaned.prefix(4)
        let suffix = cleaned.suffix(4)
        return "\(prefix)••••••••••••••••\(suffix)"
    }
}

extension Data {
    init?(hexString: String) {
        let clean = hexString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ":", with: "")
        guard clean.count % 2 == 0 else { return nil }
        var data = Data(capacity: clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let nextIndex = clean.index(index, offsetBy: 2)
            let byteString = clean[index..<nextIndex]
            guard let byte = UInt8(byteString, radix: 16) else { return nil }
            data.append(byte)
            index = nextIndex
        }
        self = data
    }

    var hexEncodedString: String {
        map { String(format: "%02x", $0) }.joined()
    }

    var spacedHexString: String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
