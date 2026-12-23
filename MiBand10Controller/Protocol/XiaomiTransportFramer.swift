import Foundation

/// Handles BLE MTU framing, chunking, reassembly, and IEEE 802.3 CRC32 verification.
/// Frame header layout (4 bytes):
/// - byte 0: magic/version (0xA5)
/// - byte 1: sequence index (0-based)
/// - byte 2: total frame count
/// - byte 3: flags (0x01 = single/start, 0x02 = continuation, 0x04 = final)
final class XiaomiTransportFramer {
    static let frameMagic: UInt8 = 0xA5
    static let headerSize: Int = 4

    private var expectedTotal: Int = 0
    private var nextSequence: Int = 0
    private var buffer = Data()

    /// Splits a full packet into MTU-safe BLE frames.
    static func split(_ payload: Data, maxFrameSize: Int) -> [Data] {
        let usableMTU = max(20, maxFrameSize)
        let chunkCapacity = usableMTU - headerSize

        if payload.isEmpty {
            return [Data([frameMagic, 0, 1, 0x05])]
        }

        let totalFrames = Int(ceil(Double(payload.count) / Double(chunkCapacity)))
        let clampedTotal = min(totalFrames, 255)
        var frames: [Data] = []
        frames.reserveCapacity(clampedTotal)

        var offset = 0
        for seq in 0..<clampedTotal {
            let end = min(offset + chunkCapacity, payload.count)
            let slice = payload[offset..<end]
            var flags: UInt8 = 0
            if seq == 0 { flags |= 0x01 }
            if seq > 0 { flags |= 0x02 }
            if seq == clampedTotal - 1 { flags |= 0x04 }

            var frame = Data(capacity: headerSize + slice.count)
            frame.append(frameMagic)
            frame.append(UInt8(seq & 0xFF))
            frame.append(UInt8(clampedTotal & 0xFF))
            frame.append(flags)
            frame.append(slice)
            frames.append(frame)
            offset = end
        }
        return frames
    }

    /// Feeds one incoming BLE notification frame. Returns complete payload once the final frame arrives.
    func appendFrame(_ frame: Data) -> Data? {
        guard frame.count >= Self.headerSize else {
            return frame
        }
        let magic = frame[frame.startIndex]
        // Pass through unframed raw protobuf packets if firmware omits header
        guard magic == Self.frameMagic else {
            return frame
        }

        let seq = Int(frame[frame.startIndex + 1])
        let total = Int(frame[frame.startIndex + 2])
        let body = frame[(frame.startIndex + Self.headerSize)...]

        if seq == 0 {
            buffer.removeAll(keepingCapacity: true)
            expectedTotal = total
            nextSequence = 0
        }

        guard total == expectedTotal, seq == nextSequence else {
            reset()
            return nil
        }

        buffer.append(body)
        nextSequence += 1

        if nextSequence >= expectedTotal {
            let complete = buffer
            reset()
            return complete
        }
        return nil
    }

    func reset() {
        expectedTotal = 0
        nextSequence = 0
        buffer.removeAll(keepingCapacity: false)
    }

    /// Standard IEEE 802.3 CRC32 (matches "123456789" -> 0xCBF43926).
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                if (crc & 1) != 0 {
                    crc = (crc >> 1) ^ 0xEDB88320
                } else {
                    crc >>= 1
                }
            }
        }
        return ~crc
    }
}
