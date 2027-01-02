import SwiftUI

enum Pose: String, CaseIterable {
    case step = "pose_step", cross = "pose_cross", heel = "pose_heel"
    case turn = "pose_turn", sit = "pose_sit", walk = "pose_walk"

    var caption: LocalizedStringKey {
        switch self {
        case .step: return "脚往前伸一点"
        case .cross: return "双腿轻轻交叉"
        case .heel: return "后脚轻轻勾起"
        case .turn: return "侧身，重心往后"
        case .sit: return "坐下，双腿前伸"
        case .walk: return "迈步时按快门"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .step: return "一条腿往前伸半步，脚尖轻点地"
        case .cross: return "两腿交叉，前面的脚往外点"
        case .heel: return "靠墙站，后脚勾起、前腿伸直"
        case .turn: return "身体侧 45 度，重心放在后腿"
        case .sit: return "坐在台阶边，腿朝镜头方向伸"
        case .walk: return "往前走两步，迈腿那一下拍"
        }
    }
}

struct PoseTray: View {
    let art: PhotoArt
    let layout: ViewfinderLayout
    @Binding var selected: Int
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var poses: [Pose] { Pose.allCases }
    private var first: Int { selected / 3 * 3 }
    private var width: CGFloat { layout.trayWidth }
    private var height: CGFloat { layout.trayHeight }
    private var side: CGFloat { width * 0.267 }
    private var radius: CGFloat { width * 0.062 }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: width * 0.053) {
                ForEach(first..<(first + 3), id: \.self) { index in
                    choice(index)
                }
            }
            .padding(.top, width * 0.045)
            Button {
                select((selected + 1) % poses.count)
            } label: {
                Text(poses[selected].caption)
                    .font(.system(size: max(13, width * 0.054), weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.78)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle().inset(by: -6))
            }
            .accessibilityLabel(Text("下一个姿势"))
            .accessibilityValue(Text(poses[selected].detail))
            .accessibilityIdentifier("pose")
            .accessibilityAction(named: Text("切换姿势组")) { select((selected + 3) % poses.count) }
        }
        .frame(width: width, height: height)
        .foregroundStyle(ink)
        .background {
            ZStack {
                Color(red: 1, green: 0.94, blue: 0.85)
                if let tray = art.tray {
                    Image(uiImage: tray).resizable()
                }
            }
            .frame(width: width, height: height + 7)
            .mask {
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).padding(.bottom, 7)
                    RoundedRectangle(cornerRadius: 3).frame(width: 17, height: 17)
                        .rotationEffect(.degrees(45)).offset(y: -3)
                }
            }
            .offset(y: 3.5)
            .shadow(color: .black.opacity(0.35), radius: 7, y: 5)
            .accessibilityHidden(true)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .clear, .black.opacity(0.12)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            if expanded {
                Text(poses[selected].detail)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8).padding(.horizontal, 12)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
                    .alignmentGuide(.top) { $0[.bottom] + 10 }
                    .transition(.opacity)
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 22).onEnded { gesture in
            let shift = gesture.translation
            guard abs(shift.width) > abs(shift.height) else { return }
            select((selected + (shift.width < 0 ? 3 : -3) + poses.count) % poses.count)
        })
    }

    private func choice(_ index: Int) -> some View {
        let pose = poses[index]
        let active = index == selected
        let frame = RoundedRectangle(cornerRadius: side * 0.15, style: .continuous)
        return Button {
            if active {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { expanded.toggle() }
            } else {
                select(index)
            }
        } label: {
            Group {
                if let photo = art.poses[pose.rawValue] {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    Color.clear
                }
            }
            .frame(width: side, height: side)
            .clipShape(frame)
            .overlay {
                frame.strokeBorder(active ? sunny : Color.white.opacity(0.55), lineWidth: active ? 3 : 0.75)
            }
            .scaleEffect(active ? 1.025 : 1)
            .shadow(color: .black.opacity(active ? 0.3 : 0.12), radius: active ? 3 : 1, y: 2)
            .contentShape(frame)
        }
        .accessibilityLabel(Text(pose.detail))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(pose.rawValue)
    }

    private func select(_ index: Int) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
            selected = index
            expanded = false
        }
    }
}
