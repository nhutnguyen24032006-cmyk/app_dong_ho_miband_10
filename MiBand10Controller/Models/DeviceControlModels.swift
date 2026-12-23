import Foundation

struct BandAlarm: Identifiable, Codable, Equatable {
    let id: UUID
    var index: Int
    var hour: Int
    var minute: Int
    var isEnabled: Bool
    var repeatDays: Set<Int> // 1 = Mon ... 7 = Sun
    var label: String
    var smartWake: Bool

    init(
        id: UUID = UUID(),
        index: Int,
        hour: Int,
        minute: Int,
        isEnabled: Bool = true,
        repeatDays: Set<Int> = [],
        label: String = "Báo thức",
        smartWake: Bool = false
    ) {
        self.id = id
        self.index = index
        self.hour = hour
        self.minute = minute
        self.isEnabled = isEnabled
        self.repeatDays = repeatDays
        self.label = label
        self.smartWake = smartWake
    }

    var formattedTime: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var repeatDescription: String {
        if repeatDays.isEmpty {
            return "Một lần"
        }
        if repeatDays.count == 7 {
            return "Hằng ngày"
        }
        if repeatDays == Set([1, 2, 3, 4, 5]) {
            return "Thứ 2 - Thứ 6"
        }
        if repeatDays == Set([6, 7]) {
            return "Cuối tuần"
        }
        let names = [1: "T2", 2: "T3", 3: "T4", 4: "T5", 5: "T6", 6: "T7", 7: "CN"]
        return repeatDays.sorted().compactMap { names[$0] }.joined(separator: ", ")
    }
}

enum WeatherCondition: String, Codable, CaseIterable, Equatable {
    case clear
    case partlyCloudy
    case cloudy
    case rain
    case thunderstorm
    case snow
    case fog

    var displayName: String {
        switch self {
        case .clear: return "Trời quang"
        case .partlyCloudy: return "Ít mây"
        case .cloudy: return "Nhiều mây"
        case .rain: return "Có mưa"
        case .thunderstorm: return "Giông bão"
        case .snow: return "Tuyết"
        case .fog: return "Sương mù"
        }
    }

    var symbolName: String {
        switch self {
        case .clear: return "sun.max.fill"
        case .partlyCloudy: return "cloud.sun.fill"
        case .cloudy: return "cloud.fill"
        case .rain: return "cloud.rain.fill"
        case .thunderstorm: return "cloud.bolt.rain.fill"
        case .snow: return "cloud.snow.fill"
        case .fog: return "cloud.fog.fill"
        }
    }

    var xiaomiWeatherCode: UInt32 {
        switch self {
        case .clear: return 0
        case .partlyCloudy: return 1
        case .cloudy: return 2
        case .rain: return 7
        case .thunderstorm: return 4
        case .snow: return 14
        case .fog: return 18
        }
    }

    static func fromWMO(code: Int) -> WeatherCondition {
        switch code {
        case 0: return .clear
        case 1, 2: return .partlyCloudy
        case 3: return .cloudy
        case 45, 48: return .fog
        case 51...67, 80...82: return .rain
        case 71...77, 85, 86: return .snow
        case 95, 96, 99: return .thunderstorm
        default: return .partlyCloudy
        }
    }
}

struct DailyWeatherForecast: Identifiable, Codable, Equatable {
    var id: Date { date }
    let date: Date
    let minTempC: Int
    let maxTempC: Int
    let condition: WeatherCondition
}

struct WeatherReport: Codable, Equatable {
    let cityName: String
    let currentTempC: Int
    let condition: WeatherCondition
    let humidity: Int
    let aqi: Int
    let updatedAt: Date
    let forecasts: [DailyWeatherForecast]
}

struct DevicePreferences: Codable, Equatable {
    var liftToWake: Bool = true
    var dndEnabled: Bool = false
    var dndStartHour: Int = 22
    var dndEndHour: Int = 7
    var continuousHRIntervalMinutes: Int = 10
    var sleepSpO2Enabled: Bool = true
    var vibrationStrength: Int = 2 // 1 = nhẹ, 2 = vừa, 3 = mạnh
    var callAlerts: Bool = true
    var messageAlerts: Bool = true
    var appAlerts: Bool = true
    var use24HourClock: Bool = true
    var autoSyncHealthKit: Bool = false

    static let `default` = DevicePreferences()
}

struct BLELogEntry: Identifiable, Equatable {
    enum Direction: String {
        case tx = "TX"
        case rx = "RX"
        case info = "INFO"
        case error = "ERR"
    }

    let id: UUID
    let timestamp: Date
    let direction: Direction
    let summary: String
    let hexPayload: String

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        direction: Direction,
        summary: String,
        hexPayload: String = ""
    ) {
        self.id = id
        self.timestamp = timestamp
        self.direction = direction
        self.summary = summary
        self.hexPayload = hexPayload
    }
}
