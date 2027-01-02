import CoreGraphics
import Foundation
import UIKit
import XCTest
@testable import LegShot

final class PhotoMotionTests: XCTestCase {
    @MainActor
    func testRetakeKeepsTheThumbnailAndTargetsTheNewSlot() async throws {
        let model = ShotModel(demo: .compare)
        await model.start()
        XCTAssertTrue(model.comparing)
        XCTAssertNil(model.capture, "Loading the review demo must not fire the shutter")
        await model.thumbnailTask?.value
        let previous = try XCTUnwrap(model.casualThumbnail)
        XCTAssertTrue(model.casualReady)
        model.comparing = false
        model.shoot(casual: true)
        let retake = try XCTUnwrap(model.capture)
        XCTAssertEqual(retake.slot, .casual)
        XCTAssertTrue(retake.result?.image === model.casual?.image)
        XCTAssertTrue(model.casualThumbnail === previous)
        XCTAssertFalse(model.casualReady)
        model.shoot(casual: false)
        let guided = try XCTUnwrap(model.capture)
        XCTAssertNotEqual(retake.id, guided.id)
        XCTAssertEqual(guided.slot, .guided)
        XCTAssertTrue(guided.result?.image === model.guided?.image)
        await model.thumbnailTask?.value
        XCTAssertNotNil(model.casualThumbnail)
        XCTAssertTrue(model.casualReady)
    }

    @MainActor
    func testRecheckingTheSamePhotoResetsTheMeasurementAndReturningRestoresTheDemo() async throws {
        let model = ShotModel(demo: .ready)
        let image = UIImage()
        model.check(image)
        let first = try XCTUnwrap(model.still)
        model.check(image)
        let second = try XCTUnwrap(model.still)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertNil(second.measured)
        XCTAssertNil(model.subject)
        model.update(Demo.guide.subject)
        XCTAssertNil(model.subject)
        model.backToCamera()
        XCTAssertNil(model.still)
        XCTAssertEqual(model.subject, Demo.ready.subject)
    }

    func testSynchronousShotStillClosesRevealsAndFreezes() throws {
        func pose(_ time: TimeInterval) -> CaptureMotion {
            CaptureMotion.pose(elapsed: time, keptAfter: 0)
        }
        XCTAssertEqual(pose(0), CaptureMotion(curtain: 0, travel: nil))
        XCTAssertEqual(pose(0.0525).curtain, 0.5, accuracy: 0.001)
        XCTAssertNil(pose(0.08).travel)
        XCTAssertEqual(pose(0.11), CaptureMotion(curtain: 1, travel: 0))
        XCTAssertEqual(pose(0.1925).curtain, 0.5, accuracy: 0.001)
        XCTAssertEqual(pose(0.30), CaptureMotion(curtain: 0, travel: 0))
        XCTAssertEqual(try XCTUnwrap(pose(0.535).travel), 0.5, accuracy: 0.001)
        XCTAssertEqual(pose(CaptureMotion.feedbackDuration), CaptureMotion(curtain: 0, travel: 1))
    }

    func testSlowCameraCannotSendAnEmptyFrameToTheSlot() {
        let waiting = CaptureMotion.pose(elapsed: 1.2, keptAfter: nil)
        XCTAssertEqual(waiting, CaptureMotion(curtain: 1, travel: nil))
        XCTAssertEqual(CaptureMotion.pose(elapsed: 1.2, keptAfter: 1.4), waiting)
        XCTAssertEqual(CaptureMotion.pose(elapsed: 1.6, keptAfter: 1.4), CaptureMotion(curtain: 0, travel: 0))
        let end = CaptureMotion.pose(elapsed: 1.4 + CaptureMotion.feedbackDuration, keptAfter: 1.4)
        XCTAssertEqual(end, CaptureMotion(curtain: 0, travel: 1))
    }

    func testFlightReachesEitherButtonIncludingTheMovedComparisonButton() {
        let source = CGRect(x: 0, y: 0, width: 390, height: 844)
        for slot in [CGRect(x: 52, y: 723, width: 44, height: 44),
                     CGRect(x: 294, y: 723, width: 44, height: 44),
                     CGRect(x: 52, y: 619, width: 44, height: 44)] {
            XCTAssertEqual(CaptureMotion.frame(from: source, to: slot, travel: 0), source)
            let mid = CaptureMotion.frame(from: source, to: slot, travel: 0.5)
            XCTAssertTrue(source.contains(mid))
            XCTAssertEqual(mid.midX, (source.midX + slot.midX) / 2, accuracy: 0.001)
            XCTAssertLessThan(mid.midY, (source.midY + slot.midY) / 2)
            XCTAssertGreaterThan(mid.width, slot.width)
            XCTAssertLessThan(mid.width, source.width)
            XCTAssertEqual(CaptureMotion.frame(from: source, to: slot, travel: 1), slot)
        }
    }

    func testPhotoSlidesInDuringOverlapAndSettlesInItsOwnFrame() {
        XCTAssertEqual(LibraryArrival.pose(elapsed: 0), LibraryArrival(offset: 16, opacity: 0))
        XCTAssertEqual(LibraryArrival.pose(elapsed: 0.09), LibraryArrival(offset: 7, opacity: 0.5))
        XCTAssertEqual(LibraryArrival.pose(elapsed: 0.18), LibraryArrival(offset: -2, opacity: 1))
        XCTAssertEqual(LibraryArrival.pose(elapsed: 0.21).offset, -1, accuracy: 0.001)
        XCTAssertEqual(LibraryArrival.pose(elapsed: LibraryArrival.duration), LibraryArrival(offset: 0, opacity: 1))
    }

    func testMeasurementWaitsForBothDetectionAndThePhotoTransition() {
        let selected = Date(timeIntervalSinceReferenceDate: 100)
        let fast = selected.addingTimeInterval(0.02)
        let slow = selected.addingTimeInterval(0.8)
        XCTAssertEqual(MeasurementMotion.start(selected: selected, measured: fast),
                       selected.addingTimeInterval(LibraryArrival.duration))
        XCTAssertEqual(MeasurementMotion.start(selected: selected, measured: slow), slow)
    }

    func testLineCompletesBeforeBadgeDropsAndSettles() throws {
        XCTAssertEqual(MeasurementMotion.pose(elapsed: -0.1), MeasurementMotion(line: 0, badgeOffset: nil))
        XCTAssertEqual(MeasurementMotion.pose(elapsed: 0.15).line, 0.5, accuracy: 0.001)
        XCTAssertNil(MeasurementMotion.pose(elapsed: 0.29).badgeOffset)
        XCTAssertEqual(MeasurementMotion.pose(elapsed: 0.30), MeasurementMotion(line: 1, badgeOffset: -18))
        let dropping = try XCTUnwrap(MeasurementMotion.pose(elapsed: 0.39).badgeOffset)
        XCTAssertEqual(dropping, -7.5, accuracy: 0.001)
        XCTAssertEqual(MeasurementMotion.pose(elapsed: 0.48), MeasurementMotion(line: 1, badgeOffset: 3))
        let settling = try XCTUnwrap(MeasurementMotion.pose(elapsed: 0.52).badgeOffset)
        XCTAssertEqual(settling, 1.5, accuracy: 0.001)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let frames = photoFrames(from: start, duration: MeasurementMotion.duration)
        let last = try XCTUnwrap(frames.last)
        XCTAssertEqual(MeasurementMotion.pose(elapsed: last.timeIntervalSince(start)), .finished)
        XCTAssertEqual(MeasurementMotion.finished, MeasurementMotion(line: 1, badgeOffset: 0))
    }
}
