import Foundation
import SwiftUI
import UIKit
import Combine

enum HealthMetricCategory: String, Identifiable {
    case steps
    case heartRate
    case spo2
    case sleep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steps: return "Bước chân & Vận động"
        case .heartRate: return "Nhịp tim"
        case .spo2: return "SpO2 (Oxy máu)"
        case .sleep: return "Giấc ngủ"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    let storageService = StorageService()
    let bleManager = BLEManager()
    let mockEngine = MockBandEngine()
    let healthKitManager = HealthKitManager()
    let weatherService = WeatherService()
    lazy var watchfaceService = WatchfaceTransferService(bleManager: bleManager, mockEngine: mockEngine)

    @Published var isDemoMode: Bool
    @Published var credentials: AuthCredentials
    @Published var deviceInfo: BandDeviceInfo
    @Published var healthSnapshot: HealthSnapshot
    @Published var watchfaces: [BandWatchface] = []
    @Published var savedWatchfaceFiles: [SavedWatchfaceFile] = []
    @Published var alarms: [BandAlarm]
    @Published var preferences: DevicePreferences
    @Published var weatherReport: WeatherReport?

    @Published var transferPhase: WatchfaceTransferPhase = .idle
    @Published var isShowingTransferSheet: Bool = false
    @Published var isSyncing: Bool = false
    @Published var lastHealthKitSyncDate: Date?
    @Published var statusToast: String?
    @Published var isFindingBand: Bool = false

    private var cancellables = Set<AnyCancellable>()
    private var toastTask: Task<Void, Never>?

    init() {
        let storage = StorageService()
        let demo = storage.isDemoMode
        self.isDemoMode = demo
        self.credentials = storage.loadCredentials()
        self.deviceInfo = storage.loadDeviceInfo() ?? .defaultBand
        self.healthSnapshot = storage.loadHealthSnapshot() ?? .empty
        self.savedWatchfaceFiles = storage.loadWatchfaceMetadata()
        self.alarms = storage.loadAlarms()
        self.preferences = storage.loadPreferences()
        self.weatherReport = storage.loadWeatherReport()
        self.lastHealthKitSyncDate = storage.lastHealthKitSyncDate

        bindBLECallbacks()

        if demo {
            applyDemoData()
        }
    }

    var effectiveConnectionState: ConnectionState {
        if isDemoMode {
            return .connected
        }
        return bleManager.connectionState
    }

    var isBandReady: Bool {
        isDemoMode || bleManager.connectionState.isConnected
    }

    private func bindBLECallbacks() {
        bleManager.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        bleManager.onConnectionStateChanged = { [weak self] state in
            guard let self = self, case .connected = state else { return }
            Task { @MainActor in
                await self.syncAllHealthData()
                await self.refreshWatchfaces()
            }
        }

        bleManager.onPacketReceived = { [weak self] packet in
            guard let self = self else { return }
            Task { @MainActor in
                self.handleUnsolicitedPacket(packet)
            }
        }
    }

    private func handleUnsolicitedPacket(_ packet: WearPacket) {
        switch (packet.type, packet.subtype) {
        case (.system, WearSubtype.deviceInfoResponse):
            if let info = try? WearPacket.parseDeviceInfo(packet) {
                deviceInfo = info
                storageService.saveDeviceInfo(info)
            }
        case (.fitness, WearSubtype.todaySummaryResponse):
            if let summary = try? WearPacket.parseFitnessTelemetry(packet) {
                healthSnapshot.today = summary
                storageService.saveHealthSnapshot(healthSnapshot)
            }
        case (.watchface, WearSubtype.watchfaceListResponse):
            if let faces = try? WearPacket.parseWatchfaceList(packet) {
                watchfaces = faces
            }
        default:
            break
        }
    }

    // MARK: - Demo Mode & Toast

    func setDemoMode(_ enabled: Bool) {
        isDemoMode = enabled
        storageService.isDemoMode = enabled
        if enabled {
            bleManager.disconnect()
            applyDemoData()
            showToast("Đã bật chế độ giả lập Mi Band 10.")
        } else {
            showToast("Đã chuyển sang chế độ Bluetooth thật.")
        }
    }

    private func applyDemoData() {
        deviceInfo = mockEngine.deviceInfo
        healthSnapshot = mockEngine.syncHealthSnapshot()
        watchfaces = mockEngine.watchfaces
        if weatherReport == nil {
            weatherReport = mockEngine.fallbackWeather()
        }
    }

    func showToast(_ message: String) {
        statusToast = message
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled {
                self.statusToast = nil
            }
        }
    }

    // MARK: - Credentials & Connection

    func saveCredentials(_ newCredentials: AuthCredentials) {
        credentials = newCredentials
        storageService.saveCredentials(newCredentials)
        showToast("Đã lưu Auth Key vào iOS Keychain.")
    }

    func resetCredentials() {
        storageService.clearCredentials()
        credentials = AuthCredentials(authKeyHex: "", deviceId: storageService.loadCredentials().deviceId)
        showToast("Đã xóa Auth Key khỏi Keychain.")
    }

    func connectToBand(_ band: DiscoveredBand) {
        guard credentials.isValid else {
            showToast("Auth Key phải gồm đúng 32 ký tự hex.")
            return
        }
        isDemoMode = false
        storageService.isDemoMode = false
        bleManager.connect(to: band, credentials: credentials)
    }

    // MARK: - Health & Telemetry Sync

    func syncAllHealthData() async {
        guard isBandReady else {
            showToast("Hãy kết nối đồng hồ hoặc bật Demo mode.")
            return
        }
        isSyncing = true
        defer { isSyncing = false }

        if isDemoMode {
            try? await Task.sleep(nanoseconds: 600_000_000)
            deviceInfo = mockEngine.deviceInfo
            healthSnapshot = mockEngine.syncHealthSnapshot()
            storageService.saveDeviceInfo(deviceInfo)
            storageService.saveHealthSnapshot(healthSnapshot)
            showToast("Đã đồng bộ dữ liệu sức khỏe mới nhất.")
        } else {
            do {
                let infoReply = try await bleManager.sendRequest(
                    WearPacket.buildGetDeviceInfo(),
                    expectType: .system,
                    expectSubtype: WearSubtype.deviceInfoResponse
                )
                deviceInfo = try WearPacket.parseDeviceInfo(infoReply)
                storageService.saveDeviceInfo(deviceInfo)

                let fitnessReply = try await bleManager.sendRequest(
                    WearPacket.buildGetTodaySummary(),
                    expectType: .fitness,
                    expectSubtype: WearSubtype.todaySummaryResponse
                )
                let summary = try WearPacket.parseFitnessTelemetry(fitnessReply)
                healthSnapshot.today = summary
                storageService.saveHealthSnapshot(healthSnapshot)
                showToast("Đồng bộ chỉ số từ Mi Band 10 thành công.")
            } catch {
                showToast("Lỗi đồng bộ: \(error.localizedDescription)")
            }
        }

        if preferences.autoSyncHealthKit {
            await syncHealthKit(silent: true)
        }
    }

    func syncHealthKit(silent: Bool = false) async {
        do {
            let count = try await healthKitManager.syncToHealthKit(snapshot: healthSnapshot)
            let now = Date()
            lastHealthKitSyncDate = now
            storageService.lastHealthKitSyncDate = now
            if !silent {
                showToast("Đã đồng bộ \(count) bản ghi sang Apple Health.")
            }
        } catch {
            if !silent {
                showToast("HealthKit: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Watchface Management

    func refreshWatchfaces() async {
        guard isBandReady else { return }
        do {
            watchfaces = try await watchfaceService.fetchWatchfaces(demoMode: isDemoMode)
        } catch {
            showToast("Không tải được danh sách mặt đồng hồ: \(error.localizedDescription)")
        }
    }

    func switchWatchface(to face: BandWatchface) async {
        guard isBandReady else {
            showToast("Chưa kết nối đồng hồ.")
            return
        }
        do {
            try await watchfaceService.activateWatchface(id: face.id, demoMode: isDemoMode)
            watchfaces = watchfaces.map { item in
                var copy = item
                copy.isActive = (item.id == face.id)
                return copy
            }
            showToast("Đã chuyển sang mặt đồng hồ \"\(face.name)\".")
        } catch {
            showToast("Lỗi chuyển mặt đồng hồ: \(error.localizedDescription)")
        }
    }

    func deleteWatchface(_ face: BandWatchface) async {
        guard isBandReady, face.canRemove else { return }
        do {
            try await watchfaceService.deleteWatchface(id: face.id, demoMode: isDemoMode)
            await refreshWatchfaces()
            showToast("Đã xóa mặt đồng hồ \"\(face.name)\".")
        } catch {
            showToast("Lỗi xóa mặt đồng hồ: \(error.localizedDescription)")
        }
    }

    func installWatchfaceFile(url: URL) async {
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer {
            if needsAccess { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            let fileName = url.lastPathComponent
            let displayName = url.deletingPathExtension().lastPathComponent
            saveToLocalLibrary(data: data, fileName: fileName, displayName: displayName, isPhotoGenerated: false)
            await pushWatchfaceBinary(data: data, fileName: fileName, displayName: displayName)
        } catch {
            showToast("Không đọc được file: \(error.localizedDescription)")
        }
    }

    func installSavedWatchface(_ item: SavedWatchfaceFile) async {
        let url = storageService.urlForSavedWatchface(fileName: item.fileName)
        do {
            let data = try Data(contentsOf: url)
            await pushWatchfaceBinary(data: data, fileName: item.fileName, displayName: item.name)
        } catch {
            showToast("Không tìm thấy file cục bộ: \(error.localizedDescription)")
        }
    }

    func deleteSavedWatchface(_ item: SavedWatchfaceFile) {
        storageService.deleteWatchfaceFile(fileName: item.fileName)
        savedWatchfaceFiles.removeAll { $0.id == item.id }
        storageService.saveWatchfaceMetadata(savedWatchfaceFiles)
        showToast("Đã xóa khỏi thư viện cục bộ.")
    }

    func installPhotoWatchface(image: UIImage, config: PhotoWatchfaceConfig, templateData: Data? = nil) async {
        do {
            let result = try PhotoWatchfaceBuilder.buildPackage(
                from: image,
                config: config,
                templateData: templateData
            )
            saveToLocalLibrary(
                data: result.packageData,
                fileName: result.suggestedFileName,
                displayName: config.title,
                isPhotoGenerated: true
            )
            await pushWatchfaceBinary(
                data: result.packageData,
                fileName: result.suggestedFileName,
                displayName: config.title
            )
        } catch {
            showToast("Lỗi tạo Photo Watchface: \(error.localizedDescription)")
        }
    }

    func exportPhotoWatchface(image: UIImage, config: PhotoWatchfaceConfig, templateData: Data? = nil) -> URL? {
        do {
            let result = try PhotoWatchfaceBuilder.buildPackage(
                from: image,
                config: config,
                templateData: templateData
            )
            let url = try storageService.saveWatchfaceBinary(result.packageData, fileName: result.suggestedFileName)
            saveToLocalLibrary(
                data: result.packageData,
                fileName: result.suggestedFileName,
                displayName: config.title,
                isPhotoGenerated: true
            )
            showToast("Đã xuất file \(result.suggestedFileName).")
            return url
        } catch {
            showToast("Lỗi xuất file: \(error.localizedDescription)")
            return nil
        }
    }

    func cancelWatchfaceTransfer() {
        watchfaceService.cancelTransfer()
    }

    private func pushWatchfaceBinary(data: Data, fileName: String, displayName: String) async {
        guard isBandReady else {
            showToast("Hãy kết nối Mi Band 10 hoặc bật Demo mode trước khi nạp.")
            return
        }
        transferPhase = .preparing
        isShowingTransferSheet = true
        do {
            try await watchfaceService.uploadWatchface(
                data: data,
                fileName: fileName,
                displayName: displayName,
                demoMode: isDemoMode
            ) { [weak self] phase in
                self?.transferPhase = phase
            }
            await refreshWatchfaces()
        } catch {
            transferPhase = .failed(error.localizedDescription)
        }
    }

    private func saveToLocalLibrary(data: Data, fileName: String, displayName: String, isPhotoGenerated: Bool) {
        guard (try? storageService.saveWatchfaceBinary(data, fileName: fileName)) != nil else { return }
        if !savedWatchfaceFiles.contains(where: { $0.fileName == fileName }) {
            let item = SavedWatchfaceFile(
                name: displayName,
                fileName: fileName,
                sizeBytes: data.count,
                isPhotoGenerated: isPhotoGenerated
            )
            savedWatchfaceFiles.insert(item, at: 0)
            storageService.saveWatchfaceMetadata(savedWatchfaceFiles)
        }
    }

    // MARK: - Device Controls

    func triggerFindBand() async {
        guard isBandReady else {
            showToast("Chưa kết nối đồng hồ.")
            return
        }
        isFindingBand = true
        if isDemoMode {
            bleManager.appendLog(.tx, summary: "[Demo] Rung tìm Mi Band 10")
            showToast("Đang rung đồng hồ Mi Band 10 (Demo)...")
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            isFindingBand = false
        } else {
            do {
                try await bleManager.sendPacket(WearPacket.buildFindBand(start: true))
                showToast("Đang gửi lệnh rung tìm đồng hồ...")
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                try? await bleManager.sendPacket(WearPacket.buildFindBand(start: false))
            } catch {
                showToast("Lỗi tìm đồng hồ: \(error.localizedDescription)")
            }
            isFindingBand = false
        }
    }

    func syncTimeNow() async {
        guard isBandReady else {
            showToast("Chưa kết nối đồng hồ.")
            return
        }
        if isDemoMode {
            bleManager.appendLog(.tx, summary: "[Demo] Đồng bộ thời gian hệ thống")
            showToast("Đã đồng bộ giờ với Mi Band 10 (Demo).")
        } else {
            do {
                try await bleManager.sendPacket(WearPacket.buildSyncTime(use24Hour: preferences.use24HourClock))
                showToast("Đã đồng bộ ngày giờ lên đồng hồ.")
            } catch {
                showToast("Lỗi đồng bộ giờ: \(error.localizedDescription)")
            }
        }
    }

    func syncWeatherNow() async {
        do {
            let report = try await weatherService.fetchWeather()
            weatherReport = report
            storageService.saveWeatherReport(report)
            if isDemoMode {
                bleManager.appendLog(.tx, summary: "[Demo] Đồng bộ thời tiết: \(report.cityName) \(report.currentTempC)°C")
                showToast("Đã cập nhật thời tiết \(report.cityName) (\(report.currentTempC)°C).")
            } else if bleManager.connectionState.isConnected {
                try await bleManager.sendPacket(WearPacket.buildWeatherSync(report: report))
                showToast("Đã đẩy thời tiết \(report.cityName) lên đồng hồ.")
            } else {
                showToast("Đã cập nhật thời tiết trên iPhone (chưa kết nối đồng hồ).")
            }
        } catch {
            if isDemoMode {
                let fallback = mockEngine.fallbackWeather()
                weatherReport = fallback
                storageService.saveWeatherReport(fallback)
                showToast("Đã dùng dữ liệu thời tiết mẫu (\(fallback.currentTempC)°C).")
            } else {
                showToast("Không lấy được thời tiết: \(error.localizedDescription)")
            }
        }
    }

    func saveAndSyncAlarms(_ updatedAlarms: [BandAlarm]) async {
        alarms = updatedAlarms
        storageService.saveAlarms(updatedAlarms)
        if isDemoMode {
            bleManager.appendLog(.tx, summary: "[Demo] Đồng bộ \(updatedAlarms.count) báo thức")
            showToast("Đã lưu & đồng bộ \(updatedAlarms.count) báo thức.")
        } else if bleManager.connectionState.isConnected {
            do {
                try await bleManager.sendPacket(WearPacket.buildSetAlarms(alarms: updatedAlarms))
                showToast("Đã đồng bộ \(updatedAlarms.count) báo thức lên Mi Band 10.")
            } catch {
                showToast("Lỗi đồng bộ báo thức: \(error.localizedDescription)")
            }
        } else {
            showToast("Đã lưu báo thức trên iPhone (sẽ đồng bộ khi kết nối).")
        }
    }

    func saveAndSyncPreferences(_ updated: DevicePreferences) async {
        preferences = updated
        storageService.savePreferences(updated)
        if isDemoMode {
            bleManager.appendLog(.tx, summary: "[Demo] Cập nhật tùy chọn thiết bị & thông báo")
        } else if bleManager.connectionState.isConnected {
            try? await bleManager.sendPacket(WearPacket.buildDevicePreferences(updated))
            try? await bleManager.sendPacket(WearPacket.buildNotificationSettings(prefs: updated))
        }
    }
}
