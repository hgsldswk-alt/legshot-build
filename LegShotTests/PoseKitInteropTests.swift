import Foundation
import UIKit
import XCTest
@testable import LegShot

final class PoseKitInteropTests: XCTestCase {
    private let nodeCode =
        "POSE1-eyJmb3JtYXQiOiJwb3NlYm9vay4xIiwibmFtZSI6Iua1t-i-uiAvIER1c2sg8J-MhSIsImF1dGhv" +
        "ciI6Iua8lOekuiBEZW1vIiwiaXRlbXMiOlt7InRpdGxlIjoi6YCG5YWJIiwibm90ZSI6IumiqOOCkuW-he" +
        "OBpCIsInNob3QiOiJMb3cgYW5nbGVcbuaehOWbvueCue-8muW3pui1tyAyMyXvvIzkuIrotbcgNzAlIiwi" +
        "cmVmIjoxLCJ0YWdzIjpbIua1t-i-uSIsIuWkleaaruOCjCIsImNhZsOpIiwi8J-TtyIsIui_nOaZryJdfS" +
        "x7InRpdGxlIjoi5qGf5qmLIiwibm90ZSI6IuiTneiwg-aXtuWIuyIsInNob3QiOiLmsLTlubPnt5rjgpLk" +
        "uIrjgasiLCJsaW5rIjoiaHR0cHM6Ly9leGFtcGxlLmludmFsaWQvcGllcj9hPTEmYj0yI3ZpZXciLCJ0YW" +
        "dzIjpbXX0seyJ0aXRsZSI6IkZpbiIsIm5vdGUiOiIiLCJzaG90IjoiIiwicmVmIjoxMDAwMDB9XX0"

    private let sample = PosePack(name: "海辺 / Dusk 🌅", author: "演示 Demo", items: [
        PoseCard(title: "逆光", note: "風を待つ", shot: "Low angle\n构图点：左起 23%，上起 70%",
                 ref: 1, tags: ["海边", "夕暮れ", "café", "📷", "远景"]),
        PoseCard(title: "桟橋", note: "蓝调时刻", shot: "水平線を上に",
                 link: "https://example.invalid/pier?a=1&b=2#view", tags: []),
        PoseCard(title: "Fin", ref: 100000)
    ])

    func testRedeemPoseKitCode() throws {
        let book = try PosePack.portable(nodeCode)
        XCTAssertEqual(book.format, "posebook.1")
        XCTAssertEqual(book, sample)
        let first = try XCTUnwrap(book.items.first)
        XCTAssertEqual(FramingPoint.read(first.shot), FramingPoint(x: 0.23, y: 0.70))
    }

    @MainActor func testNodeCodeStagesWithARealLibraryReference() throws {
        let code = "POSE1-eyJmb3JtYXQiOiJwb3NlYm9vay4xIiwibmFtZSI6IkNhZmUg5pel6JC9IiwiYXV0aG9yIjoiRGVtbyIsIml0ZW1zIjpbeyJ0aXRsZSI6IumAhuWFiSIsIm5vdGUiOiIiLCJzaG90Ijoi5p6E5Zu-54K577ya5bem6LW3IDIzJe-8jOS4iui1tyA3MCUiLCJyZWYiOjMwOSwidGFncyI6WyLlpJXmmq7jgowiLCJjYWbDqSIsIvCfk7ciXX0seyJ0aXRsZSI6Ikd1aWRlIiwibm90ZSI6IiIsInNob3QiOiIiLCJsaW5rIjoiaHR0cHM6Ly9leGFtcGxlLmludmFsaWQvYSUyMGIifV19"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let shelf = PoseShelf(folder: dir)
        let book = try PosePack.portable(code)
        XCTAssertEqual(book.items.first?.ref, 309)
        try shelf.stage(book)
        XCTAssertTrue(shelf.custom.isEmpty)
        let preview = try XCTUnwrap(shelf.previews.first)
        try shelf.resolve(preview, accept: true)
        let saved = try XCTUnwrap(PoseShelf(folder: dir).custom.first?.book)
        XCTAssertEqual(saved, book)
        XCTAssertEqual(try sortedJSON(saved.portableCode()), try sortedJSON(code))
    }

    func testStrictCodeAlphabetUTF8AndRawURLs() throws {
        let legacy = String(nodeCode.dropFirst(6)).replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let utf16 = try XCTUnwrap(String(decoding: try sample.bytes(), as: UTF8.self).data(using: .utf16LittleEndian))
        for bad in ["POSE1-", nodeCode + "=", "POSE1-" + legacy, token(utf16)] {
            XCTAssertThrowsError(try PosePack.portable(bad)) { XCTAssertEqual($0 as? PackIssue, .invalid) }
        }
        for bad in ["https://example.invalid/a b", "https://example.invalid:65536", "https://example.invalid/a\u{FEFF}b"] {
            try reject(sample) { $0.items[1].link = bad }
            var outgoing = sample
            outgoing.items[1].link = bad
            XCTAssertThrowsError(try outgoing.bytes())
        }
        var escaped = sample
        escaped.items[1].link = "https://example.invalid:65535/a%20b"
        XCTAssertEqual(try PosePack.portable(escaped.portableCode()), escaped)
        try reject(sample) { $0.name = "\u{85}" }
        try reject(sample) { $0.items[1].link = "https:///example.invalid" }
    }

    func testUnicodeWireLimitDoesNotInvalidateOlderFiles() throws {
        let accent = "e\u{301}"
        var book = sample
        book.items[0].tags = [String(repeating: accent, count: 16)]
        XCTAssertEqual(try PosePack.portable(book.portableCode()), book)
        let long = String(repeating: accent, count: 17)
        book.items[0].tags = [long]
        let legacy = try JSONEncoder().encode(book)
        XCTAssertEqual(try PosePack.decode(legacy), book)
        XCTAssertThrowsError(try book.bytes()) { XCTAssertEqual($0 as? PackIssue, .exchange) }
        XCTAssertThrowsError(try book.portableCode())
        try reject(sample) { $0.items[0].tags = [long] }
        try reject(sample) { $0.name = "\u{feff}" }
        try reject(sample) { $0.author = String(repeating: accent, count: 25) }
        try reject(sample) { $0.items[0].title = String(repeating: accent, count: 41) }
        try reject(sample) { $0.items[0].note = String(repeating: accent, count: 401) }
        try reject(sample) { $0.items[0].shot = String(repeating: accent, count: 401) }
    }

    private func token(_ raw: Data) -> String {
        let payload = raw.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "POSE1-" + payload
    }

    private func sortedJSON(_ code: String) throws -> Data {
        var base64 = String(code.dropFirst(6))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        let raw = try XCTUnwrap(Data(base64Encoded: base64))
        XCTAssertEqual(token(raw), code)
        XCTAssertNotNil(String(data: raw, encoding: .utf8))
        let object = try JSONSerialization.jsonObject(with: raw)
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    func testSwiftExportMatchesPoseKitPayload() throws {
        let code = try sample.portableCode()
        XCTAssertEqual(try sortedJSON(code), try sortedJSON(nodeCode))
        print("PoseKit replay: \(code) \(nodeCode)")
    }

    private func reject(_ book: PosePack, expecting issue: PackIssue = .invalid, line: UInt = #line,
                        _ edit: (inout PosePack) -> Void) throws {
        var bad = book
        edit(&bad)
        let code = token(try JSONEncoder().encode(bad))
        XCTAssertLessThanOrEqual(code.utf8.count, 16006, line: line)
        XCTAssertThrowsError(try PosePack.portable(code), line: line) {
            XCTAssertEqual($0 as? PackIssue, issue, line: line)
        }
    }

    func testRejectWrongVersionAndSourcesOnImport() throws {
        try reject(sample) { $0.format = "posebook.2" }
        try reject(sample) { $0.items[0].ref = nil }
        try reject(sample) { $0.items[0].ref = 0 }
        try reject(sample) { $0.items[0].ref = 100001 }
        try reject(sample) { $0.items[1].ref = 2 }
        try reject(sample) { $0.items[1].link = "ftp://example.invalid/pier" }
        try reject(sample) { $0.items[1].link = "https://demo@example.invalid/pier" }
    }

    @MainActor func testFileOnlyJPEGRejectedInBothCodeDirections() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1))
        let jpeg = renderer.jpegData(withCompressionQuality: 0.8) { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let book = PosePack(name: "Pixel", items: [PoseCard(title: "White", jpeg: jpeg)])
        let raw = try book.bytes()
        XCTAssertNotNil(try PosePack.decode(raw).items.first?.jpeg)
        XCTAssertLessThanOrEqual(raw.count, 12000)
        XCTAssertThrowsError(try PosePack.portable(token(raw))) {
            XCTAssertEqual($0 as? PackIssue, .imageCode)
        }
        XCTAssertThrowsError(try book.portableCode()) {
            XCTAssertEqual($0 as? PackIssue, .imageCode)
        }
    }

    func testItemCountOnImportWithinPortableBudget() throws {
        let card = PoseCard(title: "Fin", ref: 100000)
        let book = PosePack(name: "Count", items: Array(repeating: card, count: 24))
        let code = token(try JSONEncoder().encode(book))
        XCTAssertEqual(try PosePack.portable(code), book)
        try reject(book) { $0.items = [] }
        try reject(book, expecting: .tooLarge) { $0.items.append(card) }
    }

    func testTextTagsAndLinkAtLimitAndOneOver() throws {
        let tag = String(repeating: "🌊", count: 32)
        let prefix = "https://example.invalid/"
        let link = prefix + String(repeating: "a", count: 2048 - prefix.utf8.count)
        let card = PoseCard(title: String(repeating: "A", count: 80),
                            note: String(repeating: "字", count: 800),
                            shot: String(repeating: "光", count: 800),
                            link: link, tags: Array(repeating: tag, count: 16))
        let book = PosePack(name: String(repeating: "N", count: 60),
                            author: String(repeating: "B", count: 48), items: [card])
        let code = token(try JSONEncoder().encode(book))
        XCTAssertEqual(try PosePack.portable(code), book)
        try reject(book) { $0.name += "N" }
        try reject(book) { $0.author += "B" }
        try reject(book) { $0.items[0].title += "A" }
        try reject(book) { $0.items[0].note += "字" }
        try reject(book) { $0.items[0].shot += "光" }
        try reject(book) { $0.items[0].link = link + "a" }
        try reject(book) { $0.items[0].tags?.append("extra") }
        try reject(book) { $0.items[0].tags?[0] = tag + "🌊" }
        try reject(book) { $0.items[0].tags?[0] = " \n" }
    }

    func testPortableUTF8ByteLimitInBothDirections() throws {
        let card = PoseCard(title: "A", note: String(repeating: "界", count: 800),
                            shot: String(repeating: "x", count: 543), ref: 1)
        var book = PosePack(name: "Limit", items: Array(repeating: card, count: 4))
        let raw = try book.bytes()
        XCTAssertEqual(raw.count, 12000)
        let code = try book.portableCode()
        XCTAssertEqual(code.utf8.count, 16006)
        XCTAssertEqual(try PosePack.portable(token(raw)), book)

        book.items[0].shot += "x"
        let over = try book.bytes()
        XCTAssertEqual(over.count, 12001)
        let incoming = token(over)
        XCTAssertEqual(incoming.utf8.count, 16008)
        XCTAssertThrowsError(try PosePack.portable(incoming)) {
            XCTAssertEqual($0 as? PackIssue, .codeTooLarge)
        }
        XCTAssertThrowsError(try book.portableCode()) {
            XCTAssertEqual($0 as? PackIssue, .codeTooLarge)
        }
    }
}
