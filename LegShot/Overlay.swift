import SwiftUI
import UIKit

let sunny = Color(red: 1, green: 0.865, blue: 0.405)
let mint = Color(red: 0.701, green: 0.946, blue: 0.854)
let ink = Color(red: 0.175, green: 0.17, blue: 0.16)

struct PaperSurface: View {
    let image: UIImage?

    var body: some View {
        Color(red: 0.995, green: 0.99, blue: 0.978)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

struct AdvicePill: View {
    let advice: Advice
    let scale: CGFloat
    var compact = false

    var body: some View {
        HStack(spacing: 5) {
            if advice != .ready && !compact {
                Image(systemName: advice.symbol).font(.subheadline.bold()).accessibilityHidden(true)
            }
            Text(verbatim: advice.text)
                .accessibilityIdentifier("advice")
        }
        .font(.system(size: compact ? 14 : min(24, max(16, scale * 0.048)), weight: .bold))
        .lineLimit(compact ? 3 : 2)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, compact ? 9 : 16)
        .frame(maxWidth: .infinity, minHeight: compact ? 30 : max(33, scale * 0.082))
        .padding(.vertical, 1)
        .foregroundStyle(ink)
        .background(advice == .ready ? mint : sunny, in: Capsule())
        .padding(compact ? 3 : 4.5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(0.68), lineWidth: 0.9) }
        .shadow(color: .black.opacity(0.26), radius: 7, y: 4)
    }
}

struct RatioBadge: View {
    let ratio: Double
    let casual: Double?
    let paper: UIImage?
    let height: CGFloat
    var compact = false
    var fillWidth = false

    private var gain: Int {
        guard let casual else { return 0 }
        return Int((ratio * 100).rounded()) - Int((casual * 100).rounded())
    }

    var body: some View {
        let radius = height * 0.225
        let badge = RoundedRectangle(cornerRadius: radius, style: .continuous)
        HStack(spacing: compact ? 3 : height * 0.115) {
            Text(verbatim: Compare.ratioText(ratio))
                .font(.system(size: height * 0.348, weight: .bold).monospacedDigit())
                .contentTransition(.numericText(value: ratio))
                .lineLimit(1).minimumScaleFactor(0.7)
            if !compact || gain > 0 {
                HStack(spacing: 1) {
                    if !compact { Image(systemName: "arrow.up").accessibilityHidden(true) }
                    if gain > 0 { Text(verbatim: "+\(gain)") }
                }
                .font(.system(size: height * 0.233, weight: .bold))
                .padding(.horizontal, gain > 0 ? (compact ? 4 : 6) : 0)
                .frame(minWidth: height * 0.38, minHeight: height * 0.38)
                .fixedSize()
                .background(sunny, in: Capsule())
                .shadow(color: .orange.opacity(0.17), radius: 2, y: 1)
            }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, height * (compact ? 0.16 : 0.34))
        .frame(minWidth: compact ? 0 : height * 3.38, maxWidth: fillWidth ? .infinity : nil, minHeight: height)
        .background { PaperSurface(image: paper).clipShape(badge) }
        .overlay { badge.strokeBorder(.white.opacity(0.88), lineWidth: 1) }
        .shadow(color: .black.opacity(0.25), radius: 7, y: 5)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ratio")
    }
}

@MainActor
struct Guides: View {
    let model: ShotModel
    let layout: ViewfinderLayout
    let area: CGRect
    let inspecting: Bool
    var lineProgress: CGFloat = 1

    private var still: Bool { model.still != nil }
    private var readySample: Bool { model.demo != nil && model.advice == .ready && !inspecting }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if !still {
                if !inspecting { compositionFrame }
                if !readySample { horizon }
                footLine
            }
            if let subject = model.subject, lineProgress > 0, still || inspecting || model.demo == nil {
                measurement(subject)
                    .transaction { $0.animation = nil }
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var compositionFrame: some View {
        let top = layout.ratioY
        let bottom = model.demo != nil ? layout.trayY + 6 : layout.size.height * 0.96
        let outline = RoundedRectangle(cornerRadius: layout.unit * 0.05, style: .continuous)
        return outline
            .strokeBorder(.ultraThinMaterial, lineWidth: max(3, layout.unit * 0.012))
            .overlay {
                outline.strokeBorder(.white.opacity(0.57), lineWidth: 0.85)
            }
            .frame(width: layout.guideWidth, height: max(1, bottom - top))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .position(x: layout.midX, y: (top + bottom) / 2)
    }

    private var footLine: some View {
        let sample = model.demo != nil && !inspecting
        let y = sample ? layout.size.height * 0.624 : area.minY + 0.9 * area.height
        let width = layout.guideWidth - 4
        let length = layout.unit * 0.05
        let inside = (model.subject?.box.maxY ?? 0) >= 0.9 && model.advice != .feetCut
        let color = inside && !sample ? mint : sunny
        return ZStack(alignment: .bottom) {
            Rectangle().fill(color).frame(height: 1.6)
            HStack {
                Capsule().fill(color).frame(width: 4, height: length)
                Spacer()
                Capsule().fill(color).frame(width: 4, height: length)
            }
            if !sample && !inside && model.advice != .find {
                Text("脚放这里")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(ink)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(sunny, in: Capsule())
                    .offset(y: inspecting ? -6 : layout.trayTop - y - 9)
            }
        }
        .frame(width: width, height: length, alignment: .bottom)
        .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
        .position(x: layout.midX, y: y - length / 2)
    }

    @ViewBuilder private var horizon: some View {
        let visible = area.intersection(layout.bounds)
        if abs(model.roll) < 35, !visible.isNull, area.width > 0, area.height > 0 {
            let left = heightLine(at: visible.minX)
            let right = heightLine(at: visible.maxX)
            if min(left, right) > visible.minY, max(left, right) < visible.maxY {
                Path { path in
                    path.move(to: CGPoint(x: visible.minX, y: left))
                    path.addLine(to: CGPoint(x: visible.maxX, y: right))
                }
                .stroke(sunny, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
                Text("手机高度")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(ink)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(sunny, in: Capsule())
                    .position(x: visible.maxX - 53, y: heightLine(at: visible.maxX - 53))
            }
        }
    }

    private func heightLine(at x: CGFloat) -> CGFloat {
        let value = Geometry.horizonY(pitch: model.pitch, verticalFOV: model.verticalFOV, roll: model.roll,
                                     x: Double((x - area.minX) / area.width), aspect: Double(area.width / area.height))
        return area.minY + CGFloat(value) * area.height
    }

    @ViewBuilder private func measurement(_ subject: Subject) -> some View {
        let box = Geometry.project(subject.box, into: area)
        if still || inspecting {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(model.advice == .ready && !still ? mint : Color.white, lineWidth: 1.5)
                .frame(width: box.width, height: box.height)
                .position(x: box.midX, y: box.midY)
                .shadow(color: .black.opacity(0.4), radius: 2)
        }
        if subject.kind == .person, let hip = subject.hipY, subject.legRatio != nil {
            let x = min(box.maxX + 8, min(area.maxX, layout.size.width) - 6)
            let hipY = area.minY + hip * area.height
            Path { path in
                path.move(to: CGPoint(x: x - 7, y: hipY))
                path.addLine(to: CGPoint(x: x, y: hipY))
                path.addLine(to: CGPoint(x: x, y: box.maxY))
                path.addLine(to: CGPoint(x: x - 7, y: box.maxY))
            }
            .trim(from: 0, to: lineProgress)
            .stroke(sunny, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .shadow(color: .black.opacity(0.32), radius: 2)
        }
    }
}
