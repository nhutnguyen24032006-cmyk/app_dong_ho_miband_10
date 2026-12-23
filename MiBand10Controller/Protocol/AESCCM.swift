import Foundation
import CommonCrypto

enum AESCCMError: Error, LocalizedError, Equatable {
    case invalidKeyLength
    case invalidNonceLength
    case invalidTagLength
    case payloadTooLarge
    case cryptoOperationFailed(Int32)
    case authenticationFailed

    var errorDescription: String? {
        switch self {
        case .invalidKeyLength:
            return "Khóa AES-128 phải dài đúng 16 byte."
        case .invalidNonceLength:
            return "Nonce AES-CCM phải từ 7 đến 13 byte."
        case .invalidTagLength:
            return "Độ dài tag AES-CCM phải là số chẵn trong khoảng 4..16 byte."
        case .payloadTooLarge:
            return "Kích thước dữ liệu vượt quá giới hạn độ dài q của nonce."
        case .cryptoOperationFailed(let status):
            return "Lỗi CommonCrypto AES-ECB: mã \(status)."
        case .authenticationFailed:
            return "Xác thực tag AES-CCM thất bại (gói tin bị sai khóa hoặc bị thay đổi)."
        }
    }
}

/// Pure Swift RFC 3610 AES-128-CCM implementation backed by CommonCrypto AES-ECB.
enum AESCCM {
    static let blockSize = 16

    static func encrypt(
        plaintext: Data,
        key: Data,
        nonce: Data,
        aad: Data = Data(),
        tagLength: Int = 4
    ) throws -> (ciphertext: Data, tag: Data) {
        try validateParameters(key: key, nonce: nonce, tagLength: tagLength, payloadLength: plaintext.count)
        let q = 15 - nonce.count

        // 1. Compute CBC-MAC (T)
        let t = try computeCBCMAC(
            key: key,
            nonce: nonce,
            aad: aad,
            plaintext: plaintext,
            tagLength: tagLength,
            q: q
        )

        // 2. Compute S_0 and encrypt tag: U = T ^ S_0[0..<M]
        let a0 = makeCounterBlock(nonce: nonce, counter: 0, q: q)
        let s0 = try aesECBEncryptBlock(a0, key: key)
        var tag = Data(count: tagLength)
        for i in 0..<tagLength {
            tag[i] = t[i] ^ s0[i]
        }

        // 3. Encrypt payload in CTR mode starting from counter = 1
        let ciphertext = try ctrCrypt(input: plaintext, key: key, nonce: nonce, q: q)
        return (ciphertext, tag)
    }

    static func decrypt(
        ciphertext: Data,
        tag: Data,
        key: Data,
        nonce: Data,
        aad: Data = Data()
    ) throws -> Data {
        let tagLength = tag.count
        try validateParameters(key: key, nonce: nonce, tagLength: tagLength, payloadLength: ciphertext.count)
        let q = 15 - nonce.count

        // 1. Decrypt payload using CTR mode
        let plaintext = try ctrCrypt(input: ciphertext, key: key, nonce: nonce, q: q)

        // 2. Recover T = U ^ S_0[0..<M]
        let a0 = makeCounterBlock(nonce: nonce, counter: 0, q: q)
        let s0 = try aesECBEncryptBlock(a0, key: key)
        var expectedTag = Data(count: tagLength)
        for i in 0..<tagLength {
            expectedTag[i] = tag[tag.startIndex + i] ^ s0[i]
        }

        // 3. Recompute CBC-MAC over decrypted plaintext and verify constant-time
        let computedT = try computeCBCMAC(
            key: key,
            nonce: nonce,
            aad: aad,
            plaintext: plaintext,
            tagLength: tagLength,
            q: q
        )

        guard constantTimeEqual(expectedTag, computedT) else {
            throw AESCCMError.authenticationFailed
        }

        return plaintext
    }

    private static func validateParameters(key: Data, nonce: Data, tagLength: Int, payloadLength: Int) throws {
        guard key.count == 16 else { throw AESCCMError.invalidKeyLength }
        guard (7...13).contains(nonce.count) else { throw AESCCMError.invalidNonceLength }
        guard [4, 6, 8, 10, 12, 14, 16].contains(tagLength) else { throw AESCCMError.invalidTagLength }

        let q = 15 - nonce.count
        if q < 8 {
            let maxLen = UInt64(1) << UInt64(q * 8)
            if UInt64(payloadLength) >= maxLen {
                throw AESCCMError.payloadTooLarge
            }
        }
    }

    private static func computeCBCMAC(
        key: Data,
        nonce: Data,
        aad: Data,
        plaintext: Data,
        tagLength: Int,
        q: Int
    ) throws -> Data {
        var b0 = [UInt8](repeating: 0, count: blockSize)
        var flags: UInt8 = 0
        if !aad.isEmpty { flags |= 0x40 }
        flags |= UInt8(((tagLength - 2) / 2) << 3)
        flags |= UInt8(q - 1)
        b0[0] = flags

        let nonceBytes = Array(nonce)
        for i in 0..<nonceBytes.count {
            b0[1 + i] = nonceBytes[i]
        }

        var len = UInt64(plaintext.count)
        for i in 0..<q {
            b0[15 - i] = UInt8(len & 0xFF)
            len >>= 8
        }

        var x = try aesECBEncryptBlock(b0, key: key)

        // Format and absorb AAD blocks
        if !aad.isEmpty {
            var encodedAAD: [UInt8] = []
            let aadLen = aad.count
            if aadLen < 0xFF00 {
                encodedAAD.append(UInt8((aadLen >> 8) & 0xFF))
                encodedAAD.append(UInt8(aadLen & 0xFF))
            } else {
                encodedAAD.append(0xFF)
                encodedAAD.append(0xFE)
                encodedAAD.append(UInt8((aadLen >> 24) & 0xFF))
                encodedAAD.append(UInt8((aadLen >> 16) & 0xFF))
                encodedAAD.append(UInt8((aadLen >> 8) & 0xFF))
                encodedAAD.append(UInt8(aadLen & 0xFF))
            }
            encodedAAD.append(contentsOf: aad)
            let rem = encodedAAD.count % blockSize
            if rem != 0 {
                encodedAAD.append(contentsOf: repeatElement(0, count: blockSize - rem))
            }

            var idx = 0
            while idx < encodedAAD.count {
                for j in 0..<blockSize {
                    x[j] ^= encodedAAD[idx + j]
                }
                x = try aesECBEncryptBlock(x, key: key)
                idx += blockSize
            }
        }

        // Absorb plaintext blocks
        let plainBytes = Array(plaintext)
        var offset = 0
        while offset < plainBytes.count {
            let chunkCount = min(blockSize, plainBytes.count - offset)
            for j in 0..<chunkCount {
                x[j] ^= plainBytes[offset + j]
            }
            x = try aesECBEncryptBlock(x, key: key)
            offset += chunkCount
        }

        return Data(x[0..<tagLength])
    }

    private static func ctrCrypt(input: Data, key: Data, nonce: Data, q: Int) throws -> Data {
        if input.isEmpty { return Data() }
        let inputBytes = Array(input)
        var output = [UInt8](repeating: 0, count: inputBytes.count)
        var counter: UInt64 = 1
        var offset = 0

        while offset < inputBytes.count {
            let aBlock = makeCounterBlock(nonce: nonce, counter: counter, q: q)
            let sBlock = try aesECBEncryptBlock(aBlock, key: key)
            let chunkCount = min(blockSize, inputBytes.count - offset)
            for j in 0..<chunkCount {
                output[offset + j] = inputBytes[offset + j] ^ sBlock[j]
            }
            offset += chunkCount
            counter += 1
        }

        return Data(output)
    }

    private static func makeCounterBlock(nonce: Data, counter: UInt64, q: Int) -> [UInt8] {
        var block = [UInt8](repeating: 0, count: blockSize)
        block[0] = UInt8(q - 1)
        let nonceBytes = Array(nonce)
        for i in 0..<nonceBytes.count {
            block[1 + i] = nonceBytes[i]
        }
        var c = counter
        for i in 0..<q {
            block[15 - i] = UInt8(c & 0xFF)
            c >>= 8
        }
        return block
    }

    private static func aesECBEncryptBlock(_ block: [UInt8], key: Data) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: blockSize)
        var outLength: size_t = 0
        let status = key.withUnsafeBytes { keyPtr in
            CCCrypt(
                CCOperation(kCCEncrypt),
                CCAlgorithm(kCCAlgorithmAES),
                CCOptions(kCCOptionECBMode),
                keyPtr.baseAddress,
                key.count,
                nil,
                block,
                blockSize,
                &out,
                blockSize,
                &outLength
            )
        }
        guard status == kCCSuccess else {
            throw AESCCMError.cryptoOperationFailed(status)
        }
        return out
    }

    private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<lhs.count {
            diff |= lhs[lhs.startIndex + i] ^ rhs[rhs.startIndex + i]
        }
        return diff == 0
    }
}
