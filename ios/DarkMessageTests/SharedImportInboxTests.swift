import XCTest
@testable import DarkMessage

final class SharedImportInboxTests: XCTestCase {
    private var temporary: URL!
    private var inbox: SharedImportInbox!

    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        inbox = SharedImportInbox(root: temporary.appendingPathComponent("inbox"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temporary)
    }

    func testPreparedFilePreservesBytesAndQueueUntilSuccess() throws {
        let bytes = Data([0, 1, 2, 255]) + Data("Документ".utf8)
        let source = temporary.appendingPathComponent("отчёт.pdf")
        try bytes.write(to: source)
        let item = try inbox.stage(source)
        XCTAssertEqual(try inbox.items().map(\.id), [item.id])
        let prepared = try inbox.prepareForProcessing(item)
        defer { SharedImportInbox.discardSelected(prepared) }
        XCTAssertEqual(try Data(contentsOf: prepared), bytes)
        XCTAssertEqual(prepared.lastPathComponent, "отчёт.pdf")
        // Backgrounding before processing must leave recoverable queue bytes.
        XCTAssertEqual(try inbox.items().map(\.id), [item.id])
        try inbox.remove(item)
        XCTAssertTrue(try inbox.items().isEmpty)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    func testSameNamesDoNotOverwrite() throws {
        let source = temporary.appendingPathComponent("same.txt")
        try Data("one".utf8).write(to: source)
        let one = try inbox.stage(source)
        try Data("two".utf8).write(to: source)
        let two = try inbox.stage(source)
        XCTAssertNotEqual(one.id, two.id)
        let first = try inbox.prepareForProcessing(one)
        let second = try inbox.prepareForProcessing(two)
        defer {
            SharedImportInbox.discardSelected(first)
            SharedImportInbox.discardSelected(second)
        }
        XCTAssertEqual(try Data(contentsOf: first), Data("one".utf8))
        XCTAssertEqual(try Data(contentsOf: second), Data("two".utf8))
    }

    func testQueueCountIsBounded() throws {
        let source = temporary.appendingPathComponent("small.bin")
        try Data([7]).write(to: source)
        for _ in 0..<SharedImportInbox.maximumItems { try inbox.stage(source) }
        XCTAssertThrowsError(try inbox.stage(source)) { error in
            guard case SharedImportInbox.InboxError.full = error else {
                return XCTFail("Expected queue limit")
            }
        }
        XCTAssertEqual(try inbox.items().count, SharedImportInbox.maximumItems)
    }

    func testTransportHasRoomForMaximumPlaintextEnvelope() throws {
        let source = temporary.appendingPathComponent("encrypted.darkm")
        FileManager.default.createFile(atPath: source.path, contents: Data())
        let handle = try FileHandle(forWritingTo: source)
        try handle.truncate(atOffset: UInt64(SharedImportInbox.maximumPlaintextBytes + 65_583))
        try handle.close()
        let item = try inbox.stage(source, openForDecryption: true)
        XCTAssertTrue(item.openForDecryption)
        XCTAssertGreaterThan(item.byteCount, SharedImportInbox.maximumPlaintextBytes)
    }

    func testOversizedFileLeavesNoQueueItem() throws {
        let source = temporary.appendingPathComponent("large.bin")
        FileManager.default.createFile(atPath: source.path, contents: Data())
        let handle = try FileHandle(forWritingTo: source)
        try handle.truncate(atOffset: UInt64(SharedImportInbox.maximumTransportBytes + 1))
        try handle.close()
        XCTAssertThrowsError(try inbox.stage(source))
        XCTAssertTrue(try inbox.items().isEmpty)
    }

    func testLegacyFileOpenKeepsItsPreviousSizeBehavior() throws {
        let legacy = SharedImportInbox(root: temporary.appendingPathComponent("legacy"),
                                       maximumPayloadBytes: Int.max, maximumStoredBytes: Int.max)
        let source = temporary.appendingPathComponent("old-message.darkm")
        FileManager.default.createFile(atPath: source.path, contents: Data())
        let handle = try FileHandle(forWritingTo: source)
        try handle.truncate(atOffset: UInt64(SharedImportInbox.maximumTransportBytes + 1))
        try handle.close()
        let item = try legacy.stage(source, openForDecryption: true)
        XCTAssertGreaterThan(item.byteCount, SharedImportInbox.maximumTransportBytes)
        XCTAssertTrue(item.openForDecryption)
        XCTAssertEqual(try legacy.items().count, 1)
    }

    func testFilenameStaysWithinItsDirectoryAndByteLimit() {
        XCTAssertEqual(SharedImportInbox.safeName("../../report.pdf"), "report.pdf")
        XCTAssertEqual(SharedImportInbox.safeName("folder\\report.pdf"), "report.pdf")
        XCTAssertEqual(SharedImportInbox.safeName("metadata.json"), "shared-metadata.json")
        let name = SharedImportInbox.safeName(String(repeating: "🗂", count: 200) + ".pdf")
        XCTAssertLessThanOrEqual(name.utf8.count, 213)
        XCTAssertTrue(name.hasSuffix(".pdf"))
        XCTAssertEqual(SharedImportInbox.safeName(name), name)
    }

    func testDirectoryAndSymbolicLinkAreRejected() throws {
        XCTAssertThrowsError(try inbox.stage(temporary))
        let source = temporary.appendingPathComponent("source.txt")
        try Data("data".utf8).write(to: source)
        let link = temporary.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        XCTAssertThrowsError(try inbox.stage(link))
    }
}
