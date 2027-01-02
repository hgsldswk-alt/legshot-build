import AVFoundation
import CoreVideo
import Foundation
import Observation
import SwiftUI
import UIKit

struct Shot {
    let image: UIImage
    let ratio: Double?
}

struct CaptureFeedback: Identifiable {
    enum Slot: Hashable { case casual, guided }
    let id = UUID()
    let slot: Slot
    let started = Date()
    var result: (image: UIImage, time: Date)?
}

struct LibraryPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
    let selected = Date()
    var measured: Date?
}

@MainActor @Observable
final class ShotModel {
    var subject: Subject?
    var pitch = 0.0
    var roll = 0.0
    var verticalFOV = 67.0
    var frameAspect: CGFloat = 0.75
    var previewSize: CGSize = .zero
    var advice: Advice = .find
    var casual: Shot?
    private(set) var casualThumbnail: UIImage?
    private(set) var thumbnailTask: Task<Void, Never>?
    private(set) var art: PhotoArt?
    var guided: Shot?
    private(set) var capture: CaptureFeedback?
    var casualReady: Bool {
        casualThumbnail != nil && thumbnailTask == nil && capture?.slot != .casual
    }
    var guidedReady: Bool { guided != nil && capture?.slot != .guided }
    var denied = false
    var ultraWide = false
    var voiceOn = false
    private(set) var timing: ShutterTiming = .automatic
    var autoShutter: Bool {
        get { timing == .automatic }
        set { selectTiming(newValue ? .automatic : .instant) }
    }
    private(set) var countdown: DelayedShot?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    private var viewfinderActive = false
    private(set) var interrupted = false
    private var restartID: UUID?
    var retrying: Bool { restartID != nil }
    var importFailed = false { didSet { if importFailed { cancelCountdown() } } }
    var choosingTiming = false { didSet { if choosingTiming { cancelCountdown() } } }
    var comparing = false { didSet { if comparing { cancelCountdown() } } }
    private(set) var still: LibraryPhoto?
    var picking = false { didSet { if picking { cancelCountdown() } } }
    var browsing = false { didSet { if browsing { cancelCountdown() } } }
    var saveFailed = false
    private var readySince: Date?
    private var autoTaken = false

    let camera = Camera()
    private let tilt = Tilt()
    private let voice = Voice()
    let demo: Demo?

    init(demo: Demo? = Demo.fromArguments()) {
        self.demo = demo
        camera.onFieldOfView = { [weak self] degrees in
            guard let self else { return }
            DispatchQueue.main.async { self.verticalFOV = degrees }
        }
        camera.onFrame = { [weak self] buffer in
            guard let self else { return }
            let aspect = CGFloat(CVPixelBufferGetWidth(buffer)) / CGFloat(max(1, CVPixelBufferGetHeight(buffer)))
            let found = Analyzer.subject(in: buffer)
            DispatchQueue.main.async {
                if self.frameAspect != aspect { self.frameAspect = aspect }
                self.update(found)
            }
        }
        tilt.onUpdate = { [weak self] pitch, roll in
            MainActor.assumeIsolated {
                self?.pitch = pitch
                self?.roll = roll
            }
        }
        if let demo {
            timing = .instant
            viewfinderActive = true
            apply(demo)
        }
    }

    func start() async {
        if art == nil {
            let loaded = await PhotoArt.load(demo: demo)
            guard !Task.isCancelled else { return }
            if art == nil {
                art = loaded
                if demo == .compare {
                    keepDemo(.guide, casual: true)
                    keepDemo(.ready, casual: false)
                    comparing = casual != nil && guided != nil
                }
            }
        }
        guard !Task.isCancelled, !browsing else { return }
        if demo != nil { viewfinderActive = true; return }
        let allowed = await Camera.allowed()
        guard !Task.isCancelled, !browsing else { return }
        guard allowed else {
            denied = true
            return
        }
        denied = false
        viewfinderActive = true
        if camera.session.isRunning && !camera.session.isInterrupted { setInterrupted(false) }
        camera.start(ultraWide: ultraWide)
        tilt.start()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func stop() {
        viewfinderActive = false
        restartID = nil
        if capture?.result == nil { capture = nil }
        choosingTiming = false
        cancelCountdown()
        voice.reset()
        guard demo == nil else { return }
        camera.stop()
        tilt.stop()
        readySince = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func update(_ found: Subject?) {
        guard canUseShutter, still == nil else {
            readySince = nil
            return
        }
        subject = found
        advice = Geometry.advise(subject: found, pitch: pitch, verticalFOV: verticalFOV, roll: roll,
                                 aspect: Double(frameAspect), previewSize: previewSize)
        if voiceOn { voice.say(advice.text) }
        if advice == .find, autoTaken { rearm() }
        guard autoShutter, advice == .ready else {
            readySince = nil
            return
        }
        if readySince == nil { readySince = Date() }
        if !autoTaken, let since = readySince, Date().timeIntervalSince(since) > 0.9 {
            shoot(casual: false)
        }
    }

    private var canUseShutter: Bool {
        viewfinderActive && !denied && !browsing && !picking && !comparing && !choosingTiming && !importFailed
            && !interrupted && !retrying && (demo != nil || (UIApplication.shared.applicationState == .active
                && camera.session.isRunning && !camera.session.isInterrupted))
    }

    func setInterrupted(_ blocked: Bool) {
        if !blocked && retrying { return }
        interrupted = blocked || (demo == nil && (!camera.session.isRunning || camera.session.isInterrupted))
        if interrupted {
            cancelCountdown()
            if capture?.result == nil { capture = nil }
        }
    }

    func retryCamera() {
        guard demo == nil, interrupted, !retrying, viewfinderActive, !denied, !browsing, !picking,
              !comparing, still == nil, UIApplication.shared.applicationState == .active,
              !camera.session.isInterrupted else { return }
        cancelCountdown()
        let id = UUID()
        restartID = id
        camera.start(ultraWide: ultraWide, restart: true) { [weak self] ready in
            guard let self, self.restartID == id else { return }
            self.restartID = nil
            self.setInterrupted(!ready)
        }
    }

    func selectTiming(_ choice: ShutterTiming) {
        cancelCountdown()
        guard timing != choice else { return }
        timing = choice
        rearm()
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
        readySince = nil
    }

    func shoot(casual isCasual: Bool) {
        if countdown != nil { cancelCountdown(); return }
        guard canUseShutter else { return }
        if still != nil {
            backToCamera()
            return
        }
        if let capture, capture.result == nil { return }
        guard let request = DelayedShot(timing: timing, casual: isCasual) else {
            takePhoto(casual: isCasual)
            return
        }
        countdown = request
        UISelectionFeedbackGenerator().selectionChanged()
        countdownTask = Task { [weak self] in
            for tick in 1...request.seconds {
                do { try await ContinuousClock().sleep(until: request.start.advanced(by: .seconds(tick))) }
                catch { return }
                guard !Task.isCancelled, self?.countdown?.id == request.id else { return }
                self?.advanceCountdown(request.id, at: .now)
            }
        }
    }

    func advanceCountdown(_ id: UUID, at now: ContinuousClock.Instant) {
        guard let request = countdown, request.id == id else { return }
        guard canUseShutter, still == nil, request.seconds == timing.seconds else {
            cancelCountdown(); return
        }
        switch request.step(at: now) {
        case .display(let seconds):
            if countdown?.remaining != seconds { countdown?.remaining = seconds }
        case .fire:
            cancelCountdown()
            takePhoto(casual: request.slot == .casual)
        case .expired:
            cancelCountdown()
        }
    }

    private func takePhoto(casual isCasual: Bool) {
        guard canUseShutter, still == nil else { return }
        if let capture, capture.result == nil { return }
        let feedback = CaptureFeedback(slot: isCasual ? .casual : .guided)
        capture = feedback
        if isCasual { rearm() } else { autoTaken = true }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if demo != nil {
            keepDemo(isCasual ? .guide : .ready, casual: isCasual)
            return
        }
        camera.capture { [weak self] image in
            guard let self, self.capture?.id == feedback.id else { return }
            guard let image else {
                self.capture = nil
                self.rearm()
                return
            }
            self.keep(Shot(image: image, ratio: nil), casual: isCasual, save: true)
            self.measure(image, casual: isCasual)
        }
    }

    private func keepDemo(_ shown: Demo, casual: Bool) {
        guard let image = art?.demos[shown.picture] else {
            capture = nil
            rearm()
            return
        }
        keep(Shot(image: image, ratio: shown.subject.legRatio), casual: casual, save: false)
    }

    private func keep(_ shot: Shot, casual isCasual: Bool, save: Bool) {
        if let id = capture?.id {
            capture?.result = (shot.image, Date())
            Task {
                try? await Task.sleep(for: .seconds(CaptureMotion.feedbackDuration))
                if capture?.id == id { capture = nil }
            }
        }
        if isCasual {
            casual = shot
            thumbnailTask?.cancel()
            thumbnailTask = Task {
                let thumbnail = await Task.detached(priority: .userInitiated) {
                    shot.image.preparingThumbnail(of: CGSize(width: 180, height: 180))
                }.value
                guard !Task.isCancelled else { return }
                if casual?.image === shot.image { casualThumbnail = thumbnail ?? shot.image }
                thumbnailTask = nil
            }
        } else {
            guided = shot
        }
        guard save else { return }
        Task { saveFailed = !(await PhotoAlbum.save(shot.image)) }
    }

    private func measure(_ image: UIImage, casual isCasual: Bool) {
        Task.detached(priority: .userInitiated) {
            guard let ratio = Analyzer.subject(in: image)?.legRatio else { return }
            await MainActor.run {
                if isCasual, self.casual?.image === image { self.casual = Shot(image: image, ratio: ratio) }
                if !isCasual, self.guided?.image === image { self.guided = Shot(image: image, ratio: ratio) }
            }
        }
    }

    func rearm() {
        autoTaken = false
        readySince = nil
        voice.reset()
    }

    func switchLens() {
        cancelCountdown()
        guard !retrying, !interrupted else { return }
        ultraWide.toggle()
        rearm()
        if demo == nil { camera.start(ultraWide: ultraWide) }
    }

    func check(_ image: UIImage) {
        cancelCountdown()
        let selection = LibraryPhoto(image: image)
        still = selection
        subject = nil
        let mine = selection.id
        Task.detached(priority: .userInitiated) {
            let found = Analyzer.subject(in: image)
            await MainActor.run {
                guard mine == self.still?.id else { return }
                self.subject = found
                self.still?.measured = Date()
            }
        }
    }

    var stillNote: LocalizedStringKey? {
        guard still?.measured != nil else { return nil }
        guard let subject, subject.kind == .person else { return "没找到人" }
        if subject.stance == .group { return "多人同框，换张单人站姿照" }
        if subject.stance == .bent { return "屈腿不比站姿，换张站姿照" }
        return subject.legRatio == nil ? "没量到腿，换张全身照" : nil
    }

    func backToCamera() {
        still = nil
        subject = nil
        advice = .find
        if let demo { apply(demo) }
        rearm()
    }

    private func apply(_ demo: Demo) {
        pitch = demo.pitch
        verticalFOV = 67
        subject = demo.subject
        advice = Geometry.advise(subject: subject, pitch: pitch, verticalFOV: verticalFOV)
    }
}
