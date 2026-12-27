import Foundation
import XCTest
@testable import Recess

final class TongjiKeyTests: XCTestCase {
    private let example = "unit-test-token-not-a-credential"

    func testSingleTokenAcceptsUTF8BOMAndLineEnding() throws {
        XCTAssertEqual(try TongjiKey.validate("\u{FEFF}  \(example)\r\n"), example)
        XCTAssertEqual(try TongjiKey.validate(example), example)
    }

    func testRejectsHeadersAssignmentsMultipleTokensAndExtraText() {
        for value in ["", "short", "# \(example)", "Bearer \(example)", "TONGJI_API_KEY=\(example)",
                      "\(example)\r\n\(example)", "\(example)\u{0}", "\"\(example)\"",
                      "\(example)密钥", "https://example.org/key", String(repeating: "a", count: 513)] {
            XCTAssertThrowsError(try TongjiKey.validate(value))
        }
    }

    func testDocumentReadingLimitsFileSizeAndRequiresUTF8() throws {
        let document = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("md")
        defer { try? FileManager.default.removeItem(at: document) }
        let bytes = Data(example.utf8)
        try bytes.write(to: document)
        XCTAssertEqual(try TongjiKey.readDocument(document), example)
        try (bytes + Data([0xff])).write(to: document)
        XCTAssertThrowsError(try TongjiKey.readDocument(document))
        try (bytes + Data(repeating: 0x20, count: 4097)).write(to: document)
        XCTAssertThrowsError(try TongjiKey.readDocument(document)) { error in
            XCTAssertEqual(error as? TongjiKey.Failure, .oversized)
        }
        XCTAssertThrowsError(try TongjiKey.readDocument(document.deletingPathExtension()))
    }

    func testTestsDoNotHaveAccessToAppCredentials() throws {
        guard TongjiKey.isolated else { return XCTFail("XCTest must run in isolation") }
        XCTAssertFalse(try TongjiKey.hasKey())
        XCTAssertNil(try TongjiKey.load())
        XCTAssertThrowsError(try TongjiKey.save(example))
        XCTAssertThrowsError(try TongjiKey.remove())
    }
}
