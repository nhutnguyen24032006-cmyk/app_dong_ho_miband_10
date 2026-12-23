import XCTest
import UIKit
@testable import MiBand10Controller

final class PhotoWatchfaceBuilderTests: XCTestCase {
    func testBuildPackageDimensionsAndCRC() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 800))
        let image = renderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 800))
        }

        var config = PhotoWatchfaceConfig()
        config.title = "Test Face"
        config.clockStyle = .boldDigital
        config.position = .center
        config.widget = .steps

        let result = try PhotoWatchfaceBuilder.buildPackage(from: image, config: config)
        let expectedRGB565Size = 212 * 520 * 2 // 220,480 bytes

        XCTAssertEqual(result.rgb565ByteCount, expectedRGB565Size)
        XCTAssertEqual(result.previewImage.size.width, 212, accuracy: 0.5)
        XCTAssertEqual(result.previewImage.size.height, 520, accuracy: 0.5)

        // Header (24 bytes) + RGB565 payload (220,480 bytes) + trailing CRC32 (4 bytes)
        XCTAssertEqual(result.packageData.count, 24 + expectedRGB565Size + 4)

        let magic = String(data: result.packageData.prefix(8), encoding: .utf8)
        XCTAssertEqual(magic, "MB10WF01")

        let body = result.packageData.dropLast(4)
        let trailingCRC = result.packageData.suffix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
        XCTAssertEqual(trailingCRC, XiaomiTransportFramer.crc32(Data(body)))
    }
}
