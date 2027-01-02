import CoreGraphics
import Foundation

private func ease(_ time: TimeInterval, over duration: TimeInterval) -> CGFloat {
    let t = CGFloat(min(1, max(0, time / duration)))
    return t * t * (3 - 2 * t)
}

struct CaptureMotion: Equatable {
    static let feedbackDuration: TimeInterval = 0.85
    let curtain: CGFloat
    let travel: CGFloat?

    static func pose(elapsed: TimeInterval, keptAfter: TimeInterval?) -> Self {
        let close = 0.105
        guard let keptAfter, elapsed >= max(close, keptAfter) else {
            return Self(curtain: ease(elapsed, over: close), travel: nil)
        }
        let time = elapsed - max(close, keptAfter)
        let open = 1 - ease(time - 0.025, over: 0.125)
        let flight = ease(time - 0.25, over: 0.36)
        return Self(curtain: open, travel: flight)
    }

    static func frame(from source: CGRect, to slot: CGRect, travel: CGFloat) -> CGRect {
        let lift = source.height * 0.2 * travel * (1 - travel)
        return CGRect(x: source.minX + (slot.minX - source.minX) * travel,
                      y: source.minY + (slot.minY - source.minY) * travel - lift,
                      width: source.width + (slot.width - source.width) * travel,
                      height: source.height + (slot.height - source.height) * travel)
    }
}

func photoFrames(from start: Date, duration: TimeInterval) -> [Date] {
    (0...Int(ceil(duration * 60))).map { start.addingTimeInterval(Double($0) / 60) }
}

struct LibraryArrival: Equatable {
    static let duration: TimeInterval = 0.24
    let offset: CGFloat
    let opacity: Double

    static func pose(elapsed: TimeInterval) -> Self {
        let slide = ease(elapsed, over: 0.18)
        let settle = ease(elapsed - 0.18, over: duration - 0.18)
        return Self(offset: 16 - 18 * slide + 2 * settle, opacity: Double(slide))
    }
}

struct MeasurementMotion: Equatable {
    static let duration: TimeInterval = 0.56
    static let finished = Self(line: 1, badgeOffset: 0)
    let line: CGFloat
    let badgeOffset: CGFloat?

    static func start(selected: Date, measured: Date) -> Date {
        max(selected.addingTimeInterval(LibraryArrival.duration), measured)
    }

    static func pose(elapsed: TimeInterval) -> Self {
        if elapsed < 0.30 {
            return Self(line: ease(elapsed, over: 0.30), badgeOffset: nil)
        }
        if elapsed < 0.48 {
            return Self(line: 1, badgeOffset: -18 + 21 * ease(elapsed - 0.30, over: 0.18))
        }
        if elapsed < duration {
            return Self(line: 1, badgeOffset: 3 * (1 - ease(elapsed - 0.48, over: duration - 0.48)))
        }
        return finished
    }
}
