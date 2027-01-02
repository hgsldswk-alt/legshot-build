import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct BookEditor: View {
    @ObservedObject var shelf: PoseShelf
    @Environment(\.dismiss) private var dismiss
    @State var book: PosePack
    var id: UUID?
    @State private var added: [PhotosPickerItem] = []
    @State private var working = false
    @State private var message: String?
    @State private var library = false
    @State private var web = ""
    @State private var source: UUID?

    var body: some View {
        NavigationStack {
            List {
                Section("分类与署名") {
                    TextField("如：周末探店", text: $book.name)
                    TextField("创作者（选填）", text: $book.author)
                }
                Section {
                    PhotosPicker(selection: $added, maxSelectionCount: max(1, 24-book.items.count), selectionBehavior: .ordered, matching: .images) {
                        Label("从相册选图", systemImage: "photo.on.rectangle.angled")
                    }
                    Button { library = true } label: { Label("从图鉴选素材", systemImage: "square.grid.2x2") }
                    if !shelf.books.isEmpty {
                        Menu {
                            ForEach(shelf.books) { entry in
                                Menu(entry.book.name) {
                                    ForEach(entry.book.items.indices, id: \.self) { i in
                                        Button(entry.book.items[i].title) { add(entry.book.items[i]) }
                                    }
                                }
                            }
                        } label: { Label("从收件箱或其他分类复制", systemImage: "tray") }
                    }
                    HStack {
                        TextField("粘贴网页链接", text: $web).textInputAutocapitalization(.never).keyboardType(.URL)
                        Button("加入") {
                            guard let card = PoseCard.sharedText(web) else { message = "请输入 http 或 https 链接。"; return }
                            add(card); web = ""
                        }.buttonStyle(.borderless)
                    }
                }.disabled(working || book.items.count >= 24)
                Section("镜头顺序 · \(book.items.count)/24") {
                    ForEach(book.items.indices, id: \.self) { i in
                        DisclosureGroup {
                            TextField("标题", text: $book.items[i].title)
                            TextField("动作或摆盘", text: $book.items[i].note, axis: .vertical)
                            TextField("机位和光线", text: $book.items[i].shot, axis: .vertical)
                            if let url = book.items[i].link { Text(url).font(.caption).textSelection(.enabled) }
                            HStack {
                                Button("上移") { book.items.swapAt(i, i-1) }.disabled(i == 0)
                                Spacer()
                                Button("下移") { book.items.swapAt(i, i+1) }.disabled(i+1 == book.items.count)
                                Spacer()
                                Button("移除", role: .destructive) { book.items.remove(at: i) }
                            }.buttonStyle(.borderless)
                        } label: {
                            HStack {
                                CardThumb(card: book.items[i]).frame(width: 45, height: 55).clipShape(RoundedRectangle(cornerRadius: 7))
                                Text("\(i+1). \(book.items[i].title)").lineLimit(2)
                            }
                        }
                    }
                    .onMove { book.items.move(fromOffsets: $0, toOffset: $1) }
                }
                if let message { Text(message).foregroundStyle(.red) }
            }.disabled(working)
            .navigationTitle(id == nil ? "新建拍法" : "编辑分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        do { shelf.incoming = try shelf.save(book, as: id); dismiss() } catch { message = error.localizedDescription }
                    }.disabled(working || book.items.isEmpty || book.name.isEmpty)
                }
            }
            .sheet(isPresented: $library) {
                NavigationStack {
                    List(Look.all) { item in
                        Button { add(item.card); library = false } label: {
                            HStack { CardThumb(card: item.card).frame(width: 60, height: 80); Text(item.card.title) }
                        }
                    }.navigationTitle("选一张加入").toolbar { Button("关闭") { library = false } }
                }
            }
            .task(id: added) {
                guard !added.isEmpty else { return }
                working = true
                defer { working = false; added = [] }
                do { let rows = try await PoseCard.photos(added); if !Task.isCancelled { book.items += rows } }
                catch { message = error.localizedDescription }
            }
        }
    }
    private func add(_ card: PoseCard) {
        if book.items.count < 24 { book.items.append(card) } else { message = PackIssue.tooLarge.localizedDescription }
    }
}

struct CardThumb: View {
    let card: PoseCard
    @State private var preview: UIImage?
    var body: some View {
        Color.secondary.opacity(0.09).overlay {
            if let preview { Image(uiImage: preview).resizable().scaledToFit() }
            else { Image(systemName: card.link == nil ? "photo" : "link") }
        }.clipped().task(id: card) {
            preview = nil
            let photo = await Task.detached(priority: .utility) { [card] in
                card.image?.preparingThumbnail(of: CGSize(width: 460, height: 630))
            }.value
            if !Task.isCancelled { preview = photo }
        }
    }
}

struct PackAccess: View {
    @ObservedObject var shelf: PoseShelf
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var loading = false
    @State private var files = false
    @State private var errorText: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("输入博主的拍法口令") {
                    TextField("输入或粘贴口令", text: $token, axis: .vertical)
                        .lineLimit(1...4).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(loading ? "正在检查…" : "导入这套拍法") { redeem(token) }.disabled(token.isEmpty)
                }
                Section {
                    Button("用 FOOD-01 体验美食博主的 5 个镜头") { redeem("FOOD-01") }
                    Button("打开 .posepack 拍法包") { files = true }
                } footer: {
                    Text("收到的内容独立保存。只打开可信来源的链接。" + (PoseCloud.enabled ? "" : "此版支持内置口令、离线长口令和文件，尚未连通云口令。"))
                }
                if let errorText { Text(errorText).foregroundStyle(.red) }
            }.disabled(loading).navigationTitle("导入口令")
            .toolbar { Button("取消") { dismiss() }.disabled(loading) }
            .fileImporter(isPresented: $files, allowedContentTypes: [.poseBook]) { result in
                do { try shelf.open(result.get()); dismiss() } catch { errorText = error.localizedDescription }
            }
        }
    }
    private func redeem(_ value: String) {
        guard !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            do { try await shelf.redeem(value); dismiss() }
            catch { errorText = error.localizedDescription }
        }
    }
}

struct BookSharing: View {
    @ObservedObject var shelf: PoseShelf
    let book: PosePack
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var publishing = false
    @State private var confirm = false
    @State private var note = ""
    @State private var code = ""
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(book.name).font(.headline)
                    Text("共 \(book.items.count) 项，含 \(book.items.filter { $0.jpeg != nil }.count) 张自带照片、\(book.items.filter { $0.link != nil }.count) 条链接。只分享有权传播的内容，检查链接与画面里的隐私。")
                    ForEach(book.items.indices, id: \.self) { i in
                        HStack { CardThumb(card: book.items[i]).frame(width: 42, height: 46); Text(book.items[i].link ?? book.items[i].title).font(.caption) }
                    }
                }
                if let file { ShareLink(item: file) { Label("发送完整拍法包", systemImage: "square.and.arrow.up") } }
                if let portable = try? book.portableCode() {
                    ShareLink(item: portable) { Label("分享离线长口令", systemImage: "text.bubble") }
                } else if file != nil, book.items.allSatisfy({ $0.jpeg == nil }) {
                    Text(verbatim: PackIssue.codeTooLarge.localizedDescription).font(.footnote)
                }
                if PoseCloud.enabled {
                    Button("发布并生成短口令") { confirm = true }.disabled(publishing || !code.isEmpty)
                } else { Text("未启用云发布。自带图片请发拍法包，对方用长腿帮拍打开即可。") }
                if !code.isEmpty { Text(code).textSelection(.enabled); ShareLink(item: code) }
                if !note.isEmpty { Text(note) }
            }.navigationTitle("分享预览").toolbar { Button("关闭") { dismiss() }.disabled(publishing) }
            .interactiveDismissDisabled(publishing)
            .task {
                do {
                    let target = FileManager.default.temporaryDirectory.appendingPathComponent("Pose-\(UUID().uuidString)").appendingPathExtension("posepack")
                    try book.bytes().write(to: target, options: [.atomic, .completeFileProtection]); file = target
                } catch { note = error.localizedDescription }
            }
            .onDisappear { if let file { try? FileManager.default.removeItem(at: file) } }
            .confirmationDialog("发布到 Apple 公共云空间？", isPresented: $confirm, titleVisibility: .visible) {
                Button("确认公开这一组") {
                    publishing = true
                    Task {
                        defer { publishing = false }
                        do { code = try await PoseCloud.publish(book); shelf.published[code] = book.name }
                        catch { note = error.localizedDescription }
                    }
                }
            } message: { Text("任何获得口令的人都能保存和转发。口令不是密码。撤回不能删除已下载的副本。") }
        }
    }
}
