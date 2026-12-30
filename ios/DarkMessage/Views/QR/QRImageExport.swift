import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

enum QRImageExport {
    enum ExportError: Error { case renderingFailed }

    /// Lossless image with an explicit four-module quiet zone. Colors never
    /// follow the UI theme. The existing QR text is copied without alteration.
    static func pngData(text: String) throws -> Data {
        guard !text.isEmpty else { throw ExportError.renderingFailed }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { throw ExportError.renderingFailed }
        let scale = max(10, ceil(1000 / output.extent.width))
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else {
            throw ExportError.renderingFailed
        }
        let border = 4 * scale
        let side = CGFloat(cgImage.width) + border * 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            context.cgContext.interpolationQuality = .none
            UIImage(cgImage: cgImage).draw(in: CGRect(
                x: border, y: border, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)
            ))
        }
        guard let data = image.pngData() else { throw ExportError.renderingFailed }
        return data
    }

    static func writePNG(text: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedQRCodes", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        // Keep the file alive while the chosen share target reads it, including
        // when the app goes to background. Expire old exports on the next share.
        let oldFiles = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey]
        )
        for file in oldFiles {
            if let date = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate,
               Date().timeIntervalSince(date) > SharedImportInbox.lifetime {
                try? FileManager.default.removeItem(at: file)
            }
        }
        let url = folder.appendingPathComponent("DarkMessage-QR-\(UUID().uuidString).png")
        try pngData(text: text).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
