import Foundation
import CoreBluetooth
import Combine

enum BLEError: Error, LocalizedError {
    case bluetoothUnavailable
    case notConnected
    case characteristicsMissing
    case missingAuthKey
    case handshakeTimeout
    case requestTimeout
    case encryptionFailed(Error)

    var errorDescription: String? {
        switch self {
        case .bluetoothUnavailable:
            return "Bluetooth chưa sẵn sàng hoặc chưa được cấp quyền."
        case .notConnected:
            return "Chưa kết nối tới Xiaomi Smart Band 10."
        case .characteristicsMissing:
            return "Không tìm thấy characteristic giao tiếp (0x0051 / 0x0052) trên thiết bị."
        case .missingAuthKey:
            return "Vui lòng nhập Auth Key 32 ký tự hex trước khi kết nối."
        case .handshakeTimeout:
            return "Quá thời gian chờ xác thực với đồng hồ."
        case .requestTimeout:
            return "Quá thời gian chờ phản hồi từ đồng hồ."
        case .encryptionFailed(let err):
            return "Lỗi mã hóa gói tin: \(err.localizedDescription)"
        }
    }
}

@MainActor
final class BLEManager: NSObject, ObservableObject {
    @Published private(set) var connectionState: ConnectionState = .disconnected
    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var discoveredBands: [DiscoveredBand] = []
    @Published private(set) var connectedPeripheralName: String?
    @Published private(set) var negotiatedWriteSize: Int = XiaomiConstants.defaultChunkPayloadSize
    @Published private(set) var logs: [BLELogEntry] = []

    var onPacketReceived: ((WearPacket) -> Void)?
    var onConnectionStateChanged: ((ConnectionState) -> Void)?

    private var centralManager: CBCentralManager!
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var notifyCharacteristic: CBCharacteristic?
    private var writeCharacteristic: CBCharacteristic?
    private var massNotifyCharacteristic: CBCharacteristic?
    private var massWriteCharacteristic: CBCharacteristic?

    private var activeCredentials: AuthCredentials?
    private var crypto: XiaomiCrypto?
    private let framer = XiaomiTransportFramer()
    private var nextPacketId: UInt32 = 1

    private var writeReadyContinuation: CheckedContinuation<Void, Never>?
    private var pendingWaiters: [String: CheckedContinuation<WearPacket, Error>] = [:]
    private let maxLogCount = 200

    override init() {
        super.init()
        self.centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - Logging

    func appendLog(_ direction: BLELogEntry.Direction, summary: String, hexPayload: String = "") {
        let entry = BLELogEntry(direction: direction, summary: summary, hexPayload: hexPayload)
        logs.insert(entry, at: 0)
        if logs.count > maxLogCount {
            logs.removeLast(logs.count - maxLogCount)
        }
    }

    func clearLogs() {
        logs.removeAll()
    }

    private func updateState(_ newState: ConnectionState) {
        connectionState = newState
        onConnectionStateChanged?(newState)
    }

    // MARK: - Scan / Connect / Disconnect

    func startScanning() {
        guard centralManager.state == .poweredOn else {
            appendLog(.error, summary: "Bluetooth chưa bật (state: \(centralManager.state.rawValue))")
            updateState(.error("Bluetooth chưa bật"))
            return
        }
        discoveredBands.removeAll()
        peripheralsById.removeAll()
        updateState(.scanning)
        appendLog(.info, summary: "Bắt đầu quét thiết bị Xiaomi Smart Band (0xFE95)...")
        centralManager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func stopScanning() {
        if centralManager.isScanning {
            centralManager.stopScan()
            appendLog(.info, summary: "Đã dừng quét Bluetooth.")
        }
        if case .scanning = connectionState {
            updateState(.disconnected)
        }
    }

    func connect(to band: DiscoveredBand, credentials: AuthCredentials) {
        guard let peripheral = peripheralsById[band.id] else {
            updateState(.error("Không tìm thấy thiết bị đã quét"))
            return
        }
        guard credentials.isValid else {
            updateState(.error("Auth Key không hợp lệ (cần 32 ký tự hex)"))
            return
        }
        stopScanning()
        activeCredentials = credentials
        connectedPeripheral = peripheral
        peripheral.delegate = self
        updateState(.connecting)
        appendLog(.info, summary: "Đang kết nối tới \(band.name)...")
        centralManager.connect(peripheral, options: nil)
    }

    func disconnect() {
        if let peripheral = connectedPeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
        resetSessionState()
        updateState(.disconnected)
        appendLog(.info, summary: "Đã ngắt kết nối.")
    }

    private func resetSessionState() {
        notifyCharacteristic = nil
        writeCharacteristic = nil
        massNotifyCharacteristic = nil
        massWriteCharacteristic = nil
        connectedPeripheralName = nil
        crypto?.resetSession()
        crypto = nil
        framer.reset()
        resumeAllPendingWaiters(with: .failure(BLEError.notConnected))
        if let cont = writeReadyContinuation {
            writeReadyContinuation = nil
            cont.resume()
        }
    }

    // MARK: - Packet Send / Request-Response

    func sendPacket(_ packet: WearPacket, encrypted: Bool = true, useMassChannel: Bool = false) async throws {
        guard let peripheral = connectedPeripheral, peripheral.state == .connected else {
            throw BLEError.notConnected
        }
        let targetChar: CBCharacteristic?
        if useMassChannel, let massChar = massWriteCharacteristic {
            targetChar = massChar
        } else {
            targetChar = writeCharacteristic
        }
        guard let characteristic = targetChar else {
            throw BLEError.characteristicsMissing
        }

        let rawEncoded = packet.encode()
        let wireData: Data
        if encrypted {
            guard let crypto = crypto, crypto.isEstablished else {
                throw BLEError.encryptionFailed(XiaomiCryptoError.sessionNotEstablished)
            }
            wireData = try crypto.encryptPacket(rawEncoded)
        } else {
            wireData = rawEncoded
        }

        let maxLen = max(20, peripheral.maximumWriteValueLength(for: .withoutResponse))
        negotiatedWriteSize = min(maxLen, XiaomiConstants.maxChunkPayloadSize)
        let frames = XiaomiTransportFramer.split(wireData, maxFrameSize: negotiatedWriteSize)

        let writeType: CBCharacteristicWriteType = characteristic.properties.contains(.writeWithoutResponse)
            ? .withoutResponse
            : .withResponse

        appendLog(
            .tx,
            summary: "type=\(packet.type) sub=\(packet.subtype) (\(wireData.count)B, \(frames.count) frame)",
            hexPayload: wireData.prefix(32).spacedHexString
        )

        for frame in frames {
            if writeType == .withoutResponse && !peripheral.canSendWriteWithoutResponse {
                await waitForWriteReady()
            }
            peripheral.writeValue(frame, for: characteristic, type: writeType)
        }
    }

    func sendRequest(
        _ packet: WearPacket,
        expectType: WearPacketType,
        expectSubtype: UInt32,
        encrypted: Bool = true,
        timeoutSeconds: TimeInterval = 6.0
    ) async throws -> WearPacket {
        let key = "\(expectType.rawValue)_\(expectSubtype)"
        let packetToSend = WearPacket(
            type: packet.type,
            subtype: packet.subtype,
            packetId: packet.packetId == 0 ? allocatePacketId() : packet.packetId,
            payload: packet.payload
        )

        return try await withCheckedThrowingContinuation { continuation in
            pendingWaiters[key] = continuation

            Task { @MainActor [weak self] in
                guard let self = self else { return }
                do {
                    try await self.sendPacket(packetToSend, encrypted: encrypted)
                } catch {
                    if let waiter = self.pendingWaiters.removeValue(forKey: key) {
                        waiter.resume(throwing: error)
                    }
                    return
                }

                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                if let waiter = self.pendingWaiters.removeValue(forKey: key) {
                    waiter.resume(throwing: BLEError.requestTimeout)
                }
            }
        }
    }

    private func allocatePacketId() -> UInt32 {
        let id = nextPacketId
        nextPacketId &+= 1
        if nextPacketId == 0 { nextPacketId = 1 }
        return id
    }

    private func waitForWriteReady() async {
        await withCheckedContinuation { continuation in
            writeReadyContinuation = continuation
        }
    }

    private func resumeAllPendingWaiters(with result: Result<WearPacket, Error>) {
        let current = pendingWaiters
        pendingWaiters.removeAll()
        for (_, cont) in current {
            cont.resume(with: result)
        }
    }

    // MARK: - Auth Handshake

    private func beginAuthHandshake() async {
        guard let credentials = activeCredentials, let authKeyBytes = credentials.authKeyBytes else {
            updateState(.error("Thiếu Auth Key"))
            return
        }
        updateState(.authenticating)
        appendLog(.info, summary: "Bắt đầu xác thực ECDH + HKDF + AES-CCM...")

        do {
            let cryptoEngine = try XiaomiCrypto(authKey: authKeyBytes)
            self.crypto = cryptoEngine

            let phoneNonce = cryptoEngine.generatePhoneNonce()
            let phonePub = cryptoEngine.localPublicKeyData()
            let step1 = WearPacket.buildAuthNonceRequest(
                phoneNonce: phoneNonce,
                phonePublicKey: phonePub,
                deviceId: credentials.deviceId
            )

            let nonceReply = try await sendRequest(
                step1,
                expectType: .account,
                expectSubtype: WearSubtype.authNonceResponse,
                encrypted: false,
                timeoutSeconds: 8.0
            )
            let parsed = try WearPacket.parseAuthResponse(nonceReply)
            try cryptoEngine.establishSession(bandNonce: parsed.bandNonce, bandPublicKeyData: parsed.bandPublicKey)

            let hmac = try cryptoEngine.computeAuthConfirmation()
            let step2 = WearPacket.buildAuthVerifyRequest(confirmationHMAC: hmac)
            _ = try await sendRequest(
                step2,
                expectType: .account,
                expectSubtype: WearSubtype.authVerifyResponse,
                encrypted: false,
                timeoutSeconds: 8.0
            )

            updateState(.connected)
            appendLog(.info, summary: "Xác thực hoàn tất! Phiên mã hóa AES-128-CCM đã sẵn sàng.")
        } catch {
            appendLog(.error, summary: "Xác thực thất bại: \(error.localizedDescription)")
            updateState(.error(error.localizedDescription))
        }
    }

    private func handleIncomingData(_ raw: Data) {
        guard let fullPayload = framer.appendFrame(raw) else { return }

        let decodedData: Data
        if let crypto = crypto, crypto.isEstablished {
            if let decrypted = try? crypto.decryptPacket(fullPayload) {
                decodedData = decrypted
            } else {
                decodedData = fullPayload
            }
        } else {
            decodedData = fullPayload
        }

        do {
            let packet = try WearPacket.decode(from: decodedData)
            appendLog(
                .rx,
                summary: "type=\(packet.type) sub=\(packet.subtype) (\(decodedData.count)B)",
                hexPayload: decodedData.prefix(32).spacedHexString
            )

            let key = "\(packet.type.rawValue)_\(packet.subtype)"
            if let waiter = pendingWaiters.removeValue(forKey: key) {
                waiter.resume(returning: packet)
            } else {
                onPacketReceived?(packet)
            }
        } catch {
            appendLog(
                .error,
                summary: "Không thể giải mã WearPacket: \(error.localizedDescription)",
                hexPayload: decodedData.prefix(32).spacedHexString
            )
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            self.bluetoothState = state
            if state == .poweredOff {
                self.resetSessionState()
                self.updateState(.disconnected)
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let name = advName ?? peripheral.name ?? ""

        let looksLikeXiaomi = serviceUUIDs.contains(XiaomiConstants.serviceUUID)
            || name.localizedCaseInsensitiveContains("band")
            || name.localizedCaseInsensitiveContains("xiaomi")
            || name.localizedCaseInsensitiveContains("mi smart")
            || name.localizedCaseInsensitiveContains("redmi")

        guard looksLikeXiaomi else { return }

        let displayName = name.isEmpty ? "Thiết bị Xiaomi (0xFE95)" : name
        let macData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let macHint = macData.map { $0.suffix(6).spacedHexString }
        let rssiValue = RSSI.intValue
        let id = peripheral.identifier

        Task { @MainActor in
            self.peripheralsById[id] = peripheral
            let band = DiscoveredBand(id: id, name: displayName, rssi: rssiValue, macAddressHint: macHint)
            if let existingIndex = self.discoveredBands.firstIndex(where: { $0.id == id }) {
                self.discoveredBands[existingIndex] = band
            } else {
                self.discoveredBands.append(band)
                self.appendLog(.info, summary: "Tìm thấy \(displayName) (RSSI: \(rssiValue) dBm)")
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let name = peripheral.name ?? "Xiaomi Smart Band 10"
        Task { @MainActor in
            self.connectedPeripheralName = name
            self.appendLog(.info, summary: "Đã kết nối GATT tới \(name). Đang tìm service 0xFE95...")
            peripheral.discoverServices([XiaomiConstants.serviceUUID])
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        let msg = error?.localizedDescription ?? "Không rõ lỗi"
        Task { @MainActor in
            self.resetSessionState()
            self.appendLog(.error, summary: "Kết nối thất bại: \(msg)")
            self.updateState(.error(msg))
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        let msg = error?.localizedDescription
        Task { @MainActor in
            self.resetSessionState()
            if let msg = msg {
                self.appendLog(.error, summary: "Mất kết nối: \(msg)")
            } else {
                self.appendLog(.info, summary: "Đồng hồ đã ngắt kết nối.")
            }
            self.updateState(.disconnected)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            let msg = error.localizedDescription
            Task { @MainActor in
                self.appendLog(.error, summary: "Lỗi tìm service: \(msg)")
                self.updateState(.error(msg))
            }
            return
        }
        guard let services = peripheral.services else { return }
        for service in services where service.uuid == XiaomiConstants.serviceUUID {
            peripheral.discoverCharacteristics(
                [
                    XiaomiConstants.notifyCharacteristicUUID,
                    XiaomiConstants.writeCharacteristicUUID,
                    XiaomiConstants.massNotifyCharacteristicUUID,
                    XiaomiConstants.massWriteCharacteristicUUID
                ],
                for: service
            )
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        if let error = error {
            let msg = error.localizedDescription
            Task { @MainActor in
                self.appendLog(.error, summary: "Lỗi tìm characteristic: \(msg)")
                self.updateState(.error(msg))
            }
            return
        }
        guard let chars = service.characteristics else { return }
        for ch in chars {
            if ch.uuid == XiaomiConstants.notifyCharacteristicUUID {
                Task { @MainActor in self.notifyCharacteristic = ch }
                peripheral.setNotifyValue(true, for: ch)
            } else if ch.uuid == XiaomiConstants.writeCharacteristicUUID {
                Task { @MainActor in self.writeCharacteristic = ch }
            } else if ch.uuid == XiaomiConstants.massNotifyCharacteristicUUID {
                Task { @MainActor in self.massNotifyCharacteristic = ch }
                peripheral.setNotifyValue(true, for: ch)
            } else if ch.uuid == XiaomiConstants.massWriteCharacteristicUUID {
                Task { @MainActor in self.massWriteCharacteristic = ch }
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard characteristic.uuid == XiaomiConstants.notifyCharacteristicUUID else { return }
        if let error = error {
            let msg = error.localizedDescription
            Task { @MainActor in
                self.appendLog(.error, summary: "Không bật được notify 0x0051: \(msg)")
                self.updateState(.error(msg))
            }
            return
        }
        Task { @MainActor in
            await self.beginAuthHandshake()
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, let value = characteristic.value else { return }
        Task { @MainActor in
            self.handleIncomingData(value)
        }
    }

    nonisolated func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        Task { @MainActor in
            if let cont = self.writeReadyContinuation {
                self.writeReadyContinuation = nil
                cont.resume()
            }
        }
    }
}
