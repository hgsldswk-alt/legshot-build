import SwiftUI
import UIKit

struct CaptureSlots: PreferenceKey {
    typealias Value = [CaptureFeedback.Slot: Anchor<CGRect>]
    static var defaultValue: Value { [:] }

    static func reduce(value: inout Value, nextValue: () -> Value) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

struct CaptureOverlay: View {
    let capture: CaptureFeedback
    let bounds: CGRect
    let slot: CGRect

    var body: some View {
        TimelineView(.animation) { context in
            let pose = CaptureMotion.pose(
                elapsed: context.date.timeIntervalSince(capture.started),
                keptAfter: capture.result?.time.timeIntervalSince(capture.started)
            )
            ZStack {
                if let image = capture.result?.image, let travel = pose.travel, travel < 1 {
                    printFrame(image, travel: travel)
                }
                if pose.curtain > 0 {
                    let height = bounds.height * 0.5 * pose.curtain
                    VStack(spacing: 0) {
                        ink.frame(height: height)
                            .overlay(alignment: .bottom) { mint.frame(height: 1) }
                        Spacer(minLength: 0)
                        ink.frame(height: height)
                            .overlay(alignment: .top) { mint.frame(height: 1) }
                    }
                }
            }
            .frame(width: bounds.width, height: bounds.height)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func printFrame(_ image: UIImage, travel: CGFloat) -> some View {
        let rect = CaptureMotion.frame(from: bounds, to: slot, travel: travel)
        let corner: CGFloat = capture.slot == .casual ? 12 : slot.width / 2
        let shape = RoundedRectangle(cornerRadius: corner * travel, style: .continuous)
        return Image(uiImage: image)
            .resizable().scaledToFill()
            .frame(width: rect.width, height: rect.height)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white, lineWidth: 1.5 * travel) }
            .shadow(color: .black.opacity(0.32), radius: 8, y: 5)
            .position(x: rect.midX, y: rect.midY)
    }
}
