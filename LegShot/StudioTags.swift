import SwiftUI

enum LabelError: LocalizedError {
    case invalid, duplicate, limit, builtin
    var errorDescription: String? {
        switch self {
        case .invalid: return "请使用 1–32 字，不含空格、逗号，不能用「全部」「未分类」等系统名称。"
        case .duplicate: return "标签已存在，请直接选用。"
        case .limit: return "有素材已达 16 个标签，请先移除一个。这批素材没有改动。"
        case .builtin: return "内置分类不能删除，可以另外添加自己的标签。"
        }
    }
}

extension ShelfIndex {
    static let systemTags = Set(Look.all.flatMap(\.tags))
    static func distinct(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.filter { seen.insert($0).inserted }
    }
    var userTags: [String] {
        let personal = books.filter { $0.id != Self.bin }.flatMap { $0.book.items.flatMap { $0.tags ?? [] } }
        let local = (annotations ?? [:]).values.flatMap { $0 }
        return Self.distinct((labels ?? []) + personal + local).filter { !Self.systemTags.contains($0) }
    }
    func tile(for look: Look) -> ShelfTile {
        var card = look.card
        card.tags = Self.distinct((annotations?[look.id] ?? []) + look.tags)
        return ShelfTile(owner:nil,index:look.id,card:card)
    }
    private func checkName(_ name: String, excluding old: String? = nil) throws {
        guard (1...32).contains(name.count), !name.contains(where:{ $0.isWhitespace || $0 == "," || $0 == "，" }),
              name.rangeOfCharacter(from:.controlCharacters) == nil, !["全部","未分类","未标签"].contains(name) else { throw LabelError.invalid }
        guard !(userTags + Array(Self.systemTags)).contains(where:{ $0 != old && $0.compare(name,options:[.caseInsensitive,.widthInsensitive]) == .orderedSame }) else { throw LabelError.duplicate }
    }
    mutating func applyLabel(_ name: String, to rows: [ShelfTile], create: Bool) throws {
        if create { try checkName(name) }
        else if !Self.systemTags.contains(name) && !userTags.contains(name) { throw LabelError.invalid }
        var next = self, overlay = annotations ?? [:]
        if create { next.labels = [name] + (labels ?? []) }
        let remove = rows.allSatisfy { $0.card.tags?.contains(name) == true }
        for row in rows {
            let current = row.card.tags ?? []
            let tags = remove ? current.filter { $0 != name } : Self.distinct([name] + current)
            guard tags.count <= 16 else { throw LabelError.limit }
            if let owner = row.owner {
                guard owner != Self.bin, let i = next.books.firstIndex(where:{ $0.id == owner }),
                      next.books[i].book.items.indices.contains(row.index), next.books[i].book.items[row.index] == row.card else { throw PackIssue.invalid }
                next.books[i].book.items[row.index].tags = tags
            } else {
                guard let look = Look.get(row.index), tile(for:look).card == row.card else { throw PackIssue.invalid }
                if remove && look.tags.contains(name) { throw LabelError.builtin }
                overlay[row.index] = tags.filter { !look.tags.contains($0) }
            }
        }
        next.annotations = overlay; self = next
    }
    mutating func renameLabel(_ old: String, to new: String?) throws {
        guard !Self.systemTags.contains(old), userTags.contains(old) else { throw LabelError.builtin }
        if let new { try checkName(new,excluding:old) }
        func edited(_ tags: [String]) -> [String] { Self.distinct(tags.compactMap { $0 == old ? new : $0 }) }
        labels = Self.distinct(edited(labels ?? []) + [new].compactMap { $0 })
        annotations = annotations?.mapValues(edited)
        for i in books.indices {
            for j in books[i].book.items.indices {
                if let tags = books[i].book.items[j].tags, tags.contains(old) { books[i].book.items[j].tags = edited(tags) }
            }
        }
    }
}

struct StudioTags: View {
    @ObservedObject var shelf: PoseShelf
    let rows: [ShelfTile]
    let finish: (String?) -> Void
    @State private var text = ""
    @State private var editing: String?
    @State private var deleting = false
    @State private var errorText = ""
    @Environment(\.dismiss) private var dismiss
    private func save(_ name: String, create: Bool) {
        do {
            if let editing { try shelf.renameLabel(editing,to:name); finish(nil) }
            else {
                if create || !rows.isEmpty { try shelf.applyLabel(name,to:rows,create:create) }
                finish(rows.isEmpty ? name : nil)
            }
        } catch { errorText = error.localizedDescription }
    }
    private func entry(_ name: String) -> some View {
        let count = rows.filter { $0.card.tags?.contains(name) == true }.count
        let remove = !rows.isEmpty && count == rows.count
        let locked = remove && rows.contains { $0.owner == nil && Look.get($0.index)?.tags.contains(name) == true }
        return HStack {
            Button { save(name,create:false) } label: {
                HStack {
                    Label(name,systemImage:remove ? "checkmark.circle.fill" : "tag")
                    Spacer()
                    if !rows.isEmpty { Text(locked ? "内置" : (remove ? "移除" : "添加")).font(.caption).foregroundStyle(.secondary) }
                }.contentShape(Rectangle())
            }.disabled(locked)
            if !ShelfIndex.systemTags.contains(name) {
                Button { text = name; editing = name; errorText = "" } label: { Image(systemName:"pencil").frame(width:38,height:36) }.accessibilityLabel("管理 \(name)")
            }
        }.buttonStyle(.borderless)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("例如 雨天街拍",text:$text).accessibilityIdentifier("tagName")
                    Button(editing != nil ? "保存名称" : (rows.isEmpty ? "创建并选图" : "创建并添加")) {
                        save(text.trimmingCharacters(in:.whitespacesAndNewlines),create:true)
                    }.accessibilityIdentifier("createLabel")
                    if editing != nil { Button("删除标签",role:.destructive) { deleting = true } }
                    if !errorText.isEmpty { Text(errorText).foregroundStyle(.red) }
                } footer: {
                    Text(editing != nil ? "改名和删除将同步更新本机同名标签，含回收站，不会删除素材。" : "标签不移动照片，也不复制内置图。分享教程时会带上标签。")
                }
                if editing == nil {
                    Section("我的标签") { ForEach(shelf.index.userTags,id:\.self) { entry($0) } }
                    if !rows.isEmpty { Section("场景") { ForEach(ShelfIndex.systemTags.sorted(),id:\.self) { entry($0) } } }
                }
            }
            .navigationTitle(editing != nil ? "管理标签" : (rows.isEmpty ? "自定义标签" : "给 \(rows.count) 项打标签"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("取消") { if editing != nil { editing = nil; text = ""; errorText = "" } else { dismiss() } } }
            .confirmationDialog("移除所有素材上的这个标签？照片不会被删除。",isPresented:$deleting,titleVisibility:.visible) {
                Button("确认删除标签",role:.destructive) {
                    guard let editing else { return }
                    do { try shelf.renameLabel(editing,to:nil);finish(nil) } catch { errorText = error.localizedDescription }
                }
            }
        }
    }
}
