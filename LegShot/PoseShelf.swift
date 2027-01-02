import SwiftUI
import PhotosUI
import CloudKit
import CryptoKit

struct Look: Codable, Identifiable {
    let id: Int
    let tags: [String]
    let by: String
    let source: String
    let zh: [String]
    let en: [String]
    let ja: [String]
    static let all: [Look] = ["field", "looks", "dishes"].flatMap { name -> [Look] in
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let bytes = try? Data(contentsOf: url), let rows = try? JSONDecoder().decode([Look].self, from: bytes) else { return [] }
        return rows.filter { $0.zh.count == 4 && $0.en.count == 3 && $0.ja.count == 3 }
    }
    static func get(_ id: Int) -> Look? { all.first { $0.id == id } }
    var card: PoseCard {
        let locale = Bundle.main.preferredLocalizations.first ?? "zh"
        let words = locale.hasPrefix("zh") ? zh : (locale.hasPrefix("ja") ? ja : en)
        return PoseCard(title: words[0], note: words.dropFirst().dropLast().joined(separator: " "), shot: words.last ?? "", ref: id, tags: tags)
    }
    static func example() throws -> PosePack {
        let ids = [309, 316, 312, 303, 331]
        let cards = ids.compactMap { get($0)?.card }
        guard cards.count == ids.count else { throw PackIssue.invalid }
        return PosePack(name: "周末探店 · 五个镜头", author: "长腿帮拍", items: cards)
    }
}

extension PoseCard {
    var image: UIImage? {
        if let jpeg { return UIImage(data: jpeg) }
        guard let ref, let url = Bundle.main.url(forResource: "look_\(ref)", withExtension: "jpg") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
    static func photos(_ items: [PhotosPickerItem]) async throws -> [PoseCard] {
        guard items.count <= PosePack.countLimit else { throw PackIssue.tooLarge }
        var photos: [PoseCard] = []
        var size = 0
        for item in items {
            try Task.checkCancellation()
            guard let data = try await item.loadTransferable(type: Data.self) else { throw PackIssue.unsupported }
            let jpeg = try autoreleasepool { try cleanImage(data) }
            size += jpeg.count
            guard size < PosePack.limit * 3/4 else { throw PackIssue.tooLarge }
            photos.append(PoseCard(title: "参考图 \(photos.count+1)", jpeg: jpeg))
        }
        return photos
    }
}

struct ShelfBook: Identifiable, Codable {
    let id: UUID
    var book: PosePack
    var parent: UUID?
    var assets: [UUID?] = []
    var removedFrom: [UUID] = []
}

struct ShelfTile: Identifiable {
    let owner: UUID?
    let index: Int
    let card: PoseCard
    var id: String { (owner?.uuidString ?? "ref") + ":" + String(index) }
}

struct ShelfIndex: Codable {
    var books: [ShelfBook] = []
    var labels: [String]?
    var annotations: [Int:[String]]?
    static let inbox = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let bin = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    static func empty() -> Self {
        Self(books: [ShelfBook(id: inbox, book: PosePack(name: "未分类", items: [])),
                     ShelfBook(id: bin, book: PosePack(name: "回收站", items: []))])
    }
    mutating func move(_ rows: [ShelfTile], to dest: UUID, before: Int? = nil) throws {
        guard let target = books.firstIndex(where: { $0.id == dest }), !rows.isEmpty,
              Set(rows.map(\.id)).count == rows.count else { throw PackIssue.invalid }
        var insertion = before ?? books[target].book.items.count
        guard (0...books[target].book.items.count).contains(insertion) else { throw PackIssue.invalid }
        for row in rows {
            guard let source = row.owner else { continue }
            guard let b = books.first(where: { $0.id == source }), b.book.items.indices.contains(row.index),
                  b.book.items[row.index] == row.card else { throw PackIssue.invalid }
        }
        for i in books.indices {
            let indices = rows.filter { $0.owner == books[i].id }.map(\.index).sorted(by: >)
            for j in indices {
                if i == target && j < insertion { insertion -= 1 }
                books[i].book.items.remove(at: j)
                if books[i].id == Self.bin { books[i].removedFrom.remove(at: j) }
            }
        }
        books[target].book.items.insert(contentsOf: rows.map(\.card), at: insertion)
        if dest == Self.bin { books[target].removedFrom.insert(contentsOf: rows.map { $0.owner ?? Self.inbox }, at: insertion) }
    }
}

@MainActor final class PoseShelf: ObservableObject {
    @Published private(set) var index = ShelfIndex.empty()
    var books: [ShelfBook] { index.books.filter { $0.id != ShelfIndex.bin } }
    var custom: [ShelfBook] { books.filter { $0.id != ShelfIndex.inbox } }
    func get(_ id: UUID) -> ShelfBook? { index.books.first { $0.id == id } }
    func tiles(_ id: UUID) -> [ShelfTile] {
        guard let entry = get(id) else { return [] }
        return entry.book.items.enumerated().map { ShelfTile(owner: id, index: $0.offset, card: $0.element) }
    }
    @Published var favorites = Set(UserDefaults.standard.array(forKey: "look-stars") as? [Int] ?? [])
    @Published var message: String?
    @Published var incoming: UUID?
    @Published var previews: [PackPreview] = []
    struct PackPreview: Identifiable {
        let id = UUID()
        let book: PosePack
        let inboxFile: URL?
    }
    func stage(_ book: PosePack, from file: URL? = nil) throws {
        try book.validate()
        guard book.items.allSatisfy({ $0.ref.map { Look.get($0) != nil } ?? true }) else { throw PackIssue.invalid }
        previews.append(PackPreview(book:book,inboxFile:file))
    }
    func resolve(_ preview: PackPreview, accept: Bool) throws {
        guard previews.first?.id == preview.id else { return }
        if accept { incoming = try save(preview.book) }
        if let url = preview.inboxFile { try files.removeItem(at:url) }
        previews.removeFirst()
    }
    @Published var recent = UserDefaults.standard.stringArray(forKey: "recent-material") ?? []
    @Published var marked = Set(UserDefaults.standard.stringArray(forKey: "saved-material") ?? [])
    func identity(_ row: ShelfTile) -> String {
        if let owner = row.owner, let b = get(owner), b.assets.indices.contains(row.index), let asset = b.assets[row.index] { return asset.uuidString }
        if let ref = row.card.ref { return "look-\(ref)" }
        return Data(SHA256.hash(data: Data((row.card.link ?? "").utf8))).base64EncodedString()
    }
    func isStarred(_ row: ShelfTile) -> Bool {
        if let ref = row.card.ref { return favorites.contains(ref) }
        return marked.contains(identity(row))
    }
    func toggleStar(_ row: ShelfTile) {
        if let ref = row.card.ref { star(ref); return }
        let k = identity(row)
        if marked.contains(k) { marked.remove(k) } else { marked.insert(k) }
        UserDefaults.standard.set(Array(marked), forKey: "saved-material")
    }
    func visit(_ row: ShelfTile) {
        let k = identity(row); recent.removeAll { $0 == k }; recent.insert(k,at:0)
        recent = Array(recent.prefix(60)); UserDefaults.standard.set(recent, forKey:"recent-material")
    }
    func path(_ entry: ShelfBook) -> String {
        var parent = entry.parent, names = [entry.book.name], seen: Set<UUID> = [entry.id]
        while let id = parent, !seen.contains(id), let up = get(id) {
            names.insert(up.book.name, at:0); seen.insert(id); parent = up.parent
        }
        return names.joined(separator:" / ")
    }
    @Published var published = UserDefaults.standard.dictionary(forKey: "my-cloud-codes") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(published, forKey: "my-cloud-codes") }
    }
    private let files = FileManager.default
    private let folder: URL
    private var catalog: URL { folder.appendingPathComponent("index.json") }
    private var locked = false
    private func url(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString).appendingPathExtension("jpg") }

    init(folder: URL = URL.applicationSupportDirectory.appendingPathComponent("PoseShelf", isDirectory: true)) {
        self.folder = folder
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            var root = folder, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try root.setResourceValues(values)
            if files.fileExists(atPath: catalog.path) {
                var stored = try JSONDecoder().decode(ShelfIndex.self, from: Data(contentsOf: catalog))
                for i in stored.books.indices {
                    let b = stored.books[i]
                    guard b.assets.count == b.book.items.count,
                          b.id != ShelfIndex.bin || b.removedFrom.count == b.assets.count else { throw PackIssue.invalid }
                    for (j, asset) in b.assets.enumerated() {
                        if let asset { stored.books[i].book.items[j].jpeg = try Data(contentsOf: url(asset), options: .mappedIfSafe) }
                    }
                }
                index = stored
            } else {
                let urls = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                for file in urls where file.pathExtension == "posepack" {
                    let pack = try PosePack.decode(PosePack.read(file), external: false)
                    index.books.append(ShelfBook(id: UUID(), book: pack))
                }
                if index.books.count > 2 { try commit(index) }
            }
        } catch { locked = true; message = "素材库暂时无法读取，已保留原文件，请稍后重试。" }
    }

    private func commit(_ proposed: ShelfIndex) throws {
        guard !locked else { throw PackIssue.invalid }
        var known = [Data: UUID]()
        for b in index.books {
            for (c, id) in zip(b.book.items, b.assets) { if let bytes = c.jpeg, let id { known[bytes] = id } }
        }
        let old = Set(known.values)
        var disk = proposed, memory = proposed, created = Set<UUID>(), used = Set<UUID>()
        do {
            for i in disk.books.indices {
                var ids: [UUID?] = []
                for j in disk.books[i].book.items.indices {
                    let c = disk.books[i].book.items[j]
                    try PosePack(name: "Check", items: [c]).validate()
                    guard let jpeg = c.jpeg else { ids.append(nil); continue }
                    let id = known[jpeg] ?? UUID()
                    if known[jpeg] == nil {
                        try jpeg.write(to: url(id), options: [.atomic,.completeFileProtection])
                        created.insert(id); known[jpeg] = id
                    }
                    ids.append(id); used.insert(id); disk.books[i].book.items[j].jpeg = nil
                }
                disk.books[i].assets = ids; memory.books[i].assets = ids
            }
            try JSONEncoder().encode(disk).write(to: catalog, options: [.atomic,.completeFileProtection])
        } catch {
            for id in created { try? files.removeItem(at: url(id)) }
            throw error
        }
        index = memory
        for id in old.subtracting(used) { try? files.removeItem(at: url(id)) }
    }
    func applyLabel(_ name: String, to rows: [ShelfTile], create: Bool = false) throws {
        var next = index
        try next.applyLabel(name,to:rows,create:create)
        try commit(next)
    }
    func renameLabel(_ name: String, to replacement: String?) throws {
        var next = index
        try next.renameLabel(name,to:replacement)
        try commit(next)
    }
    func addLoose(_ input: [PoseCard]) throws {
        var next = index
        guard let i = next.books.firstIndex(where: { $0.id == ShelfIndex.inbox }) else { throw PackIssue.invalid }
        for card in input.reversed() {
            if next.books.filter({ $0.id != ShelfIndex.bin }).contains(where: { $0.book.items.contains(where: { x in
                (x.jpeg != nil && x.jpeg == card.jpeg) || (x.link != nil && x.link == card.link)
            }) }) { continue }
            next.books[i].book.items.insert(card, at: 0)
        }
        try commit(next); incoming = ShelfIndex.inbox
    }
    @discardableResult func create(_ name: String, under parent: UUID?) throws -> UUID {
        var next = index
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty && title.count <= 60 && !books.contains(where: { $0.parent == parent && $0.book.name == title }) else { throw PackIssue.invalid }
        let id = UUID(); next.books.append(ShelfBook(id: id, book: PosePack(name: title, items: []), parent: parent))
        try commit(next); return id
    }
    func move(_ rows: [ShelfTile], to id: UUID, before: Int? = nil) throws {
        var next = index
        try next.move(rows, to: id, before: before); try commit(next)
    }
    func restore(_ row: ShelfTile, permanently: Bool = false) throws {
        var next = index
        guard row.owner == ShelfIndex.bin, let i = next.books.firstIndex(where: { $0.id == ShelfIndex.bin }),
              next.books[i].removedFrom.indices.contains(row.index), next.books[i].book.items[row.index] == row.card else { throw PackIssue.invalid }
        let target = next.books[i].removedFrom[row.index]
        if permanently { next.books[i].removedFrom.remove(at: row.index); next.books[i].book.items.remove(at: row.index) }
        else { try next.move([row], to: get(target) != nil ? target : ShelfIndex.inbox) }
        try commit(next)
    }
    func replace(_ row: ShelfTile, with card: PoseCard) throws {
        guard let id = row.owner else { try move([ShelfTile(owner: nil, index: row.index, card: card)], to: ShelfIndex.inbox); return }
        var next = index
        guard let i = next.books.firstIndex(where: { $0.id == id }), next.books[i].book.items.indices.contains(row.index),
              next.books[i].book.items[row.index] == row.card else { throw PackIssue.invalid }
        next.books[i].book.items[row.index] = card; try commit(next)
    }

    func star(_ id: Int) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
        UserDefaults.standard.set(Array(favorites), forKey: "look-stars")
    }

    @discardableResult func save(_ book: PosePack, as existing: UUID? = nil) throws -> UUID {
        guard !book.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, book.name.count <= 60, book.author.count <= 48 else { throw PackIssue.invalid }
        if existing == nil { try book.validate() }
        guard book.items.allSatisfy({ $0.ref.map { Look.get($0) != nil } ?? true }) else { throw PackIssue.invalid }
        if existing == nil, let twin = books.first(where: { $0.book == book }) { return twin.id }
        let id = existing ?? UUID()
        var next = index
        if let i = next.books.firstIndex(where: { $0.id == id }) {
            guard id != ShelfIndex.bin && id != ShelfIndex.inbox else { throw PackIssue.invalid }
            next.books[i].book = book
        } else { next.books.append(ShelfBook(id: id, book: book)) }
        try commit(next)
        return id
    }
    func remove(_ id: UUID) throws {
        guard let victim = custom.first(where: { $0.id == id }) else { throw PackIssue.invalid }
        var next = index
        if !victim.book.items.isEmpty { try next.move(tiles(id), to: ShelfIndex.inbox) }
        for i in next.books.indices where next.books[i].parent == id { next.books[i].parent = victim.parent }
        next.books.removeAll { $0.id == id }; try commit(next)
    }
    func open(_ file: URL) throws {
        let canRead = file.startAccessingSecurityScopedResource()
        defer { if canRead { file.stopAccessingSecurityScopedResource() } }
        guard file.pathExtension.lowercased() == "posepack" else { throw PackIssue.unsupported }
        try stage(PosePack.decode(PosePack.read(file)))
    }
    func receive() {
        guard let root = try? SharedInbox.directory(), let urls = try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for file in urls where ["posepack", "loose"].contains(file.pathExtension) {
            do {
                if previews.contains(where: { $0.inboxFile == file }) { continue }
                let book = try PosePack.decode(PosePack.read(file), external: false)
                if file.pathExtension == "loose" { try addLoose(book.items) }
                else { try stage(book,from:file); continue }
                try files.removeItem(at: file)
            } catch { message = "收件箱中有未能导入的素材：" + error.localizedDescription }
        }
    }
    func redeem(_ raw: String) async throws {
        let word = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let book: PosePack
        if word.uppercased() == "FOOD-01" { book = try Look.example() }
        else if word.hasPrefix("POSE1-") { book = try PosePack.portable(word) }
        else { book = try await PoseCloud.fetch(word) }
        try stage(book)
    }
}

enum PoseCloud {
    static var enabled: Bool { Bundle.main.object(forInfoDictionaryKey: "PosePublishingEnabled") as? Bool == true }
    static let alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    static func normalized(_ value: String) throws -> String {
        let word = value.uppercased().filter { $0 != "-" && !$0.isWhitespace }
        guard word.count == 12, word.allSatisfy({ alphabet.contains($0) }) else { throw PackIssue.missing }
        return word
    }
    private static func container() throws -> CKContainer {
        guard enabled else { throw PackIssue.offline }
        return CKContainer(identifier: "iCloud.com.hgsldswk.legshot")
    }
    static func publish(_ book: PosePack) async throws -> String {
        let service = try container()
        guard try await service.accountStatus() == .available else { throw PackIssue.account }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try book.bytes().write(to: file, options: [.atomic, .completeFileProtection])
        defer { try? FileManager.default.removeItem(at: file) }
        let code = (0..<3).map { _ in String((0..<4).map { _ in alphabet.randomElement()! }) }.joined(separator: "-")
        let id = CKRecord.ID(recordName: try normalized(code))
        let record = CKRecord(recordType: "PosePublication", recordID: id)
        record["book"] = CKAsset(fileURL: file)
        _ = try await service.publicCloudDatabase.save(record)
        return code
    }
    static func fetch(_ code: String) async throws -> PosePack {
        let id = CKRecord.ID(recordName: try normalized(code))
        let service = try container()
        do {
            let row = try await service.publicCloudDatabase.record(for: id)
            guard row.recordType == "PosePublication", let url = (row["book"] as? CKAsset)?.fileURL else { throw PackIssue.missing }
            return try PosePack.decode(PosePack.read(url))
        } catch let err as CKError where err.code == .unknownItem { throw PackIssue.missing }
    }
    static func revoke(_ code: String) async throws {
        let service = try container()
        _ = try await service.publicCloudDatabase.deleteRecord(withID: CKRecord.ID(recordName: normalized(code)))
    }
}
