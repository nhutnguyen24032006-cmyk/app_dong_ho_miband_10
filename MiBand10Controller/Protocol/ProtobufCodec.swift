import Foundation

enum ProtobufError: Error, LocalizedError, Equatable {
    case unexpectedEndOfData
    case invalidWireType(UInt8)
    case varintOverflow
    case invalidUTF8String
    case malformedField

    var errorDescription: String? {
        switch self {
        case .unexpectedEndOfData:
            return "Dữ liệu Protobuf bị cắt ngắn."
        case .invalidWireType(let type):
            return "Loại trường Protobuf không hợp lệ: \(type)."
        case .varintOverflow:
            return "Giá trị varint vượt quá 64 bit."
        case .invalidUTF8String:
            return "Chuỗi UTF-8 trong Protobuf không hợp lệ."
        case .malformedField:
            return "Trường Protobuf bị lỗi định dạng."
        }
    }
}

enum ProtobufWireType: UInt8 {
    case varint = 0
    case fixed64 = 1
    case lengthDelimited = 2
    case fixed32 = 5
}

struct ProtobufField: Equatable {
    let fieldNumber: UInt32
    let wireType: ProtobufWireType
    let varintValue: UInt64?
    let fixed32Value: UInt32?
    let fixed64Value: UInt64?
    let dataValue: Data?

    var uint32Value: UInt32? {
        varintValue.map { UInt32(truncatingIfNeeded: $0) }
    }

    var int32Value: Int32? {
        varintValue.map { Int32(bitPattern: UInt32(truncatingIfNeeded: $0)) }
    }

    var intValue: Int? {
        varintValue.map { Int(Int64(bitPattern: $0)) }
    }

    var boolValue: Bool? {
        varintValue.map { $0 != 0 }
    }

    var stringValue: String? {
        guard let data = dataValue else { return nil }
        return String(data: data, encoding: .utf8)
    }

    var floatValue: Float? {
        fixed32Value.map { Float(bitPattern: $0) }
    }

    func nestedFields() throws -> [ProtobufField] {
        guard let data = dataValue else { return [] }
        var reader = ProtobufReader(data: data)
        return try reader.readFields()
    }
}

struct ProtobufWriter {
    private(set) var data = Data()

    mutating func writeRawVarint(_ value: UInt64) {
        var v = value
        while true {
            var byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 {
                byte |= 0x80
                data.append(byte)
            } else {
                data.append(byte)
                break
            }
        }
    }

    mutating func writeTag(fieldNumber: UInt32, wireType: ProtobufWireType) {
        let tag = (UInt64(fieldNumber) << 3) | UInt64(wireType.rawValue)
        writeRawVarint(tag)
    }

    mutating func writeVarint(fieldNumber: UInt32, value: UInt64) {
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeRawVarint(value)
    }

    mutating func writeUInt32(fieldNumber: UInt32, value: UInt32) {
        writeVarint(fieldNumber: fieldNumber, value: UInt64(value))
    }

    mutating func writeInt32(fieldNumber: UInt32, value: Int32) {
        writeVarint(fieldNumber: fieldNumber, value: UInt64(bitPattern: Int64(value)))
    }

    mutating func writeBool(fieldNumber: UInt32, value: Bool) {
        writeVarint(fieldNumber: fieldNumber, value: value ? 1 : 0)
    }

    mutating func writeFixed32(fieldNumber: UInt32, value: UInt32) {
        writeTag(fieldNumber: fieldNumber, wireType: .fixed32)
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func writeFloat(fieldNumber: UInt32, value: Float) {
        writeFixed32(fieldNumber: fieldNumber, value: value.bitPattern)
    }

    mutating func writeBytes(fieldNumber: UInt32, value: Data) {
        writeTag(fieldNumber: fieldNumber, wireType: .lengthDelimited)
        writeRawVarint(UInt64(value.count))
        data.append(value)
    }

    mutating func writeString(fieldNumber: UInt32, value: String) {
        let utf8 = Data(value.utf8)
        writeBytes(fieldNumber: fieldNumber, value: utf8)
    }

    mutating func writeMessage(fieldNumber: UInt32, build: (inout ProtobufWriter) -> Void) {
        var nested = ProtobufWriter()
        build(&nested)
        writeBytes(fieldNumber: fieldNumber, value: nested.data)
    }
}

struct ProtobufReader {
    private let bytes: [UInt8]
    private var offset: Int = 0

    init(data: Data) {
        self.bytes = Array(data)
    }

    var isAtEnd: Bool {
        offset >= bytes.count
    }

    mutating func readRawVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            guard offset < bytes.count else {
                throw ProtobufError.unexpectedEndOfData
            }
            let byte = bytes[offset]
            offset += 1
            if shift >= 64 {
                throw ProtobufError.varintOverflow
            }
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 {
                return result
            }
            shift += 7
        }
    }

    private mutating func readBytes(count: Int) throws -> Data {
        guard count >= 0, offset + count <= bytes.count else {
            throw ProtobufError.unexpectedEndOfData
        }
        let slice = bytes[offset ..< (offset + count)]
        offset += count
        return Data(slice)
    }

    mutating func readFields() throws -> [ProtobufField] {
        var fields: [ProtobufField] = []
        while !isAtEnd {
            let tag = try readRawVarint()
            let fieldNumber = UInt32(truncatingIfNeeded: tag >> 3)
            let rawWireType = UInt8(tag & 0x07)
            guard fieldNumber > 0 else {
                throw ProtobufError.malformedField
            }
            guard let wireType = ProtobufWireType(rawValue: rawWireType) else {
                throw ProtobufError.invalidWireType(rawWireType)
            }

            switch wireType {
            case .varint:
                let value = try readRawVarint()
                fields.append(ProtobufField(
                    fieldNumber: fieldNumber,
                    wireType: .varint,
                    varintValue: value,
                    fixed32Value: nil,
                    fixed64Value: nil,
                    dataValue: nil
                ))
            case .fixed32:
                let raw = try readBytes(count: 4)
                let val = raw.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
                fields.append(ProtobufField(
                    fieldNumber: fieldNumber,
                    wireType: .fixed32,
                    varintValue: nil,
                    fixed32Value: val,
                    fixed64Value: nil,
                    dataValue: nil
                ))
            case .fixed64:
                let raw = try readBytes(count: 8)
                let val = raw.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian }
                fields.append(ProtobufField(
                    fieldNumber: fieldNumber,
                    wireType: .fixed64,
                    varintValue: nil,
                    fixed32Value: nil,
                    fixed64Value: val,
                    dataValue: nil
                ))
            case .lengthDelimited:
                let length = Int(try readRawVarint())
                let data = try readBytes(count: length)
                fields.append(ProtobufField(
                    fieldNumber: fieldNumber,
                    wireType: .lengthDelimited,
                    varintValue: nil,
                    fixed32Value: nil,
                    fixed64Value: nil,
                    dataValue: data
                ))
            }
        }
        return fields
    }
}

extension Array where Element == ProtobufField {
    func firstField(_ number: UInt32) -> ProtobufField? {
        first(where: { $0.fieldNumber == number })
    }

    func allFields(_ number: UInt32) -> [ProtobufField] {
        filter { $0.fieldNumber == number }
    }
}
