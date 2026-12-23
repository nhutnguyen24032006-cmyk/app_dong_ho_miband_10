import Foundation
import UIKit
import CoreGraphics

enum PhotoWatchfaceError: Error, LocalizedError {
    case imageRenderFailed
    case cgContextFailed
    case templateTooSmall

    var errorDescription: String? {
        switch self {
        case .imageRenderFailed:
            return "Không thể kết xuất ảnh sang kích thước 212×520 px."
        case .cgContextFailed:
            return "Không thể tạo bộ đệm pixel RGBA."
        case .templateTooSmall:
            return "File template .bin quá nhỏ hoặc không chứa vùng ảnh RGB565 hợp lệ (220.480 byte)."
        }
    }
}

struct PhotoWatchfaceResult {
    let previewImage: UIImage
    let packageData: Data
    let rgb565ByteCount: Int
    let crc32: UInt32
    let suggestedFileName: String
}

enum PhotoWatchfaceBuilder {
    static let width = XiaomiConstants.bandWidth   // 212
    static let height = XiaomiConstants.bandHeight // 520
    static let rgb565ByteCount = width * height * 2 // 220,480 bytes

    /// Renders a cropped 212×520 AMOLED preview image with user zoom/offset, dimming overlay, and optional clock preview.
    static func renderImage(
        from source: UIImage,
        config: PhotoWatchfaceConfig,
        includeClockOverlay: Bool
    ) -> UIImage? {
        let targetSize = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            let cgCtx = ctx.cgContext
            cgCtx.setFillColor(UIColor.black.cgColor)
            cgCtx.fill(CGRect(origin: .zero, size: targetSize))

            // Aspect-fill base rect + user pan/zoom transform
            let srcSize = source.size
            let widthRatio = targetSize.width / max(1, srcSize.width)
            let heightRatio = targetSize.height / max(1, srcSize.height)
            let baseScale = max(widthRatio, heightRatio)
            let appliedScale = baseScale * max(1.0, config.zoomScale)

            let drawWidth = srcSize.width * appliedScale
            let drawHeight = srcSize.height * appliedScale
            let originX = (targetSize.width - drawWidth) / 2.0 + config.offsetX
            let originY = (targetSize.height - drawHeight) / 2.0 + config.offsetY

            source.draw(in: CGRect(x: originX, y: originY, width: drawWidth, height: drawHeight))

            // Subtle dark overlay for AMOLED readability
            let clampedDim = max(0.0, min(0.85, config.dimOverlay))
            if clampedDim > 0 {
                cgCtx.setFillColor(UIColor.black.withAlphaComponent(clampedDim).cgColor)
                cgCtx.fill(CGRect(origin: .zero, size: targetSize))
            }

            if includeClockOverlay {
                drawClockPreview(in: cgCtx, size: targetSize, config: config)
            }
        }
    }

    private static func drawClockPreview(in ctx: CGContext, size: CGSize, config: PhotoWatchfaceConfig) {
        let textColor = uiColor(fromHex: config.textColorHex) ?? .white
        let yCenter: CGFloat
        switch config.position {
        case .top: yCenter = 128
        case .center: yCenter = size.height / 2.0
        case .bottom: yCenter = size.height - 138
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        let timeText: String
        let font: UIFont
        switch config.clockStyle {
        case .minimal:
            timeText = "10:09"
            font = .systemFont(ofSize: 48, weight: .light)
        case .boldDigital:
            timeText = "10:09"
            font = .systemFont(ofSize: 54, weight: .heavy)
        case .verticalStack:
            timeText = "10\n09"
            font = .systemFont(ofSize: 56, weight: .bold)
        case .classicPill:
            timeText = "10:09"
            font = .systemFont(ofSize: 42, weight: .semibold)
            let pillRect = CGRect(x: 28, y: yCenter - 36, width: size.width - 56, height: 72)
            let path = UIBezierPath(roundedRect: pillRect, cornerRadius: 24)
            ctx.setFillColor(UIColor.black.withAlphaComponent(0.45).cgColor)
            ctx.addPath(path.cgPath)
            ctx.fillPath()
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraph
        ]
        let attrStr = NSAttributedString(string: timeText, attributes: attrs)
        let textSize = attrStr.boundingRect(
            with: CGSize(width: size.width - 20, height: 200),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        ).size
        let drawRect = CGRect(
            x: 10,
            y: yCenter - textSize.height / 2.0,
            width: size.width - 20,
            height: textSize.height
        )
        attrStr.draw(in: drawRect)

        let widgetText: String?
        switch config.widget {
        case .none: widgetText = nil
        case .steps: widgetText = "8.420 bước"
        case .heartRate: widgetText = "♥ 72 BPM"
        case .battery: widgetText = "🔋 84%"
        case .dateAndSteps: widgetText = "T4 23/12 · 8.420"
        }

        if let widget = widgetText {
            let wAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 15, weight: .semibold),
                .foregroundColor: textColor.withAlphaComponent(0.92),
                .paragraphStyle: paragraph
            ]
            let wRect = CGRect(x: 10, y: drawRect.maxY + 8, width: size.width - 20, height: 24)
            NSString(string: widget).draw(in: wRect, withAttributes: wAttrs)
        }
    }

    /// Converts any 212×520 UIImage into little-endian RGB565 pixel data (exact size: 220,480 bytes).
    static func convertToRGB565(image: UIImage) throws -> Data {
        guard let cgImage = image.cgImage else {
            throw PhotoWatchfaceError.imageRenderFailed
        }

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var rgba = [UInt8](repeating: 0, count: height * bytesPerRow)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw PhotoWatchfaceError.cgContextFailed
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let pixelCount = width * height
        var rgb565 = Data(capacity: pixelCount * 2)
        for i in 0..<pixelCount {
            let base = i * 4
            let r = UInt16(rgba[base])
            let g = UInt16(rgba[base + 1])
            let b = UInt16(rgba[base + 2])
            let value: UInt16 = ((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3)
            rgb565.append(UInt8(value & 0xFF))
            rgb565.append(UInt8((value >> 8) & 0xFF))
        }
        return rgb565
    }

    /// Builds a structured Mi Band 10 photo watchface binary container:
    /// [8B Magic "MB10WF01"][2B width LE][2B height LE][1B style][1B pos][1B widget][1B flags]
    /// [3B text RGB][1B reserved][4B payload length LE][RGB565 payload (220,480B)][4B CRC32 LE]
    static func buildPackage(
        from sourceImage: UIImage,
        config: PhotoWatchfaceConfig,
        templateData: Data? = nil
    ) throws -> PhotoWatchfaceResult {
        guard let backgroundImage = renderImage(from: sourceImage, config: config, includeClockOverlay: false),
              let previewImage = renderImage(from: sourceImage, config: config, includeClockOverlay: true) else {
            throw PhotoWatchfaceError.imageRenderFailed
        }

        let rgb565 = try convertToRGB565(image: backgroundImage)
        let finalData: Data

        if let templateData = templateData {
            finalData = try patchTemplate(templateData, withImageRGB565: rgb565)
        } else {
            var pkg = Data()
            pkg.append(Data(XiaomiConstants.photoWatchfaceMagic.utf8)) // 8 bytes
            appendUInt16LE(UInt16(width), to: &pkg)
            appendUInt16LE(UInt16(height), to: &pkg)
            pkg.append(config.clockStyle.code)
            pkg.append(config.position.code)
            pkg.append(config.widget.code)
            pkg.append(0x01) // flags: version 1

            let rgb = hexToRGB(config.textColorHex)
            pkg.append(rgb.r)
            pkg.append(rgb.g)
            pkg.append(rgb.b)
            pkg.append(0x00) // reserved

            appendUInt32LE(UInt32(rgb565.count), to: &pkg)
            pkg.append(rgb565)

            let checksum = XiaomiTransportFramer.crc32(pkg)
            appendUInt32LE(checksum, to: &pkg)
            finalData = pkg
        }

        let totalCRC = XiaomiTransportFramer.crc32(finalData)
        let safeTitle = config.title
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .filter { $0.isLetter || $0.isNumber || $0 == "_" }
        let fileName = "\(safeTitle.isEmpty ? "photo_face" : safeTitle)_\(Int(Date().timeIntervalSince1970)).bin"

        return PhotoWatchfaceResult(
            previewImage: previewImage,
            packageData: finalData,
            rgb565ByteCount: rgb565.count,
            crc32: totalCRC,
            suggestedFileName: fileName
        )
    }

    /// Replaces the raw RGB565 background buffer inside a compatible Mi Band 10 template .bin file.
    static func patchTemplate(_ templateData: Data, withImageRGB565 rgb565: Data) throws -> Data {
        guard templateData.count >= rgb565.count else {
            throw PhotoWatchfaceError.templateTooSmall
        }
        var patched = templateData
        let marker = Data(XiaomiConstants.photoWatchfaceMagic.utf8)
        let replaceOffset: Int
        if let range = templateData.range(of: marker), range.lowerBound + 24 + rgb565.count <= templateData.count {
            replaceOffset = range.lowerBound + 24
        } else {
            // Default fallback: patch trailing 220,480-byte buffer region before 4-byte checksum if present
            if templateData.count >= rgb565.count + 4 {
                replaceOffset = templateData.count - rgb565.count - 4
            } else {
                replaceOffset = 0
            }
        }
        let endOffset = replaceOffset + rgb565.count
        patched.replaceSubrange(replaceOffset..<endOffset, with: rgb565)
        return patched
    }

    private static func appendUInt16LE(_ value: UInt16, to data: inout Data) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func hexToRGB(_ hex: String) -> (r: UInt8, g: UInt8, b: UInt8) {
        let cleaned = hex.replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return (255, 255, 255)
        }
        return (
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        )
    }

    private static func uiColor(fromHex hex: String) -> UIColor? {
        let rgb = hexToRGB(hex)
        return UIColor(
            red: CGFloat(rgb.r) / 255.0,
            green: CGFloat(rgb.g) / 255.0,
            blue: CGFloat(rgb.b) / 255.0,
            alpha: 1.0
        )
    }
}
