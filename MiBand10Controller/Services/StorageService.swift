import Foundation
import Security

enum KeychainHelper {
    private static let service = "com.miband10.controller.credentials"

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let existingStatus = SecItemCopyMatching(query as CFDictionary, nil)
        if existingStatus == errSecSuccess {
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data
            ]
            return SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary) == errSecSuccess
        } else {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
    }

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func delete(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

final class StorageService {
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        return enc
    }()
    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    private enum Keys {
        static let authKey = "miband10_auth_key_hex"
        static let deviceId = "miband10_device_id"
        static let demoMode = "miband10_demo_mode"
        static let lastHealthKitSync = "miband10_last_hk_sync"
    }

    private var appSupportURL: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = base.appendingPathComponent("MiBand10Controller", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    var watchfacesDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = docs.appendingPathComponent("Watchfaces", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    // MARK: - Credentials (Keychain)

    func loadCredentials() -> AuthCredentials {
        let key = KeychainHelper.read(account: Keys.authKey) ?? ""
        let devId = KeychainHelper.read(account: Keys.deviceId) ?? Self.defaultDeviceId()
        return AuthCredentials(authKeyHex: key, deviceId: devId)
    }

    func saveCredentials(_ credentials: AuthCredentials) {
        KeychainHelper.save(credentials.normalizedAuthKeyHex, account: Keys.authKey)
        KeychainHelper.save(credentials.deviceId.trimmingCharacters(in: .whitespacesAndNewlines), account: Keys.deviceId)
    }

    func clearCredentials() {
        KeychainHelper.delete(account: Keys.authKey)
        KeychainHelper.delete(account: Keys.deviceId)
    }

    private static func defaultDeviceId() -> String {
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)
        return "ios_\(id)"
    }

    // MARK: - Simple Flags

    var isDemoMode: Bool {
        get {
            if UserDefaults.standard.object(forKey: Keys.demoMode) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: Keys.demoMode)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.demoMode)
        }
    }

    var lastHealthKitSyncDate: Date? {
        get { UserDefaults.standard.object(forKey: Keys.lastHealthKitSync) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: Keys.lastHealthKitSync) }
    }

    // MARK: - JSON Persistence

    private func saveJSON<T: Encodable>(_ value: T, fileName: String) {
        let url = appSupportURL.appendingPathComponent(fileName)
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func loadJSON<T: Decodable>(_ type: T.Type, fileName: String) -> T? {
        let url = appSupportURL.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    func saveHealthSnapshot(_ snapshot: HealthSnapshot) {
        saveJSON(snapshot, fileName: "health_snapshot.json")
    }

    func loadHealthSnapshot() -> HealthSnapshot? {
        loadJSON(HealthSnapshot.self, fileName: "health_snapshot.json")
    }

    func saveDeviceInfo(_ info: BandDeviceInfo) {
        saveJSON(info, fileName: "device_info.json")
    }

    func loadDeviceInfo() -> BandDeviceInfo? {
        loadJSON(BandDeviceInfo.self, fileName: "device_info.json")
    }

    func savePreferences(_ prefs: DevicePreferences) {
        saveJSON(prefs, fileName: "preferences.json")
    }

    func loadPreferences() -> DevicePreferences {
        loadJSON(DevicePreferences.self, fileName: "preferences.json") ?? .default
    }

    func saveAlarms(_ alarms: [BandAlarm]) {
        saveJSON(alarms, fileName: "alarms.json")
    }

    func loadAlarms() -> [BandAlarm] {
        loadJSON([BandAlarm].self, fileName: "alarms.json") ?? [
            BandAlarm(index: 0, hour: 6, minute: 30, isEnabled: true, repeatDays: [1, 2, 3, 4, 5], label: "Thức dậy đi làm", smartWake: true),
            BandAlarm(index: 1, hour: 7, minute: 30, isEnabled: false, repeatDays: [6, 7], label: "Cuối tuần", smartWake: false)
        ]
    }

    func saveWeatherReport(_ report: WeatherReport) {
        saveJSON(report, fileName: "weather.json")
    }

    func loadWeatherReport() -> WeatherReport? {
        loadJSON(WeatherReport.self, fileName: "weather.json")
    }

    // MARK: - Local Watchface Library

    func saveWatchfaceMetadata(_ items: [SavedWatchfaceFile]) {
        saveJSON(items, fileName: "saved_watchfaces.json")
    }

    func loadWatchfaceMetadata() -> [SavedWatchfaceFile] {
        loadJSON([SavedWatchfaceFile].self, fileName: "saved_watchfaces.json") ?? []
    }

    func saveWatchfaceBinary(_ data: Data, fileName: String) throws -> URL {
        let safeName = fileName.replacingOccurrences(of: "/", with: "_")
        let url = watchfacesDirectory.appendingPathComponent(safeName)
        try data.write(to: url, options: .atomic)
        return url
    }

    func urlForSavedWatchface(fileName: String) -> URL {
        watchfacesDirectory.appendingPathComponent(fileName)
    }

    func deleteWatchfaceFile(fileName: String) {
        let url = urlForSavedWatchface(fileName: fileName)
        try? fileManager.removeItem(at: url)
    }
}
