import Foundation

enum ShutterTiming: CaseIterable {
    case automatic, instant, three, ten

    var seconds: Int {
        switch self {
        case .automatic, .instant: return 0
        case .three: return 3
        case .ten: return 10
        }
    }
}

struct DelayedShot: Identifiable {
    let id = UUID()
    let slot: CaptureFeedback.Slot
    let seconds: Int
    let start: ContinuousClock.Instant
    var remaining: Int

    init?(timing: ShutterTiming, casual: Bool, start: ContinuousClock.Instant = .now) {
        guard timing.seconds > 0 else { return nil }
        slot = casual ? .casual : .guided
        seconds = timing.seconds
        self.start = start
        remaining = timing.seconds
    }

    enum Step: Equatable { case display(Int), fire, expired }

    func step(at now: ContinuousClock.Instant) -> Step {
        let elapsed = start.duration(to: now)
        let duration = Duration.seconds(seconds)
        if elapsed >= duration + .seconds(1) { return .expired }
        if elapsed >= duration { return .fire }
        return .display(seconds - max(0, Int(elapsed.components.seconds)))
    }
}
