@preconcurrency import AVFoundation
import CoreMotion
import Foundation

final class Tilt {
    private let manager = CMMotionManager()
    var onUpdate: ((_ pitch: Double, _ roll: Double) -> Void)?

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 15
        manager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let g = data?.gravity else { return }
            let pitch = asin(max(-1, min(1, g.z))) * 180 / .pi
            let roll = atan2(g.x, -g.y) * 180 / .pi
            self?.onUpdate?(pitch, roll)
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }
}

final class Voice {
    private let synthesizer = AVSpeechSynthesizer()
    private var spoken = ""
    private var spokenAt = Date.distantPast

    func say(_ text: String) {
        guard text != spoken, Date().timeIntervalSince(spokenAt) > 1.8 else { return }
        spoken = text
        spokenAt = Date()
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        let language: String
        switch Bundle.main.preferredLocalizations.first {
        case "ja": language = "ja-JP"
        case "en": language = "en-US"
        default: language = "zh-CN"
        }
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        synthesizer.speak(utterance)
    }

    func reset() { synthesizer.stopSpeaking(at: .immediate); spoken = "" }
}
