import Foundation
import CoreBluetooth
import CoreGraphics

enum XiaomiConstants {
    // Primary Xiaomi Wearable BLE Service (Mi Band 8 / 9 / 10 Protobuf stack)
    static let serviceUUID = CBUUID(string: "0000FE95-0000-1000-8000-00805F9B34FB")
    static let notifyCharacteristicUUID = CBUUID(string: "00000051-0000-1000-8000-00805F9B34FB")
    static let writeCharacteristicUUID = CBUUID(string: "00000052-0000-1000-8000-00805F9B34FB")

    // Optional extended mass-transfer characteristics if exposed by firmware
    static let massNotifyCharacteristicUUID = CBUUID(string: "00000053-0000-1000-8000-00805F9B34FB")
    static let massWriteCharacteristicUUID = CBUUID(string: "00000054-0000-1000-8000-00805F9B34FB")

    // Xiaomi Smart Band 10 AMOLED Display Geometry
    static let bandWidth: Int = 212
    static let bandHeight: Int = 520
    static let bandCornerRadius: CGFloat = 106

    // Default BLE transport parameters
    static let defaultChunkPayloadSize: Int = 180
    static let maxChunkPayloadSize: Int = 244
    static let photoWatchfaceMagic = "MB10WF01"
}

enum WearPacketType: UInt32, Codable, Equatable {
    case unknown = 0
    case account = 1
    case system = 2
    case watchface = 5
    case weather = 6
    case notify = 7
    case fitness = 8
    case clock = 10
    case mass = 22
}

enum WearSubtype {
    // Account / Auth handshake
    static let authNonceRequest: UInt32 = 1
    static let authNonceResponse: UInt32 = 2
    static let authVerifyRequest: UInt32 = 3
    static let authVerifyResponse: UInt32 = 4

    // System
    static let getDeviceInfo: UInt32 = 1
    static let deviceInfoResponse: UInt32 = 2
    static let syncTime: UInt32 = 3
    static let findBandStart: UInt32 = 11
    static let findBandStop: UInt32 = 12
    static let setPreferences: UInt32 = 20

    // Watchface
    static let getWatchfaceList: UInt32 = 1
    static let watchfaceListResponse: UInt32 = 2
    static let setWatchface: UInt32 = 3
    static let deleteWatchface: UInt32 = 4
    static let watchfaceActionResult: UInt32 = 5

    // Weather
    static let syncWeather: UInt32 = 1

    // Notifications
    static let setNotificationSettings: UInt32 = 1

    // Fitness / Health
    static let getTodaySummary: UInt32 = 1
    static let todaySummaryResponse: UInt32 = 2
    static let requestHistorySync: UInt32 = 3
    static let historySyncResponse: UInt32 = 4

    // Clock / Alarms
    static let getAlarms: UInt32 = 1
    static let alarmsResponse: UInt32 = 2
    static let setAlarms: UInt32 = 3

    // Mass Transfer (Watchface / Firmware / Assets)
    static let massPrepare: UInt32 = 1
    static let massPrepareAck: UInt32 = 2
    static let massChunk: UInt32 = 3
    static let massChunkAck: UInt32 = 4
    static let massFinish: UInt32 = 5
    static let massFinishAck: UInt32 = 6
}
