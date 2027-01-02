import SwiftUI

struct ReadoutPlacement {
    static func needsSpace(headY: CGFloat?, layout: ViewfinderLayout, wasSplit: Bool) -> Bool {
        guard let headY else { return false }
        let edge = layout.ratioY + layout.cardHeight / 2
        return headY < edge + (wasSplit ? 24 : 4)
    }

    let advice: CGPoint
    let ratio: CGPoint
    let sideWidth: CGFloat
    let compact: Bool
    private let widthProgress: CGFloat

    init(layout: ViewfinderLayout, progress: CGFloat) {
        let t = min(1, max(0, progress))
        func ease(_ value: CGFloat) -> CGFloat { value * value * (3 - 2 * value) }
        let lead = ease(min(1, 2 * t))
        let follow = ease(max(0, 2 * t - 1))
        compact = t > 0
        widthProgress = lead
        sideWidth = min(150, max(0, (layout.size.width - 2 * layout.margin - 8) / 3))
        let dx = layout.midX - layout.margin - sideWidth / 2
        advice = CGPoint(x: layout.midX - dx * follow,
                         y: layout.topY + (layout.ratioY + 65 - layout.topY) * ease(t))
        ratio = CGPoint(x: layout.midX + dx * lead * lead * lead, y: layout.ratioY + 65 * lead)
    }

    func width(center: CGFloat, side: CGFloat) -> CGFloat {
        center + (min(sideWidth, side) - center) * widthProgress
    }
}

@MainActor
struct CameraReadout: View {
    let model: ShotModel
    let art: PhotoArt
    let area: CGRect
    let layout: ViewfinderLayout
    let inspecting: Bool
    @State private var wasSplit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let head = model.demo == nil ? model.subject.map { Geometry.project($0.box, into: area).minY } : nil
        let automatic = ReadoutPlacement.needsSpace(headY: head, layout: layout, wasSplit: wasSplit)
        let split = inspecting || automatic
        let target: CGFloat = split ? 1 : 0
        Group {
            if reduceMotion {
                cards(at: target)
            } else {
                KeyframeAnimator(initialValue: target, trigger: split) { progress in
                    cards(at: progress)
                } keyframes: { start in
                    LinearKeyframe(start + (target - start) * 0.5, duration: 0.09)
                    LinearKeyframe(target, duration: 0.09)
                }
            }
        }
        .onChange(of: automatic, initial: true) { _, value in wasSplit = value }
        .allowsHitTesting(false)
    }

    private func cards(at progress: CGFloat) -> some View {
        let pose = ReadoutPlacement(layout: layout, progress: progress)
        let betweenTools = max(6, layout.size.width - 2 * (layout.margin + 44))
        return ZStack {
            card(pose, limit: betweenTools - 6) { compact in
                AdvicePill(advice: model.advice, scale: layout.unit, compact: compact)
            }
            .position(pose.advice)
            if let ratio = model.subject?.legRatio {
                card(pose, limit: betweenTools - 4) { compact in
                    RatioBadge(ratio: ratio, casual: model.casual?.ratio, paper: art.paper,
                               height: compact ? 36 : layout.cardHeight, compact: compact, fillWidth: true)
                }
                .position(pose.ratio)
            }
        }
        .transaction { $0.animation = nil }
    }

    private func card<Content: View>(_ pose: ReadoutPlacement, limit: CGFloat,
                                     content: @escaping (Bool) -> Content) -> some View {
        return ReadoutWidth(pose: pose, limit: limit) {
            content(false).opacity(pose.compact ? 0 : 1).accessibilityHidden(pose.compact)
            content(true).opacity(pose.compact ? 1 : 0).accessibilityHidden(!pose.compact)
        }
    }
}

private struct ReadoutWidth: Layout {
    let pose: ReadoutPlacement
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = pose.width(center: min(limit, subviews[0].sizeThatFits(.unspecified).width),
                               side: subviews[1].sizeThatFits(.unspecified).width)
        let visible = subviews[pose.compact ? 1 : 0]
        let height = visible.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}
