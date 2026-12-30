import XCTest
import UIKit
import CoreImage
@testable import DarkMessage

final class QRImageExportTests: XCTestCase {
    func testPNGDecodesToExactlyTheOriginalPayload() throws {
        let payload = "darkmessage://chat/1/" + String(repeating: "AbCD0123_-", count: 25)
        let data = try QRImageExport.pngData(text: payload)
        XCTAssertEqual(Array(data.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        let image = try XCTUnwrap(CIImage(data: data))
        XCTAssertEqual(image.extent.width, image.extent.height)
        XCTAssertGreaterThan(image.extent.width, 1000)
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                               options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let feature = try XCTUnwrap(detector.features(in: image).first as? CIQRCodeFeature)
        XCTAssertEqual(feature.messageString, payload)
    }

    func testEmptyPayloadIsNotExported() {
        XCTAssertThrowsError(try QRImageExport.pngData(text: ""))
    }
}
