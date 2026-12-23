import XCTest
@testable import MiBand10Controller

final class ProtobufCodecTests: XCTestCase {
    func testRoundTripPrimitivesAndNestedMessage() throws {
        var writer = ProtobufWriter()
        writer.writeUInt32(fieldNumber: 1, value: 42)
        writer.writeInt32(fieldNumber: 2, value: -12)
        writer.writeBool(fieldNumber: 3, value: true)
        writer.writeString(fieldNumber: 4, value: "Xiaomi Smart Band 10")
        writer.writeBytes(fieldNumber: 5, value: Data([0xDE, 0xAD, 0xBE, 0xEF]))
        writer.writeFixed32(fieldNumber: 6, value: 0x12345678)
        writer.writeMessage(fieldNumber: 7) { nested in
            nested.writeString(fieldNumber: 1, value: "wf_01")
            nested.writeBool(fieldNumber: 2, value: true)
        }

        var reader = ProtobufReader(data: writer.data)
        let fields = try reader.readFields()

        XCTAssertEqual(fields.firstField(1)?.uint32Value, 42)
        XCTAssertEqual(fields.firstField(2)?.int32Value, -12)
        XCTAssertEqual(fields.firstField(3)?.boolValue, true)
        XCTAssertEqual(fields.firstField(4)?.stringValue, "Xiaomi Smart Band 10")
        XCTAssertEqual(fields.firstField(5)?.dataValue, Data([0xDE, 0xAD, 0xBE, 0xEF]))
        XCTAssertEqual(fields.firstField(6)?.fixed32Value, 0x12345678)

        let nestedFields = try XCTUnwrap(fields.firstField(7)).nestedFields()
        XCTAssertEqual(nestedFields.firstField(1)?.stringValue, "wf_01")
        XCTAssertEqual(nestedFields.firstField(2)?.boolValue, true)
    }

    func testTruncatedVarintThrows() {
        var reader = ProtobufReader(data: Data([0x08, 0x80]))
        XCTAssertThrowsError(try reader.readFields())
    }
}
