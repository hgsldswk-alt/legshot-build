import SwiftUI
import PhotosUI

private enum CollectionPage: Equatable {
    case guide, all, folder(UUID), untagged, recent, stars
    var folderID: UUID? { if case .folder(let id) = self { return id }; return nil }
}

private enum StudioSheet: Identifiable {
    case labels([ShelfTile])
    case access, help, files, edit(ShelfTile,PoseCard), show(ShelfTile), send(PosePack), compose, settings(ShelfBook)
    var id: String {
        switch self {
        case .labels: return "labels"
        case .access: return "access"
        case .help: return "help"
        case .files: return "files"
        case .edit(let row,_): return "edit" + row.id
        case .show(let row): return "detail" + row.id
        case .send: return "send"
        case .compose: return "compose"
        case .settings(let b): return "settings" + b.id.uuidString
        }
    }
}

struct StudioView: View {
    @ObservedObject var shelf: PoseShelf
    let follow: (UIImage, Bool, FramingPoint?) -> Void
    let camera: () -> Void
    @State private var page: CollectionPage = .guide
    @State private var sheet: StudioSheet?
    @State private var preview: PoseShelf.PackPreview?
    @State private var tag = ""
    @State private var pendingTag: String?
    @State private var inboxOrigin: CollectionPage = .all
    @State private var issue = 0
    private let covers = [242,316,125,503,837,146,546,42,589,62]
    private var hasCover: Bool { page == .guide && tag.isEmpty && search.isEmpty && !selecting }
    @State private var search = ""
    @State private var selection: Set<String> = []
    @State private var selecting = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var loading = false
    @State private var newFolder = false
    @State private var folderName = ""
    @State private var deleteFolder = false
    @State private var permanent: ShelfTile?
    @State private var dragPrefix = UUID().uuidString
    @State private var target: String?
    @AppStorage("studio-introduction") private var taught = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let grid = [GridItem(.adaptive(minimum: 142), spacing: 10)]
    private var current: ShelfBook? { page.folderID.flatMap(shelf.get) }
    private var isBin: Bool { page.folderID == ShelfIndex.bin }
    private var isCustom: Bool { current != nil && !isBin && page.folderID != ShelfIndex.inbox }
    private var catalog: [ShelfTile] { Look.all.map { shelf.index.tile(for:$0) } }
    private var personal: [ShelfTile] { shelf.books.flatMap { shelf.tiles($0.id) } }
    private var title: String {
        switch page {
        case .guide: return "拍摄灵感"
        case .all: return "全部素材"
        case .folder: return current?.book.name ?? "素材库"
        case .untagged: return "未标签"
        case .recent: return "最近使用"
        case .stars: return "我的收藏"
        }
    }
    private var source: [ShelfTile] {
        switch page {
        case .guide: return catalog
        case .folder(let id): return shelf.tiles(id)
        case .all: return personal
        case .untagged: return personal.filter { ($0.card.tags ?? []).isEmpty }
        case .recent:
            let all = catalog + personal
            return shelf.recent.compactMap { ref in all.first { shelf.identity($0) == ref } }
        case .stars: return (catalog + personal).filter { shelf.isStarred($0) }
        }
    }
    private var rows: [ShelfTile] {
        source.filter { tile in
            if hasCover && tile.index == covers[issue] { return false }
            let c = tile.card, tags = c.tags ?? []
            let text = ([c.title,c.note,c.shot,c.link ?? ""] + tags).joined(separator: " ")
            return (tag.isEmpty || tags.contains(tag)) && (search.isEmpty || text.localizedCaseInsensitiveContains(search))
        }
    }
    private var selected: [ShelfTile] { rows.filter { selection.contains($0.id) } }
    private var tags: [String] {
        let values = Set(source.flatMap { $0.card.tags ?? [] })
        let first = ["海边","美食","旅行","街拍","双人","坐姿","全身","男生"]
        let custom = isBin ? [] : (shelf.index.labels ?? [])
        return ShelfIndex.distinct(custom + first.filter(values.contains) + values.subtracting(first).sorted())
    }
    private func go(_ value: CollectionPage) {
        if value.folderID == ShelfIndex.inbox && page != value { inboxOrigin = page == .guide ? .guide : .all }
        page = value; search = ""; tag = ""; selection = []; selecting = false; pendingTag = nil
    }
    private func showIncoming() {
        guard let id = shelf.incoming else { return }
        shelf.incoming = nil; go(.folder(id))
    }
    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { shelf.message = error.localizedDescription }
    }
    private func share(_ input: [ShelfTile]) {
        let pack = PosePack(name: current?.book.name ?? title, author: current?.book.author ?? "", items: input.map(\.card))
        perform { _ = try pack.bytes(); sheet = .send(pack) }
    }
    private func move(_ items: [ShelfTile], _ dest: UUID, before: Int? = nil) {
        perform { try shelf.move(items, to: dest, before: before); go(.folder(dest)) }
    }
    private func accept(_ values: [String], to id: UUID, at place: Int? = nil) -> Bool {
        guard let value = values.first, let row = rows.first(where: { value == dragPrefix + $0.id }), !isBin else { return false }
        let input = selection.contains(row.id) ? selected : [row]
        if let place, input.contains(where: { $0.owner == id && $0.index == place }) { return false }
        move(input, id, before: place); return true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if !taught && page == .guide { welcome }
                    if hasCover { feature }
                    filters
                    if isCustom, let entry = current {
                        if !entry.book.author.isEmpty { Text(entry.book.author).font(.subheadline).foregroundStyle(.secondary) }
                        Button { share(shelf.tiles(entry.id)) } label: { Label("分享整组",systemImage:"square.and.arrow.up") }.disabled(entry.book.items.isEmpty)
                    }
                    if loading { ProgressView("正在收进未分类…") }
                    if let message = shelf.message { Button { shelf.message = nil } label: { Text(message).font(.callout).foregroundStyle(.orange) } }
                    if rows.isEmpty { ContentUnavailableView("这里暂时没有素材", systemImage:"photo.stack", description:Text("试试相册多选、导入口令，或清除搜索和筛选。")) }
                    LazyVGrid(columns: grid, alignment: .leading, spacing: 18) { ForEach(rows) { tile($0) } }
                }.padding(.horizontal,14).padding(.bottom,14)
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .searchable(text:$search, prompt:"搜动作、场景、标签")
            .onChange(of: search) { _,_ in selection = [] }
            .toolbar {
                ToolbarItem(placement:.topBarLeading) { Button(action: camera) { Label("直接拍摄", systemImage:"camera.fill") }.accessibilityIdentifier("returnCamera") }
                ToolbarItem(placement:.topBarTrailing) { if !isBin { Button(selecting ? "完成" : "选择") { selection = []; pendingTag = nil; selecting.toggle() } } }
                ToolbarItem(placement:.topBarTrailing) { options }
            }
            .safeAreaInset(edge:.bottom, spacing:0) { dock }
            .animation(reduceMotion ? nil : .easeInOut(duration:0.23), value:page)
            .sheet(item:$sheet,onDismiss:{ preview = shelf.previews.first }) { item in sheetBody(item) }
            .sheet(item:$preview,onDismiss:{ preview = shelf.previews.first }) { packet in
                ImportReview(shelf:shelf,packet:packet).interactiveDismissDisabled()
            }
            .onChange(of:shelf.previews.first?.id,initial:true) { _,_ in
                if sheet == nil && preview == nil { preview = shelf.previews.first }
            }
            .onChange(of:shelf.incoming,initial:true) { _,_ in showIncoming() }
            .alert("新建文件夹",isPresented:$newFolder) {
                TextField("文件夹名称",text:$folderName)
                Button("取消",role:.cancel) { folderName = "" }
                Button("创建") {
                    perform {
                        let id = try shelf.create(folderName, under:isCustom ? page.folderID : nil)
                        if !selected.isEmpty { move(selected,id) } else { go(.folder(id)) }; folderName = ""
                    }
                }
            } message: { Text(isCustom ? "在当前文件夹内创建，已选素材会一起移入。" : "已选素材会一起移入。") }
            .confirmationDialog("移除文件夹？素材移回未分类，子文件夹上移一级。",isPresented:$deleteFolder,titleVisibility:.visible) {
                Button("移除文件夹",role:.destructive) { if let id = page.folderID { perform { try shelf.remove(id); go(.folder(ShelfIndex.inbox)) } } }
            }
            .confirmationDialog("永久删除本地素材副本？",isPresented:Binding(get:{ permanent != nil },set:{ if !$0 { permanent = nil } }),titleVisibility:.visible,presenting:permanent) { row in
                Button("永久删除",role:.destructive) { perform { try shelf.restore(row,permanently:true) } }
            }
            .task(id:photos) {
                guard !photos.isEmpty else { return }; loading = true
                defer { loading = false; photos = [] }
                do { let saved = try await PoseCard.photos(photos); try Task.checkCancellation(); try shelf.addLoose(saved) }
                catch { if !Task.isCancelled { shelf.message = error.localizedDescription } }
            }
        }.tint(Color(red:0.11,green:0.39,blue:0.29)).preferredColorScheme(.light)
    }
    private var feature: some View {
        HStack(spacing:9) {
            if let row = catalog.first(where:{ $0.index == covers[issue] }) {
                Button { inspect(row) } label: {
                    CardThumb(card:row.card).aspectRatio(2/3,contentMode:.fit)
                        .overlay(alignment:.bottomLeading) { Text("\(issue+1) / \(covers.count)").font(.caption.bold()).padding(9).background(.thinMaterial,in:Capsule()).padding(10) }
                        .clipShape(RoundedRectangle(cornerRadius:19))
                }.accessibilityIdentifier("featuredPose")
                VStack(alignment:.leading,spacing:10) {
                    Text(row.card.title).font(.title3.bold()).lineLimit(3)
                    Text(row.card.shot).font(.subheadline).lineLimit(4)
                    HStack {
                        Button("看拍法") { inspect(row) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        Button { withAnimation(reduceMotion ? nil : .easeInOut(duration:0.22)) { issue = (issue+1)%covers.count } } label: {
                            Image(systemName:"arrow.right.circle").font(.title2).frame(width:40,height:44)
                        }.accessibilityLabel("下一组灵感")
                    }
                }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.background(mint.opacity(0.42),in:RoundedRectangle(cornerRadius:19))
    }
    private var welcome: some View {
        HStack {
            Button { sheet = .help } label: { Label("第一次用？跟拍一组探店照", systemImage:"play.circle.fill") }
            Spacer(); Button("跳过") { taught = true }
        }.font(.subheadline).padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:14))
    }
    private func chip(_ name: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            Text(name).font(.subheadline).lineLimit(1).padding(.horizontal,13).frame(minHeight:40)
                .foregroundStyle(active ? Color.white : Color.primary)
                .background(active ? ink : Color.secondary.opacity(0.10),in:Capsule())
        }.accessibilityAddTraits(active ? .isSelected : [])
    }
    private var filters: some View {
        let inbox = page.folderID == ShelfIndex.inbox
        return ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                chip("全部",active:!inbox && tag.isEmpty) {
                    if inbox { go(inboxOrigin) } else { tag = ""; selection = [] }
                }.accessibilityIdentifier("allChip")
                chip("未分类",active:inbox && tag.isEmpty) { go(.folder(ShelfIndex.inbox)) }
                    .accessibilityIdentifier("inboxChip")
                if !isBin {
                    Button { sheet = .labels(selected) } label: {
                        Label("标签",systemImage:"plus").font(.subheadline.bold()).padding(.horizontal,12).frame(minHeight:40).background(mint.opacity(0.52),in:Capsule())
                    }.accessibilityLabel("自定义标签").accessibilityIdentifier("newTag")
                }
                ForEach(tags,id:\.self) { value in
                    chip(["全部","未分类"].contains(value) ? "#"+value : value,active:tag == value) { tag = value; selection = [] }
                }
            }
        }
    }
    private var options: some View {
        Menu {
            Button("新建文件夹") { newFolder = true }
            Button("编排新教程") { sheet = .compose }
            if isCustom, let current {
                Button("分类与署名") { sheet = .settings(current) }
                Button("移除文件夹",role:.destructive) { deleteFolder = true }
            }
            Button("使用教程") { sheet = .help }
        } label: { Image(systemName:"ellipsis.circle") }
    }
    private func inspect(_ tile: ShelfTile) {
        if selecting {
            if selection.contains(tile.id) { selection.remove(tile.id) } else { selection.insert(tile.id) }
        } else if !isBin { shelf.visit(tile); sheet = .show(tile) }
    }
    @ViewBuilder private func tile(_ row: ShelfTile) -> some View {
        VStack(alignment:.leading,spacing:6) {
            let face = Button { inspect(row) } label: {
                CardThumb(card:row.card).aspectRatio(2/3,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:15))
                    .overlay { if target == row.id || selection.contains(row.id) { RoundedRectangle(cornerRadius:15).stroke(.green,lineWidth:3) } }
                    .overlay(alignment:.topTrailing) { if selecting { Image(systemName:selection.contains(row.id) ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(.white,.green).shadow(radius:3).padding(9) } }
            }.accessibilityLabel(row.card.title).accessibilityIdentifier("look_\(row.id)")
            if isBin { face.disabled(true) } else {
                face.draggable(dragPrefix + row.id) { CardThumb(card:row.card).frame(width:86,height:112).clipShape(RoundedRectangle(cornerRadius:12)) }
                    .dropDestination(for:String.self) { strings,_ in
                        guard let owner = row.owner, owner == page.folderID else { return false }
                        return accept(strings,to:owner,at:row.index)
                    } isTargeted: { over in target = over ? row.id : nil }
            }
            HStack {
                Text(row.card.title).font(.subheadline.bold()).lineLimit(1); Spacer(minLength:2)
                Menu {
                    if isBin {
                        Button("恢复") { perform { try shelf.restore(row) } }
                        Button("永久删除",role:.destructive) { permanent = row }
                    } else {
                        Button(shelf.isStarred(row) ? "取消收藏" : "收藏") { shelf.toggleStar(row) }
                        Button("编辑标签") { sheet = .labels([row]) }
                        Button(row.owner == nil ? "改编副本" : "编辑或换图") { sheet = .edit(row,row.card) }
                        Menu("移到…") { ForEach(shelf.books) { b in Button(shelf.path(b)) { move([row],b.id) } } }
                        Button("分享") { share([row]) }
                        if row.owner != nil { Button("移到回收站",role:.destructive) { move([row],ShelfIndex.bin) } }
                    }
                } label: { Image(systemName:"ellipsis").frame(width:31,height:30) }
            }
            Text(row.card.link != nil ? "来源链接 · 尚无原图" : (row.card.tags ?? []).joined(separator:" · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
    private var dock: some View {
        VStack(spacing:8) {
            if !isBin {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        Button { newFolder = true } label: { Label("新建",systemImage:"folder.badge.plus") }
                        ForEach(shelf.books) { b in
                            Button { if selected.isEmpty { go(.folder(b.id)) } else { move(selected,b.id) } } label: {
                                Label(shelf.path(b),systemImage:b.id == ShelfIndex.inbox ? "tray" : "folder").lineLimit(1)
                                    .padding(.horizontal,12).frame(minHeight:40).background(target == b.id.uuidString || page.folderID == b.id ? mint : Color.secondary.opacity(0.1),in:Capsule())
                            }.dropDestination(for:String.self) { strings,_ in accept(strings,to:b.id) } isTargeted: { over in target = over ? b.id.uuidString : nil }
                        }
                    }.font(.subheadline).padding(.horizontal,12)
                }
            }
            HStack {
                if selecting {
                    Button("全选") { selection = Set(rows.map(\.id)) }
                    Spacer(); Text("已选 \(selection.count)"); Spacer()
                    if let pendingTag {
                        Button("添加「\(pendingTag)」") {
                            perform {
                                let missing = selected.filter { $0.card.tags?.contains(pendingTag) != true }
                                if !missing.isEmpty { try shelf.applyLabel(pendingTag,to:missing) }
                                go(page); tag = pendingTag
                            }
                        }.lineLimit(1).disabled(selection.isEmpty)
                    } else {
                        if !isBin { Button("标签") { sheet = .labels(selected) }.disabled(selection.isEmpty) }
                        Button("分享") { share(selected) }.disabled(selection.isEmpty)
                        if selected.allSatisfy({ $0.owner != nil }) { Button("删除",role:.destructive) { move(selected,ShelfIndex.bin) }.disabled(selection.isEmpty) }
                    }
                } else {
                    Button { go(.guide) } label: { dockItem("图鉴","photo.stack") }; Spacer()
                    Button { sheet = .files } label: { dockItem("素材库","folder") }.accessibilityIdentifier("myShelf"); Spacer()
                    Button(action:camera) { dockItem("拍摄","camera.fill").padding(.horizontal,6).padding(.vertical,5).background(ink,in:RoundedRectangle(cornerRadius:16)).foregroundStyle(mint) }.accessibilityIdentifier("directShoot"); Spacer()
                    PhotosPicker(selection:$photos,maxSelectionCount:24,selectionBehavior:.ordered,matching:.images) { dockItem("收照片","plus.circle.fill") }.disabled(loading); Spacer()
                    Button { sheet = .access } label: { dockItem("导入口令","number") }.accessibilityIdentifier("redeemBook")
                }
            }.frame(minHeight:46).padding(.horizontal,12)
        }.padding(.vertical,7).background(.regularMaterial)
    }
    private func dockItem(_ label: LocalizedStringKey, _ symbol: String) -> some View {
        VStack(spacing:3) { Image(systemName:symbol).font(.title3); Text(label).font(.caption) }.frame(minWidth:46)
    }
    @ViewBuilder private func sheetBody(_ item: StudioSheet) -> some View {
        switch item {
        case .labels(let input):
            StudioTags(shelf:shelf,rows:input) { pending in
                sheet = nil
                go(source.isEmpty ? .guide : page)
                if let pending { pendingTag = pending; selecting = true }
            }
        case .help: WelcomeGuide { tryImport in taught = true; sheet = nil; if tryImport { perform { go(.folder(try shelf.save(Look.example()))) } } }
        case .access: PackAccess(shelf:shelf)
        case .send(let pack): BookSharing(shelf:shelf,book:pack)
        case .compose: BookEditor(shelf:shelf,book:PosePack(name:"",items:[]))
        case .settings(let b): FolderInfo(shelf:shelf,entry:b)
        case .edit(let row,let initial): CardEditor(shelf:shelf,row:row,card:initial)
        case .show(let row):
            LookDetail(shelf:shelf,row:row,edit:{ sheet = .edit(row,$0) },share:{ share([row]) }) { image,flipped,point in
                sheet = nil; follow(image,flipped,point)
            }
        case .files:
            NavigationStack {
                List {
                    pageButton(.all,"全部素材","photo.stack")
                    pageButton(.folder(ShelfIndex.inbox),"未分类","tray")
                    pageButton(.untagged,"未标签","tag")
                    pageButton(.stars,"我的收藏","heart")
                    pageButton(.recent,"最近使用","clock")
                    pageButton(.folder(ShelfIndex.bin),"回收站","trash")
                    Section("我的文件夹") {
                        ForEach(shelf.custom.sorted { shelf.path($0) < shelf.path($1) }) { b in pageButton(.folder(b.id),shelf.path(b),"folder") }
                    }
                    if PoseCloud.enabled { PublicationList(shelf:shelf) }
                }.navigationTitle("素材库").toolbar { Button("关闭") { sheet = nil } }
            }.presentationDetents([.medium,.large])
        }
    }
    private func pageButton(_ value: CollectionPage, _ name: String, _ icon: String) -> some View {
        Button { go(value); sheet = nil } label: { HStack { Label(name,systemImage:icon); Spacer(); if let id = value.folderID { Text("\(shelf.get(id)?.book.items.count ?? 0)").foregroundStyle(.secondary) } } }
    }
}
