import XCTest
@testable import MiBand10Controller

final class XiaomiWearPacketTests: XCTestCase {
    func testCRC32KnownVector() {
        let data = Data("123456789".utf8)
        XCTAssertEqual(XiaomiTransportFramer.crc32(data), 0xCBF43926)
    }

    func testTransportFramerSplitAndReassemble() {
        let payload = Data((0..<520).map { UInt8($0 & 0xFF) })
        let frames = XiaomiTransportFramer.split(payload, maxFrameSize: 120)
        XCTAssertGreaterThan(frames.count, 1)

        let framer = XiaomiTransportFramer()
        var reassembled: Data?
        for frame in frames {
            reassembled = framer.appendFrame(frame)
        }
        XCTAssertEqual(reassembled, payload)
    }

    func testWearPacketEncodeDecodeRoundTrip() throws {
        let packet = WearPacket.buildSetWatchface(id: "wf_aurora_01", packetId: 99)
        let encoded = packet.encode()
        let decoded = try WearPacket.decode(from: encoded)
        XCTAssertEqual(decoded.type, .watchface)
        XCTAssertEqual(decoded.subtype, WearSubtype.setWatchface)
        XCTAssertEqual(decoded.packetId, 99)
        XCTAssertEqual(decoded.payload, packet.payload)
    }

    func testAlarmsRoundTrip() throws {
        let alarms = [
            BandAlarm(index: 0, hour: 6, minute: 30, isEnabled: true, repeatDays: [1, 2, 3, 4, 5], label: "Sáng", smartWake: true),
            BandAlarm(index: 1, hour: 8, minute: 15, isEnabled: false, repeatDays: [6, 7], label: "Cuối tuần", smartWake: false)
        ]
        let packet = WearPacket.buildSetAlarms(alarms: alarms)
        let parsed = try WearPacket.parseAlarms(packet)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].hour, 6)
        XCTAssertEqual(parsed[0].minute, 30)
        XCTAssertEqual(parsed[0].repeatDays, Set([1, 2, 3, 4, 5]))
        XCTAssertEqual(parsed[0].smartWake, true)
        XCTAssertEqual(parsed[1].label, "Cuối tuần")
        XCTAssertEqual(parsed[1].isEnabled, false)
    }

    func testAuthKeyValidation() {
        let valid = AuthCredentials(authKeyHex: "00112233445566778899aabbccddeeff", deviceId: "ios_test")
        XCTAssertTrue(valid.isValid)
        XCTAssertEqual(valid.authKeyBytes?.count, 16)

        let invalid = AuthCredentials(authKeyHex: "1234", deviceId: "ios_test")
        XCTAssertFalse(invalid.isValid)
    }
}
