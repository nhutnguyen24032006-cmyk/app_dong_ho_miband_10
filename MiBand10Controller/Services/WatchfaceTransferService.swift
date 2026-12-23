import Foundation

enum WatchfaceTransferError: Error, LocalizedError {
    case emptyFile
    case transferRejected(UInt32)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .emptyFile:
            return "File mặt đồng hồ rỗng."
        case .transferRejected(let code):
            return "Đồng hồ từ chối file mặt đồng hồ (mã trạng thái: \(code))."
        case .cancelled:
            return "Đã hủy truyền mặt đồng hồ."
        }
    }
}

@MainActor
final class WatchfaceTransferService {
    private let bleManager: BLEManager
    private let mockEngine: MockBandEngine
    private var isCancelled = false

    init(bleManager: BLEManager, mockEngine: MockBandEngine) {
        self.bleManager = bleManager
        self.mockEngine = mockEngine
    }

    func cancelTransfer() {
        isCancelled = true
    }

    func fetchWatchfaces(demoMode: Bool) async throws -> [BandWatchface] {
        if demoMode {
            try await Task.sleep(nanoseconds: 250_000_000)
            return mockEngine.watchfaces
        }
        let req = WearPacket.buildGetWatchfaceList()
        let resp = try await bleManager.sendRequest(
            req,
            expectType: .watchface,
            expectSubtype: WearSubtype.watchfaceListResponse
        )
        return try WearPacket.parseWatchfaceList(resp)
    }

    func activateWatchface(id: String, demoMode: Bool) async throws {
        if demoMode {
            try await Task.sleep(nanoseconds: 300_000_000)
            mockEngine.activateWatchface(id: id)
            return
        }
        let req = WearPacket.buildSetWatchface(id: id)
        _ = try await bleManager.sendRequest(
            req,
            expectType: .watchface,
            expectSubtype: WearSubtype.watchfaceActionResult
        )
    }

    func deleteWatchface(id: String, demoMode: Bool) async throws {
        if demoMode {
            try await Task.sleep(nanoseconds: 250_000_000)
            mockEngine.deleteWatchface(id: id)
            return
        }
        let req = WearPacket.buildDeleteWatchface(id: id)
        _ = try await bleManager.sendRequest(
            req,
            expectType: .watchface,
            expectSubtype: WearSubtype.watchfaceActionResult
        )
    }

    func uploadWatchface(
        data: Data,
        fileName: String,
        displayName: String,
        demoMode: Bool,
        onProgress: @escaping (WatchfaceTransferPhase) -> Void
    ) async throws {
        guard !data.isEmpty else {
            throw WatchfaceTransferError.emptyFile
        }
        isCancelled = false

        let totalBytes = data.count
        let crc = XiaomiTransportFramer.crc32(data)
        onProgress(.preparing)

        if demoMode {
            try await simulateUpload(totalBytes: totalBytes, fileName: fileName, displayName: displayName, onProgress: onProgress)
            return
        }

        // 1. Prepare Mass Transfer session
        let preparePacket = WearPacket.buildMassPrepare(
            fileSize: totalBytes,
            crc32: crc,
            type: 1,
            filename: fileName
        )
        let prepareReply = try await bleManager.sendRequest(
            preparePacket,
            expectType: .mass,
            expectSubtype: WearSubtype.massPrepareAck,
            timeoutSeconds: 10.0
        )
        let ack = try WearPacket.parseMassAck(prepareReply)
        guard ack.accepted else {
            throw WatchfaceTransferError.transferRejected(ack.statusCode)
        }

        // 2. Chunked upload with throughput measurement
        let chunkSize = max(120, min(bleManager.negotiatedWriteSize - 16, XiaomiConstants.maxChunkPayloadSize - 16))
        var offset = max(0, min(ack.resumeOffset, totalBytes))
        var sequence: UInt32 = 0
        let startTime = Date()

        while offset < totalBytes {
            if isCancelled {
                onProgress(.failed(WatchfaceTransferError.cancelled.localizedDescription))
                throw WatchfaceTransferError.cancelled
            }
            let end = min(offset + chunkSize, totalBytes)
            let chunk = Data(data[offset..<end])
            let chunkPacket = WearPacket.buildMassChunk(offset: offset, sequence: sequence, data: chunk)

            try await bleManager.sendPacket(chunkPacket, encrypted: true, useMassChannel: true)
            offset = end
            sequence &+= 1

            let elapsed = max(0.05, Date().timeIntervalSince(startTime))
            let speed = Double(offset) / elapsed
            onProgress(.transferring(sentBytes: offset, totalBytes: totalBytes, bytesPerSecond: speed))

            // Periodic flow-control yield to avoid starving BLE queue
            if sequence % 8 == 0 {
                try await Task.sleep(nanoseconds: 15_000_000)
            }
        }

        // 3. Verify CRC32 on band
        onProgress(.verifying)
        let finishPacket = WearPacket.buildMassFinish(crc32: crc)
        let finishReply = try await bleManager.sendRequest(
            finishPacket,
            expectType: .mass,
            expectSubtype: WearSubtype.massFinishAck,
            timeoutSeconds: 15.0
        )
        let finishAck = try WearPacket.parseMassAck(finishReply)
        guard finishAck.accepted else {
            throw WatchfaceTransferError.transferRejected(finishAck.statusCode)
        }

        // 4. Activate
        onProgress(.activating)
        let faceId = fileName.replacingOccurrences(of: ".bin", with: "").replacingOccurrences(of: ".face", with: "")
        try? await activateWatchface(id: faceId, demoMode: false)
        onProgress(.completed)
    }

    private func simulateUpload(
        totalBytes: Int,
        fileName: String,
        displayName: String,
        onProgress: @escaping (WatchfaceTransferPhase) -> Void
    ) async throws {
        try await Task.sleep(nanoseconds: 350_000_000)
        let steps = 20
        let chunk = max(1, totalBytes / steps)
        let start = Date()
        var sent = 0

        for _ in 0..<steps {
            if isCancelled {
                onProgress(.failed(WatchfaceTransferError.cancelled.localizedDescription))
                throw WatchfaceTransferError.cancelled
            }
            sent = min(totalBytes, sent + chunk)
            let elapsed = max(0.08, Date().timeIntervalSince(start))
            let bps = Double(sent) / elapsed
            onProgress(.transferring(sentBytes: sent, totalBytes: totalBytes, bytesPerSecond: bps))
            try await Task.sleep(nanoseconds: 90_000_000)
        }

        onProgress(.verifying)
        try await Task.sleep(nanoseconds: 450_000_000)
        onProgress(.activating)
        try await Task.sleep(nanoseconds: 400_000_000)

        mockEngine.addAndActivateCustomWatchface(
            id: "custom_\(Int(Date().timeIntervalSince1970))",
            name: displayName,
            sizeBytes: totalBytes
        )
        onProgress(.completed)
    }
}
