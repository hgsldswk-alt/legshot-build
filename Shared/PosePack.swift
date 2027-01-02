import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

extension UTType {
    static let poseBook = UTType(exportedAs: "com.hgsldswk.legshot.posepack", conformingTo: .data)
}

enum PackIssue: LocalizedError {
    case unsupported, tooLarge, invalid, noGroup, offline, imageCode, missing, account, codeTooLarge, exchange
    var errorDescription: String? {
        switch self {
        case .unsupported: return "这里没有可导入的图片、网页链接或拍法包。"
        case .tooLarge: return "每组最多 24 张、12 MB。请分成两组，或换小一点的照片。"
        case .codeTooLarge: return String(localized: "离线口令最多容纳 12,000 字节。请分组或改用拍法包。")
        case .exchange: return String(localized: "无法生成通用拍法包。请缩短文字或标签，并检查链接中是否含空格。原素材未改动。")
        case .invalid: return "拍法包损坏、版本不符或内容不完整，原有内容没有改动。"
        case .noGroup: return "共享空间不可用。请检查 App Group 签名，未导入。"
        case .offline: return "此版本尚未开通云口令。可以导入拍法包，或试试 FOOD-01。"
        case .imageCode: return "自带图片需要用拍法包传递，不能装进离线短口令。"
        case .missing: return "找不到这个口令。请核对字符，或联系发布者确认是否已撤回。"
        case .account: return "发布需要在系统设置中登录 iCloud。"
        }
    }
}

struct PoseCard: Codable, Equatable {
    var title: String
    var note = ""
    var shot = ""
    var ref: Int?
    var jpeg: Data?
    var link: String?
    var tags: [String]?

    static func web(_ value: String) -> URL? {
        guard value.utf8.count <= 2048, !value.contains("\\"),
              let url = URL(string: value), ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil, let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    static func sharedText(_ text: String) -> PoseCard? {
        let text = String(text.prefix(8192))
        guard let range = text.range(of: #"https?://[^\s<>\"，。！？、（）【】]+"#, options: [.regularExpression, .caseInsensitive]),
              let url = web(String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".),;]"))) else { return nil }
        return PoseCard(title: String((url.host ?? "网页参考").prefix(80)), link: url.absoluteString)
    }

    static func cleanImage(_ input: Data, jpegOnly: Bool = false) throws -> Data {
        guard input.count <= 36 * 1024 * 1024 else { throw PackIssue.tooLarge }
        guard let source = CGImageSourceCreateWithData(input as CFData, nil),
              let kind = CGImageSourceGetType(source) as String?,
              (!jpegOnly || kind == UTType.jpeg.identifier),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              (1...16000).contains(w), (1...16000).contains(h), w*h <= 100_000_000 else { throw PackIssue.invalid }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1440]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let image = UIImage(cgImage: cg).jpegData(compressionQuality: 0.84) else { throw PackIssue.invalid }
        return image
    }
}

struct PosePack: Codable, Equatable {
    static let limit = 12 * 1024 * 1024
    static let countLimit = 24
    var format = "posebook.1"
    var name: String
    var author = ""
    var items: [PoseCard]

    func validate() throws {
        guard format == "posebook.1", !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 60, author.count <= 48, !items.isEmpty else { throw PackIssue.invalid }
        guard items.count <= Self.countLimit else { throw PackIssue.tooLarge }
        for c in items {
            guard c.title.count <= 80, c.note.count <= 800, c.shot.count <= 800,
                  (c.tags ?? []).count <= 16, (c.tags ?? []).allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 32 }),
                  !c.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  [c.jpeg != nil, c.ref != nil, c.link != nil].filter({ $0 }).count == 1,
                  c.ref.map({ (1...100000).contains($0) }) ?? true,
                  c.link.map({ PoseCard.web($0) != nil }) ?? true else { throw PackIssue.invalid }
        }
    }

    private func validateExchange() throws {
        func blank(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.value {
            case 9...13, 32, 160, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
            default: return false
            }
        }
        func fits(_ text: String, _ limit: Int, required: Bool = false) -> Bool {
            let scalars = text.unicodeScalars
            return scalars.count <= limit && (!required || !scalars.allSatisfy(blank))
        }
        guard fits(name, 60, required: true), fits(author, 48) else { throw PackIssue.invalid }
        for card in items {
            guard fits(card.title, 80, required: true), fits(card.note, 800), fits(card.shot, 800),
                  (card.tags ?? []).allSatisfy({ fits($0, 32, required: true) }) else { throw PackIssue.invalid }
            if let link = card.link {
                let prefix = link.prefix(8).lowercased()
                guard prefix.hasPrefix("https://") || prefix.hasPrefix("http://"),
                      !link.unicodeScalars.contains(where: blank), !link.contains("\\"),
                      let parts = URLComponents(string: link), (0...65535).contains(parts.port ?? 0) else {
                    throw PackIssue.invalid
                }
            }
        }
    }

    func bytes() throws -> Data {
        try encoded(forExchange: true)
    }

    fileprivate func encoded(forExchange: Bool) throws -> Data {
        try validate()
        if forExchange {
            do { try validateExchange() } catch { throw PackIssue.exchange }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard data.count <= Self.limit else { throw PackIssue.tooLarge }
        return data
    }

    static func read(_ url: URL) throws -> Data {
        guard url.isFileURL else { throw PackIssue.invalid }
        let attrs = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard attrs.isRegularFile == true, let n = attrs.fileSize, n <= limit else { throw PackIssue.tooLarge }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= limit else { throw PackIssue.tooLarge }
        return data
    }

    static func decode(_ bytes: Data, external: Bool = true) throws -> PosePack {
        guard bytes.count <= limit else { throw PackIssue.tooLarge }
        guard var pack = try? JSONDecoder().decode(Self.self, from: bytes) else { throw PackIssue.invalid }
        try pack.validate()
        if external {
            for i in pack.items.indices {
                if let image = pack.items[i].jpeg {
                    pack.items[i].jpeg = try autoreleasepool { try PoseCard.cleanImage(image, jpegOnly: true) }
                }
            }
        }
        return pack
    }

    func portableCode() throws -> String {
        guard !items.contains(where: { $0.jpeg != nil }) else { throw PackIssue.imageCode }
        let raw = try bytes()
        guard raw.count <= 12000 else { throw PackIssue.codeTooLarge }
        return "POSE1-" + raw.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func portable(_ token: String) throws -> PosePack {
        guard token.hasPrefix("POSE1-") else { throw PackIssue.invalid }
        guard token.utf8.count <= 16006 else { throw PackIssue.codeTooLarge }
        guard token.utf8.count >= 7,
              token.utf8.dropFirst(6).allSatisfy({ byte in
                  (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
              }) else { throw PackIssue.invalid }
        var code = String(token.dropFirst(6)).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        code += String(repeating: "=", count: (4 - code.count % 4) % 4)
        guard let raw = Data(base64Encoded: code), !raw.contains(0), String(data: raw, encoding: .utf8) != nil else {
            throw PackIssue.invalid
        }
        let pack = try decode(raw)
        try pack.validateExchange()
        guard pack.items.allSatisfy({ $0.jpeg == nil }) else { throw PackIssue.imageCode }
        return pack
    }
}

enum SharedInbox {
    static func directory() throws -> URL {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.hgsldswk.legshot") else { throw PackIssue.noGroup }
        let folder = root.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    static func receive(_ book: PosePack, loose: Bool) throws {
        let file = try directory().appendingPathComponent(UUID().uuidString).appendingPathExtension(loose ? "loose" : "posepack")
        try book.encoded(forExchange: false).write(to: file, options: [.atomic, .completeFileProtection])
    }
}
