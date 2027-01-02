import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import LegShot

final class ShutterTimingTests: XCTestCase {
    func testImmediateAndAutomaticNeverStartADelay() {
        XCTAssertNil(DelayedShot(timing: .instant, casual: true))
        XCTAssertNil(DelayedShot(timing: .automatic, casual: false))
    }

    func testBothDeadlinesDisplayOnlyPositiveSecondsAndExpireAfterAStall() throws {
        for mode in [ShutterTiming.three, .ten] {
            let delay = try XCTUnwrap(DelayedShot(timing: mode, casual: false))
            for i in 0..<mode.seconds {
                let tick = delay.start.advanced(by: .seconds(i))
                XCTAssertEqual(delay.step(at: tick), .display(mode.seconds - i))
                XCTAssertEqual(delay.step(at: tick.advanced(by: .milliseconds(999))), .display(mode.seconds - i))
            }
            let end = delay.start.advanced(by: .seconds(mode.seconds))
            XCTAssertEqual(delay.step(at: end), .fire)
            XCTAssertEqual(delay.step(at: end.advanced(by: .milliseconds(999))), .fire)
            XCTAssertEqual(delay.step(at: end.advanced(by: .seconds(1))), .expired)
        }
    }

    @MainActor func testCasualAndGuidedEachFireOnceOnlyInTheSelectedSlot() async throws {
        let model = ShotModel(demo: .ready)
        await model.start()
        XCTAssertEqual(model.timing, .instant)
        model.selectTiming(.three)
        for casual in [true, false] {
            model.shoot(casual: casual)
            let timer = try XCTUnwrap(model.countdown)
            let previous = model.capture?.id
            XCTAssertEqual(timer.slot, casual ? .casual : .guided)
            model.advanceCountdown(timer.id, at: timer.start.advanced(by: .milliseconds(2999)))
            XCTAssertEqual(model.countdown?.remaining, 1)
            XCTAssertEqual(model.capture?.id, previous)
            let deadline = timer.start.advanced(by: .seconds(3))
            model.advanceCountdown(timer.id, at: deadline)
            XCTAssertNil(model.countdown)
            let event = try XCTUnwrap(model.capture)
            XCTAssertNotNil(event.result)
            XCTAssertNotEqual(event.id, previous)
            XCTAssertEqual(event.slot, timer.slot)
            if casual { XCTAssertNil(model.guided); XCTAssertNotNil(model.casual) }
            else { XCTAssertNotNil(model.guided); XCTAssertNotNil(model.casual) }
            model.advanceCountdown(timer.id, at: deadline)
            XCTAssertEqual(model.capture?.id, event.id)
            XCTAssertEqual(model.timing, .three)
        }
    }

    @MainActor func testSecondTapOnlyCancelsAndOldTickCannotFireNewRequest() throws {
        let model = ShotModel(demo: .ready)
        model.selectTiming(.ten)
        model.shoot(casual: true)
        let first = try XCTUnwrap(model.countdown)
        model.shoot(casual: false)
        XCTAssertNil(model.countdown)
        XCTAssertNil(model.capture)
        model.shoot(casual: false)
        let second = try XCTUnwrap(model.countdown)
        XCTAssertNotEqual(second.id, first.id)
        model.advanceCountdown(first.id, at: first.start.advanced(by: .seconds(10)))
        XCTAssertEqual(model.countdown?.id, second.id)
        XCTAssertEqual(model.countdown?.remaining, 10)
        model.shoot(casual: false)
        XCTAssertNil(model.countdown)
        XCTAssertNil(model.guided)
    }

    @MainActor func testInterruptionsInvalidateDelayWithoutResuming() async throws {
        let model = ShotModel(demo: .ready)
        await model.start()
        let interrupt: [@MainActor () -> Void] = [
            { model.switchLens() }, { model.picking = true }, { model.browsing = true },
            { model.comparing = true }, { model.choosingTiming = true }, { model.stop() },
            { model.selectTiming(.instant) }, { model.check(UIImage()) }
        ]
        for cancel in interrupt {
            model.selectTiming(.ten)
            model.shoot(casual: false)
            let timer = try XCTUnwrap(model.countdown)
            cancel()
            XCTAssertNil(model.countdown)
            model.picking = false; model.browsing = false; model.comparing = false
            model.choosingTiming = false
            if model.still != nil { model.backToCamera() }
            await model.start()
            model.advanceCountdown(timer.id, at: timer.start.advanced(by: .seconds(10)))
            XCTAssertNil(model.capture)
            XCTAssertNil(model.guided)
        }
    }

    @MainActor func testExpiredRequestKeepsBothPreviousPhotos() async throws {
        let model = ShotModel(demo: .compare)
        await model.start()
        model.comparing = false
        let first = try XCTUnwrap(model.casual?.image)
        let second = try XCTUnwrap(model.guided?.image)
        model.selectTiming(.three)
        model.shoot(casual: false)
        let timer = try XCTUnwrap(model.countdown)
        model.advanceCountdown(timer.id, at: timer.start.advanced(by: .seconds(4)))
        XCTAssertNil(model.countdown)
        XCTAssertNil(model.capture)
        XCTAssertTrue(model.casual?.image === first)
        XCTAssertTrue(model.guided?.image === second)
    }

    @MainActor func testDisconnectionAndImportAlertBlockFreshTapsUntilDismissed() async throws {
        let model = ShotModel(demo: .ready)
        await model.start()
        for disconnected in [true, false] {
            model.selectTiming(.three)
            model.shoot(casual: false)
            let old = try XCTUnwrap(model.countdown)
            if disconnected { model.setInterrupted(true) } else { model.importFailed = true }
            XCTAssertNil(model.countdown)
            model.shoot(casual: true)
            XCTAssertNil(model.countdown)
            model.selectTiming(.automatic)
            model.shoot(casual: false)
            XCTAssertNil(model.capture)
            model.setInterrupted(false); model.importFailed = false
            model.advanceCountdown(old.id, at: old.start.advanced(by: .seconds(3)))
            XCTAssertNil(model.guided)
            model.selectTiming(.ten)
            model.shoot(casual: true)
            XCTAssertNotNil(model.countdown)
            model.cancelCountdown()
        }
    }

    @MainActor func testAutomaticAndTimerAreExclusiveEvenWhenGuideIsReady() throws {
        let model = ShotModel(demo: .ready)
        model.selectTiming(.three)
        model.shoot(casual: true)
        let timer = try XCTUnwrap(model.countdown)
        model.update(Demo.ready.subject)
        XCTAssertEqual(model.countdown?.id, timer.id)
        XCTAssertFalse(model.autoShutter)
        model.autoShutter = true
        XCTAssertEqual(model.timing, .automatic)
        XCTAssertNil(model.countdown)
        model.advanceCountdown(timer.id, at: timer.start.advanced(by: .seconds(3)))
        XCTAssertNil(model.capture)
        model.autoShutter = false
        XCTAssertEqual(model.timing, .instant)
    }

    func testTimingControlReservesOneFullTargetAlongsideTheReadout() {
        for size in [CGSize(width: 320, height: 568), CGSize(width: 375, height: 667),
                     CGSize(width: 390, height: 844), CGSize(width: 430, height: 932)] {
            let layout = ViewfinderLayout(size: size, insets: EdgeInsets(top: 47, leading: 0, bottom: 34, trailing: 0))
            XCTAssertGreaterThanOrEqual(layout.ratioY - layout.topY, 44)
            XCTAssertGreaterThanOrEqual(layout.shutterSize, 66)
            XCTAssertGreaterThanOrEqual(size.width - layout.margin - 44, layout.midX + layout.trayWidth / 2)
            let target = CGRect(x: size.width - layout.margin - 44, y: layout.ratioY - 22, width: 44, height: 44)
            for frame in 0...240 {
                let pose = ReadoutPlacement(layout: layout, progress: CGFloat(frame) / 240)
                let width = pose.width(center: size.width - 2 * layout.margin - 92, side: pose.sideWidth)
                let height: CGFloat = pose.compact ? 36 : layout.cardHeight
                let bounds = CGRect(x: pose.ratio.x - width / 2, y: pose.ratio.y - height / 2,
                                    width: width, height: height)
                XCTAssertFalse(target.intersects(bounds), "\(size) at \(frame)")
            }
        }
    }
}
