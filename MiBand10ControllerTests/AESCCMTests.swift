import XCTest
@testable import MiBand10Controller

final class AESCCMTests: XCTestCase {
    /// RFC 3610 Section 8 Packet Vector #1 (M = 8, L = 2, Nonce = 13 bytes)
    func testRFC3610PacketVector1() throws {
        let key = try XCTUnwrap(Data(hexString: "C0C1C2C3C4C5C6C7C8C9CACBCCCDCECF"))
        let nonce = try XCTUnwrap(Data(hexString: "00000003020100A0A1A2A3A4A5"))
        let aad = try XCTUnwrap(Data(hexString: "0001020304050607"))
        let plaintext = try XCTUnwrap(Data(hexString: "08090A0B0C0D0E0F101112131415161718191A1B1C1D1E"))

        let expectedCiphertext = try XCTUnwrap(Data(hexString: "588C979A61C663D2F066D0C2C0F989806D5F6B61DAC384"))
        let expectedTag = try XCTUnwrap(Data(hexString: "17E8D12CFDF926E0"))

        let result = try AESCCM.encrypt(
            plaintext: plaintext,
            key: key,
            nonce: nonce,
            aad: aad,
            tagLength: 8
        )

        XCTAssertEqual(result.ciphertext, expectedCiphertext)
        XCTAssertEqual(result.tag, expectedTag)

        let decrypted = try AESCCM.decrypt(
            ciphertext: result.ciphertext,
            tag: result.tag,
            key: key,
            nonce: nonce,
            aad: aad
        )
        XCTAssertEqual(decrypted, plaintext)
    }

    func testXiaomiNonce12ByteTag4ByteRoundTripAndTamperRejection() throws {
        let key = try XCTUnwrap(Data(hexString: "00112233445566778899AABBCCDDEEFF"))
        let iv = try XCTUnwrap(Data(hexString: "A1B2C3D4"))
        let nonce = XiaomiCrypto.buildRollingNonce(iv: iv, counter: 7)
        XCTAssertEqual(nonce.count, 12)

        let plaintext = Data("MiBand10 BLE payload".utf8)
        let encrypted = try AESCCM.encrypt(plaintext: plaintext, key: key, nonce: nonce, tagLength: 4)
        XCTAssertEqual(encrypted.tag.count, 4)

        let decrypted = try AESCCM.decrypt(
            ciphertext: encrypted.ciphertext,
            tag: encrypted.tag,
            key: key,
            nonce: nonce
        )
        XCTAssertEqual(decrypted, plaintext)

        var badTag = encrypted.tag
        badTag[0] ^= 0xFF
        XCTAssertThrowsError(
            try AESCCM.decrypt(
                ciphertext: encrypted.ciphertext,
                tag: badTag,
                key: key,
                nonce: nonce
            )
        )
    }
}
