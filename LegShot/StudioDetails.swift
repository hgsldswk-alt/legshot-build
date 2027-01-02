import SwiftUI
import PhotosUI

struct ImportReview: View {
    @ObservedObject var shelf: PoseShelf
    let packet: PoseShelf.PackPreview
    @State private var warning = ""
    @Environment(\.dismiss) private var dismiss
    private func resolve(_ accept: Bool) {
        do { try shelf.resolve(packet,accept:accept); dismiss() }
        catch { warning = error.localizedDescription }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(packet.book.name).font(.headline)
                    if !packet.book.author.isEmpty { Text(packet.book.author) }
                    Text("共 \(packet.book.items.count) 项，另存后可改编。不会自动访问来源网址。")
                }
                ForEach(packet.book.items.indices,id:\.self) { i in
                    let c = packet.book.items[i]
                    HStack {
                        CardThumb(card:c).frame(width:52,height:64)
                        VStack(alignment:.leading) {
                            Text(c.title)
                            if let link = c.link { Text(link).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                if !warning.isEmpty { Text(warning).foregroundStyle(.red) }
            }.navigationTitle("导入预览").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { resolve(false) } }
                ToolbarItem(placement:.confirmationAction) { Button("导入整组") { resolve(true) }.accessibilityIdentifier("acceptBook") }
            }
        }
    }
}

struct FolderInfo: View {
    @ObservedObject var shelf: PoseShelf
    let entry: ShelfBook
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var author = ""
    @State private var warning = ""
    var body: some View {
        NavigationStack {
            Form {
                TextField("分类名称",text:$name); TextField("署名",text:$author)
                if !warning.isEmpty { Text(warning).foregroundStyle(.red) }
            }.navigationTitle("分类与署名").onAppear { name = entry.book.name; author = entry.book.author }
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") {
                        guard var pack = shelf.get(entry.id)?.book else { return }
                        pack.name = name; pack.author = author
                        do { try shelf.save(pack,as:entry.id); dismiss() } catch { warning = error.localizedDescription }
                    }
                }
            }
        }
    }
}

struct CardEditor: View {
    @ObservedObject var shelf: PoseShelf
    let row: ShelfTile
    @State var card: PoseCard
    @State private var tags = ""
    @State private var change: PhotosPickerItem?
    @State private var warning = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                CardThumb(card:card).frame(height:200)
                PhotosPicker(selection:$change,matching:.images) { Label(card.link == nil ? "更换照片" : "用照片替换链接",systemImage:"photo") }
                TextField("标题",text:$card.title)
                TextField("标签，空格隔开",text:$tags)
                TextField("动作或摆盘",text:$card.note,axis:.vertical)
                TextField("机位和光线",text:$card.shot,axis:.vertical)
                if !warning.isEmpty { Text(warning).foregroundStyle(.red) }
            }.navigationTitle(row.owner == nil ? "改编到未分类" : "编辑素材")
            .onAppear { tags = (card.tags ?? []).joined(separator:" ") }
            .task(id:change) {
                guard let change else { return }; defer { if self.change == change { self.change = nil } }
                do {
                    let photos = try await PoseCard.photos([change]); try Task.checkCancellation()
                    if let data = photos.first?.jpeg {
                        card.ref = nil; card.link = nil; card.jpeg = data
                        card.shot = FramingPoint.removing(from:card.shot)
                    }
                } catch { if !Task.isCancelled { warning = error.localizedDescription } }
            }.toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") {
                        card.tags = ShelfIndex.distinct(tags.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "，" }).map(String.init))
                        do { try shelf.replace(row,with:card); if row.owner == nil { shelf.incoming = ShelfIndex.inbox }; dismiss() }
                        catch { warning = error.localizedDescription }
                    }.disabled(change != nil)
                }
            }
        }
    }
}

struct LookDetail: View {
    @ObservedObject var shelf: PoseShelf
    let row: ShelfTile
    let edit: (PoseCard) -> Void
    let share: () -> Void
    let follow: (UIImage,Bool,FramingPoint?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mirrored = false
    @State private var lesson: PhotoLesson?
    @State private var focus: FramingPoint?
    @State private var photo: UIImage?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    if let photo {
                        Image(uiImage:photo).resizable().scaledToFit()
                            .overlay {
                                if let focus { FramingMarker(point:focus) }
                                GeometryReader { geo in
                                    Color.clear.contentShape(Rectangle()).gesture(SpatialTapGesture().onEnded { event in
                                        guard geo.size.width > 0, geo.size.height > 0 else { return }
                                        focus = FramingPoint(x:event.location.x/geo.size.width,y:event.location.y/geo.size.height)
                                    })
                                }
                            }
                            .frame(maxHeight:490).frame(maxWidth:.infinity)
                            .scaleEffect(x:mirrored ? -1 : 1,y:1).clipShape(RoundedRectangle(cornerRadius:16))
                            .accessibilityIdentifier("largeLook")
                    } else if let link = row.card.link, let url = PoseCard.web(link) {
                        Label("只收到网页链接，暂时没有原图。",systemImage:"link")
                        Text(link).font(.footnote).textSelection(.enabled)
                        Link("打开来源网站",destination:url)
                    } else { ProgressView() }
                    Text(row.card.title).font(.title2.bold())
                    if !row.card.note.isEmpty { Text(row.card.note) }
                    if !row.card.shot.isEmpty { Label(row.card.shot,systemImage:"camera") }
                    if let lesson { LessonPanel(lesson:lesson,card:row.card,focus:$focus,edit:edit) }
                    else if row.card.link == nil { Text("正在本机读图…").font(.callout) }
                    if let ref = row.card.ref, let look = Look.get(ref), let source = URL(string:look.source) {
                        Link("摄影：\(look.by) · Shopify Burst",destination:source).font(.caption)
                    }
                }.padding()
            }
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItemGroup(placement:.primaryAction) {
                    Button { shelf.toggleStar(row) } label: { Image(systemName:shelf.isStarred(row) ? "heart.fill" : "heart") }
                    Button { edit(row.card) } label: { Label("编辑",systemImage:"pencil") }
                    Button(action:share) { Label("分享",systemImage:"square.and.arrow.up") }
                }
            }.safeAreaInset(edge:.bottom) {
                if let photo {
                    HStack {
                        Button { mirrored.toggle() } label: { Label("镜像",systemImage:"arrow.left.and.right.righttriangle.left.righttriangle.right") }.accessibilityIdentifier("flipLook")
                        Spacer(); Button("照着拍") { follow(photo,mirrored,focus) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).accessibilityIdentifier("followLook")
                    }.padding().background(.regularMaterial)
                } else if row.card.link != nil { Button("补一张图") { edit(row.card) }.padding() }
            }
            .task(id:row.id) {
                let card = row.card
                photo = nil; lesson = nil; focus = FramingPoint.read(card.shot)
                guard let image = await Task.detached(priority:.userInitiated,operation:{ card.image }).value, !Task.isCancelled else { return }
                photo = image
                let tags = (card.tags ?? []) + (card.ref.flatMap { Look.get($0)?.tags } ?? [])
                let result = await Task.detached(priority:.userInitiated) {
                    PhotoLesson(size:image.size,subject:Analyzer.subject(in:image),tags:tags)
                }.value
                guard !Task.isCancelled else { return }
                lesson = result
                if focus == nil { focus = result.point }
            }
        }
    }
}

struct WelcomeGuide: View {
    let finish: (Bool) -> Void
    @State private var step = 0
    private let slides = [(309,"拍摄或收图","首页点「拍摄」直接拍。其他 App 支持系统分享图片时，点分享 → 长腿帮拍，不用先存相册。只给网址时先收链接。"),
                          (316,"把一组照片排成教程","散图先到「全部」右边的「未分类」。点「＋ 标签」自建，或多选后打标签。长按拖进底部文件夹，拖到另一张前面排序。"),
                          (312,"让照片教你拍","点图看构图建议，轻点大图选构图点，可写进教程或照着拍。拍摄时可调透明度、移动和镜像，原片不带参考图。"),
                          (331,"把整套拍法交给朋友","分享整组，朋友可打开拍法包或粘贴离线口令。自带照片请发文件。")]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    if let card = Look.get(slides[step].0)?.card { CardThumb(card:card).frame(height:315).clipShape(RoundedRectangle(cornerRadius:22)) }
                    Text(slides[step].1).font(.title2.bold()); Text(slides[step].2)
                    HStack { if step > 0 { Button("上一步") { step -= 1 } }; Spacer()
                        Button(step == 3 ? "试试 FOOD-01" : "下一步") { if step == 3 { finish(true) } else { step += 1 } }.buttonStyle(.borderedProminent)
                    }
                }.padding()
            }.navigationTitle("\(step+1) / 4").navigationBarTitleDisplayMode(.inline).toolbar { Button("跳过") { finish(false) } }
        }
    }
}

struct PublicationList: View {
    @ObservedObject var shelf: PoseShelf
    @State private var revoke: String?
    @State private var warning = ""
    var body: some View {
        Section("已公开的口令") {
            ForEach(shelf.published.keys.sorted(),id:\.self) { word in
                HStack { Text(shelf.published[word] ?? ""); Text(word).textSelection(.enabled); Button("撤回") { revoke = word } }
            }
            if !warning.isEmpty { Text(warning) }
        }.confirmationDialog("撤回只阻止后续下载，不能删除已有副本。",isPresented:Binding(get:{ revoke != nil },set:{ if !$0 { revoke = nil } }),titleVisibility:.visible,presenting:revoke) { word in
            Button("撤回口令",role:.destructive) { Task { do { try await PoseCloud.revoke(word); shelf.published.removeValue(forKey:word) } catch { warning = error.localizedDescription } } }
        }
    }
}
