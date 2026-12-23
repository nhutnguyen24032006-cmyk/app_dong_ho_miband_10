import Foundation
import CryptoKit
import Security

enum XiaomiCryptoError: Error, LocalizedError {
    case invalidAuthKey
    case invalidRemotePublicKey
    case sessionNotEstablished
    case packetTooShort

    var errorDescription: String? {
        switch self {
        case .invalidAuthKey:
            return "Auth Key không hợp lệ (cần đúng 32 ký tự hex / 16 byte)."
        case .invalidRemotePublicKey:
            return "Khóa công khai ECDH của đồng hồ không hợp lệ."
        case .sessionNotEstablished:
            return "Phiên mã hóa BLE chưa được thiết lập."
        case .packetTooShort:
            return "Gói tin mã hóa quá ngắn."
        }
    }
}

struct XiaomiSessionKeys {
    let phoneEncryptKey: Data // 16 bytes
    let bandEncryptKey: Data  // 16 bytes
    let phoneIV: Data         // 4 bytes
    let bandIV: Data          // 4 bytes
}

final class XiaomiCrypto {
    static let tagLength = 4

    private let authKey: Data
    private var localPrivateKey = P256.KeyAgreement.PrivateKey()
    private var phoneNonce: Data = Data()
    private var bandNonce: Data = Data()
    private var sessionKeys: XiaomiSessionKeys?
    private var txCounter: UInt32 = 0
    private var rxCounter: UInt32 = 0

    var isEstablished: Bool {
        sessionKeys != nil
    }

    init(authKey: Data) throws {
        guard authKey.count == 16 else {
            throw XiaomiCryptoError.invalidAuthKey
        }
        self.authKey = authKey
    }

    func generatePhoneNonce() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let nonce = Data(bytes)
        self.phoneNonce = nonce
        return nonce
    }

    func localPublicKeyData() -> Data {
        localPrivateKey.publicKey.x963Representation
    }

    func resetSession() {
        localPrivateKey = P256.KeyAgreement.PrivateKey()
        sessionKeys = nil
        txCounter = 0
        rxCounter = 0
    }

    /// Derives session encryption keys and IVs using HKDF-SHA256 from the authKey and nonces (plus optional ECDH shared secret).
    @discardableResult
    func establishSession(bandNonce: Data, bandPublicKeyData: Data? = nil) throws -> XiaomiSessionKeys {
        self.bandNonce = bandNonce

        var ikm = Data()
        ikm.append(authKey)

        if let pubData = bandPublicKeyData, !pubData.isEmpty {
            let remoteKey: P256.KeyAgreement.PublicKey
            if pubData.count == 65 {
                remoteKey = try P256.KeyAgreement.PublicKey(x963Representation: pubData)
            } else if pubData.count == 64 {
                var prefixed = Data([0x04])
                prefixed.append(pubData)
                remoteKey = try P256.KeyAgreement.PublicKey(x963Representation: prefixed)
            } else {
                throw XiaomiCryptoError.invalidRemotePublicKey
            }
            let sharedSecret = try localPrivateKey.sharedSecretFromKeyAgreement(with: remoteKey)
            let sharedBytes = sharedSecret.withUnsafeBytes { Data($0) }
            ikm.append(sharedBytes)
        }

        var salt = Data()
        salt.append(phoneNonce)
        salt.append(bandNonce)

        let derivedKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: ikm),
            salt: salt,
            info: Data("miwear-auth".utf8),
            outputByteCount: 64
        )
        let raw = derivedKey.withUnsafeBytes { Data($0) }

        let keys = XiaomiSessionKeys(
            phoneEncryptKey: Data(raw[0..<16]),
            bandEncryptKey: Data(raw[16..<32]),
            phoneIV: Data(raw[32..<36]),
            bandIV: Data(raw[36..<40])
        )
        self.sessionKeys = keys
        self.txCounter = 0
        self.rxCounter = 0
        return keys
    }

    /// Computes HMAC-SHA256 auth confirmation sent during step 2 of Xiaomi BLE v2 handshake.
    func computeAuthConfirmation() throws -> Data {
        guard let keys = sessionKeys else {
            throw XiaomiCryptoError.sessionNotEstablished
        }
        let hmacKey = SymmetricKey(data: keys.phoneEncryptKey)
        var message = Data()
        message.append(bandNonce)
        message.append(phoneNonce)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: hmacKey)
        return Data(mac)
    }

    /// Encrypts an outgoing WearPacket payload with AES-128-CCM using rolling txCounter.
    /// Format returned: [ciphertext][4-byte tag]
    func encryptPacket(_ plaintext: Data, aad: Data = Data()) throws -> Data {
        guard let keys = sessionKeys else {
            throw XiaomiCryptoError.sessionNotEstablished
        }
        let nonce = Self.buildRollingNonce(iv: keys.phoneIV, counter: txCounter)
        txCounter &+= 1
        let (ciphertext, tag) = try AESCCM.encrypt(
            plaintext: plaintext,
            key: keys.phoneEncryptKey,
            nonce: nonce,
            aad: aad,
            tagLength: Self.tagLength
        )
        var out = Data(capacity: ciphertext.count + tag.count)
        out.append(ciphertext)
        out.append(tag)
        return out
    }

    /// Decrypts an incoming WearPacket payload with AES-128-CCM using rolling rxCounter.
    func decryptPacket(_ encrypted: Data, aad: Data = Data()) throws -> Data {
        guard let keys = sessionKeys else {
            throw XiaomiCryptoError.sessionNotEstablished
        }
        guard encrypted.count >= Self.tagLength else {
            throw XiaomiCryptoError.packetTooShort
        }
        let nonce = Self.buildRollingNonce(iv: keys.bandIV, counter: rxCounter)
        let splitIndex = encrypted.index(encrypted.endIndex, offsetBy: -Self.tagLength)
        let ciphertext = Data(encrypted[..<splitIndex])
        let tag = Data(encrypted[splitIndex...])
        let plaintext = try AESCCM.decrypt(
            ciphertext: ciphertext,
            tag: tag,
            key: keys.bandEncryptKey,
            nonce: nonce,
            aad: aad
        )
        rxCounter &+= 1
        return plaintext
    }

    /// Constructs Xiaomi's 12-byte AES-CCM nonce: iv[0..<4] + 4 zero bytes + counter (LE UInt32).
    static func buildRollingNonce(iv: Data, counter: UInt32) -> Data {
        var nonce = Data(capacity: 12)
        nonce.append(iv.prefix(4))
        if nonce.count < 4 {
            nonce.append(Data(repeating: 0, count: 4 - nonce.count))
        }
        nonce.append(contentsOf: [0x00, 0x00, 0x00, 0x00])
        var le = counter.littleEndian
        Swift.withUnsafeBytes(of: &le) { nonce.append(contentsOf: $0) }
        return nonce
    }
}
