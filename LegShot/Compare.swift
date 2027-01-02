import SwiftUI
import UIKit

enum Compare {
    static let size = CGSize(width: 1080, height: 1350)

    static func ratioText(_ ratio: Double) -> String {
        String(localized: "腿长比例 \(Int((ratio * 100).rounded()))%")
    }

    static func gain(casual: Shot, guided: Shot) -> Int {
        guard let before = casual.ratio, let after = guided.ratio else { return 0 }
        return Int((after * 100).rounded()) - Int((before * 100).rounded())
    }

    static func render(casual: Shot, guided: Shot, paper: UIImage? = nil) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let bounds = CGRect(origin: .zero, size: size)
            UIColor(red: 0.99, green: 0.98, blue: 0.96, alpha: 1).setFill()
            context.fill(bounds)
            paper?.draw(in: bounds)
            text(String(localized: "随手拍 vs 照着拍"),
                 in: CGRect(x: 36, y: 21, width: 1008, height: 85), size: 56)

            let gain = Compare.gain(casual: casual, guided: guided)
            let showRatios = casual.ratio != nil || guided.ratio != nil
            let panels = [
                (casual, CGFloat(36), String(localized: "随手拍"), false),
                (guided, CGFloat(552), String(localized: "照着拍"), true)
            ]
            for (shot, x, label, selected) in panels {
                let rect = CGRect(x: x, y: 132, width: 492, height: 908)
                photo(shot.image, in: rect, selected: selected, context: context.cgContext)

                let center = rect.midX + (gain > 0 ? (selected ? 30 : -30) : 0)
                let tag = CGRect(x: center - 134, y: showRatios ? 1078 : 1120, width: 268, height: 74)
                let tint = selected ? UIColor(mint) : UIColor(ink).withAlphaComponent(0.09)
                tint.setFill()
                UIBezierPath(roundedRect: tag, cornerRadius: tag.height / 2).fill()
                text(label, in: tag.insetBy(dx: 14, dy: 0), size: 38)
                if let ratio = shot.ratio {
                    text(ratioText(ratio), in: CGRect(x: center - 182, y: 1164, width: 364, height: 72), size: 46)
                }
            }
            if gain > 0 {
                let badge = CGRect(x: 452, y: 1068, width: 176, height: 176)
                UIColor(sunny).setFill()
                UIBezierPath(ovalIn: badge).fill()
                text("+\(gain)", in: CGRect(x: 468, y: 1090, width: 144, height: 80), size: 66)
                text(String(localized: "百分点"), in: CGRect(x: 476, y: 1168, width: 128, height: 44), size: 30)
            }
            text(String(localized: "长腿帮拍"), in: CGRect(x: 36, y: 1266, width: 1008, height: 54),
                 size: 30, color: UIColor(ink).withAlphaComponent(0.72))
        }
    }

    private static func photo(_ image: UIImage, in panel: CGRect, selected: Bool, context: CGContext) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let width = panel.height * image.size.width / image.size.height
        let target = CGRect(x: panel.midX - width / 2, y: panel.minY, width: width, height: panel.height)
        let frame = panel.intersection(target)
        let clip = UIBezierPath(roundedRect: frame, cornerRadius: 40)
        context.saveGState()
        clip.addClip()
        let thumbnail = image.size.height * image.scale > panel.height
            ? image.preparingThumbnail(of: target.size) : nil
        (thumbnail ?? image).draw(in: target)
        context.restoreGState()
        let edge = UIBezierPath(roundedRect: frame.insetBy(dx: -3, dy: -3), cornerRadius: 43)
        (selected ? UIColor(sunny) : UIColor.white).setStroke()
        edge.lineWidth = 7
        edge.stroke()
    }

    private static func text(_ string: String, in rect: CGRect, size: CGFloat, color: UIColor = UIColor(ink)) {
        let line = string as NSString
        var font = UIFont.systemFont(ofSize: size, weight: .bold)
        let measured = line.size(withAttributes: [.font: font])
        let scale = min(1, rect.width / max(1, measured.width), rect.height / max(1, measured.height))
        font = font.withSize(size * scale)
        let fitted = line.size(withAttributes: [.font: font])
        line.draw(at: CGPoint(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2),
                  withAttributes: [.font: font, .foregroundColor: color])
    }
}

struct CompareSheet: View {
    let casual: Shot
    let guided: Shot
    var paper: UIImage? = nil
    @State private var picture: UIImage?
    @State private var saving = false
    @State private var saved = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Revision: Equatable {
        let casual: ObjectIdentifier
        let guided: ObjectIdentifier
        let paper: ObjectIdentifier?
        let ratios: [Double?]
    }

    private var revision: Revision {
        Revision(casual: ObjectIdentifier(casual.image), guided: ObjectIdentifier(guided.image),
                 paper: paper.map { ObjectIdentifier($0) }, ratios: [casual.ratio, guided.ratio])
    }

    private var summary: String {
        let gain = Compare.gain(casual: casual, guided: guided)
        var parts: [String?] = [
            String(localized: "随手拍"), casual.ratio.map(Compare.ratioText),
            String(localized: "照着拍"), guided.ratio.map(Compare.ratioText)
        ]
        if gain > 0 {
            parts.append("+\(gain)")
            parts.append(String(localized: "百分点"))
        }
        return parts.compactMap { $0 }.joined(separator: " ")
    }

    var body: some View {
        VStack(spacing: 16) {
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(.white.opacity(0.85), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.26), radius: 16, y: 8)
                    .accessibilityLabel(Text("随手拍 vs 照着拍"))
                    .accessibilityValue(Text(verbatim: summary))
                    .accessibilityIdentifier("compareImage")
                actions(for: picture)
                    .layoutPriority(1)
                if failed {
                    Text("没存进相册，请到设置里允许")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(sunny)
                        .multilineTextAlignment(.center)
                }
            } else {
                ProgressView().tint(.white)
            }
            Button { dismiss() } label: {
                Text("再拍一次")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(minWidth: 120, minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 560)
        .padding(.horizontal, 16)
        .padding(.vertical, 26)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            Rectangle().fill(.thinMaterial).overlay(Color.black.opacity(0.6))
        }
        .task(id: revision) {
            let printImage = await Task.detached(priority: .userInitiated) { [casual, guided, paper] in
                Compare.render(casual: casual, guided: guided, paper: paper)
            }.value
            guard !Task.isCancelled else { return }
            picture = printImage
            saved = false
            failed = false
        }
    }

    private func actions(for image: UIImage) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button {
                saving = true
                Task {
                    let done = await PhotoAlbum.save(image)
                    saving = false
                    guard picture === image else { return }
                    saved = done
                    failed = !done
                }
            } label: {
                control(saved ? "已存进相册" : "存进相册", icon: saved ? "checkmark" : "square.and.arrow.down",
                        fill: saved ? mint : .white)
            }
            .disabled(saving)
            ShareLink(item: Image(uiImage: image), preview: SharePreview(Text("长腿帮拍"), image: Image(uiImage: image))) {
                control("发给朋友", icon: "paperplane.fill", fill: mint)
            }
        }
    }

    private func control(_ label: LocalizedStringKey, icon: String, fill: Color) -> some View {
        Label(label, systemImage: icon)
            .font(.headline)
            .foregroundStyle(ink)
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(fill, in: Capsule())
            .padding(4)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.55), lineWidth: 1) }
            .contentShape(Capsule())
    }
}
