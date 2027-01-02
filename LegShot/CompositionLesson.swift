import SwiftUI

struct FramingPoint: Equatable {
    let x: Int
    let y: Int
    init(x: CGFloat, y: CGFloat) {
        self.x = Int((min(1,max(0,x))*100).rounded())
        self.y = Int((min(1,max(0,y))*100).rounded())
    }
    var label: String { "构图点：左起 \(x)%，上起 \(y)%" }
    func location(in size: CGSize) -> CGPoint {
        CGPoint(x:size.width*CGFloat(x)/100, y:size.height*CGFloat(y)/100)
    }
    private static func parse(_ line: String) -> FramingPoint? {
        let prefix = "构图点：左起 "
        guard line.hasPrefix(prefix), line.hasSuffix("%") else { return nil }
        let parts = String(line.dropFirst(prefix.count).dropLast()).components(separatedBy:"%，上起 ")
        guard parts.count == 2, parts.allSatisfy({ ($0 == "100" || (1...2).contains($0.count)) && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let x = Int(parts[0]), let y = Int(parts[1]), x <= 100, y <= 100 else { return nil }
        return FramingPoint(x:CGFloat(x)/100, y:CGFloat(y)/100)
    }
    static func read(_ text: String) -> FramingPoint? {
        text.components(separatedBy:.newlines).compactMap(parse).last
    }
    static func removing(from text: String) -> String {
        text.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n")
            .filter { parse($0) == nil && LessonScene.parse($0) == nil }.joined(separator:"\n")
    }
}

struct FramingMarker: View {
    let point: FramingPoint
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Circle().strokeBorder(.black.opacity(0.5),lineWidth:4)
                Circle().strokeBorder(sunny,lineWidth:2).padding(1)
                Circle().fill(sunny).frame(width:5,height:5)
            }.frame(width:26,height:26).position(point.location(in:geo.size))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

enum LessonScene: String, CaseIterable {
    case full = "全身", seated = "坐姿", portrait = "半身", group = "合照", food = "美食", object = "静物"

    static func parse(_ line: String) -> Self? { allCases.first { line == "跟拍拍法：" + $0.rawValue } }
    static func saved(_ shot: String) -> Self? { shot.components(separatedBy:.newlines).compactMap(parse).last }
    static func suggest(tags: [String], subject: Subject?) -> Self {
        if tags.contains("美食") { return .food }
        if tags.contains(where:{ ["合照","双人","多人"].contains($0) }) || subject?.stance == .group { return .group }
        if tags.contains("坐姿") || subject?.stance == .bent { return .seated }
        if tags.contains("半身") { return .portrait }
        if subject?.legRatio != nil || tags.contains("全身") { return .full }
        return subject?.kind == .person ? .portrait : .object
    }
    var action: String {
        switch self {
        case .full: return "重心放在后脚，前脚迈半步，手臂和腰之间留一点空隙。"
        case .seated: return "斜坐在前侧，一脚前伸，另一脚收回，手轻搭在膝盖上。"
        case .portrait: return "一边肩膀往后转，手指轻碰衣领，视线从手边移向镜头。"
        case .group: return "肩膀略微错开。先互看，再一起转头，别挡住旁边的人。"
        case .food: return "主菜旁只留一件餐具，杯子退到斜后方。夹起第一口时再拍一张。"
        case .object: return "移开抢眼的杂物，轻转主体，露出正面和一个侧面。"
        }
    }
    func camera(below: Int?) -> String {
        switch self {
        case .full: return "把手机放到腰高，保持竖直。" + ((below ?? 100) < 5 ? "退半步，别切到鞋底。" : "先对齐脚边，再微调头顶留白。")
        case .seated: return "从前脚这一侧斜拍，镜头降到坐着的腰部高度。错开双膝，留住鞋尖。"
        case .portrait: return "镜头与眼睛齐平，对焦靠近镜头的眼睛。画面下缘避开手腕和手肘。"
        case .group: return "先对齐两侧的人，让脸尽量在同一焦平面，再退一点留全最外侧的手臂。"
        case .food: return "手机先平行桌面，再从斜上方 45° 拍层次。对焦前排食物，留住盘沿。"
        case .object: return "用九宫格交点定位主体，换到与主体齐高再试一张。检查边缘。"
        }
    }
}

struct PhotoLesson {
    let facts: String
    let scene: LessonScene
    let point: FramingPoint
    let below: Int?

    init(size: CGSize, subject: Subject?, tags: [String]) {
        let format = size.width > size.height ? "横幅" : (size.width < size.height ? "竖幅" : "方幅")
        let suggested = LessonScene.suggest(tags:tags,subject:subject)
        scene = suggested
        let box = subject?.box.intersection(CGRect(x:0,y:0,width:1,height:1)) ?? .null
        guard !box.isNull, !box.isEmpty, !(subject?.kind == .person && (suggested == .food || suggested == .group)) else {
            facts = format + (subject?.stance == .group ? " · 检测到多人，不比较站姿比例。" : " · 不估算站姿比例。")
            point = FramingPoint(x:0.5,y:0.5); below = nil; return
        }
        point = FramingPoint(x:box.midX,y:subject?.kind == .person ? box.minY+box.height*0.15 : box.midY)
        let alignment = box.midX < 0.42 ? "偏左" : (box.midX > 0.58 ? "偏右" : "居中")
        facts = "\(format) · 主体\(alignment)，框高约占画面 \(Int((box.height*100).rounded()))%，上方约留 \(Int((box.minY*100).rounded()))%。"
        below = suggested == .full && subject?.legRatio != nil ? Int(((1-box.maxY)*100).rounded()) : nil
    }

    func draft(_ original: PoseCard, scene: LessonScene, focus: FramingPoint) -> PoseCard? {
        func adding(_ s: String, _ line: String) -> String {
            s.contains(line) ? s : [s,line].filter { !$0.isEmpty }.joined(separator:"\n")
        }
        var copy = original
        copy.note = adding(original.note,scene.action)
        copy.shot = adding(FramingPoint.removing(from:original.shot),scene.camera(below:below)) + "\n跟拍拍法：" + scene.rawValue + "\n" + focus.label
        return copy.note.count <= 800 && copy.shot.count <= 800 ? copy : nil
    }
}

struct LessonPanel: View {
    let lesson: PhotoLesson
    let card: PoseCard
    @Binding var focus: FramingPoint?
    let edit: (PoseCard) -> Void
    @State private var selected: LessonScene?

    var body: some View {
        let scene = selected ?? LessonScene.saved(card.shot) ?? lesson.scene
        let point = focus ?? lesson.point
        let draft = lesson.draft(card,scene:scene,focus:point)
        VStack(alignment:.leading,spacing:12) {
            Text("测到的构图").font(.headline)
            Text(lesson.facts)
            if scene == .full, let below = lesson.below { Text("脚下约留 \(below)%") }
            Divider()
            Text("想学哪一种拍法？").font(.headline)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3)) {
                ForEach(LessonScene.allCases,id:\.self) { option in
                    Button { selected = option } label: {
                        Text(option.rawValue).frame(maxWidth:.infinity,minHeight:42)
                            .background(scene == option ? mint : Color.secondary.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
                            .foregroundStyle(scene == option ? ink : Color.primary)
                    }.buttonStyle(.plain).accessibilityAddTraits(scene == option ? .isSelected : [])
                }
            }
            Text("建议试拍 · 不是原片参数").font(.caption.bold())
            Text("01　" + scene.action)
            Text("02　" + scene.camera(below:lesson.below))
            Label(point.label,systemImage:"scope").font(.footnote)
            Text("轻点大图换落点，百分比按未镜像的原图计算。").font(.caption)
            HStack {
                Button("回到建议点") { focus = lesson.point }
                Spacer()
                Button("写进我的教程") { if let draft { edit(draft) } }.disabled(draft == nil)
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("writeLesson")
            }
            if draft == nil { Text("加上建议会超过 800 字，先编辑缩短原文。") }
        }.font(.callout).padding(14).background(mint.opacity(0.22),in:RoundedRectangle(cornerRadius:14))
    }
}
