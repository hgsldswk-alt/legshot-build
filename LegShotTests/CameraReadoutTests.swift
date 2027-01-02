import SwiftUI
import XCTest
@testable import LegShot

final class CameraReadoutTests: XCTestCase {
    private let layout = ViewfinderLayout(size: CGSize(width: 390, height: 844),
                                          insets: EdgeInsets(top: 47, leading: 0, bottom: 34, trailing: 0))

    func testHeadJitterDoesNotReverseTheLastTransition() {
        let edge = layout.ratioY + layout.cardHeight / 2
        var split = false
        let steps: [(CGFloat, Bool)] = [
            (24, false), (4, false), (3, true), (5, true), (0, true), (12, true),
            (23, true), (24, false), (22, false), (8, false), (3, true)
        ]
        for (gap, expected) in steps {
            split = ReadoutPlacement.needsSpace(headY: edge + gap, layout: layout, wasSplit: split)
            XCTAssertEqual(split, expected, "gap = \(gap)")
        }
        XCTAssertFalse(ReadoutPlacement.needsSpace(headY: nil, layout: layout, wasSplit: true))
    }

    func testCenteredAndSplitPosesAndMidpoint() {
        let center = ReadoutPlacement(layout: layout, progress: 0)
        let early = ReadoutPlacement(layout: layout, progress: 0.25)
        let half = ReadoutPlacement(layout: layout, progress: 0.5)
        let late = ReadoutPlacement(layout: layout, progress: 0.75)
        let side = ReadoutPlacement(layout: layout, progress: 1)
        XCTAssertFalse(center.compact)
        XCTAssertTrue(side.compact)
        XCTAssertEqual(center.advice, CGPoint(x: layout.midX, y: layout.topY))
        XCTAssertEqual(center.ratio, CGPoint(x: layout.midX, y: layout.ratioY))
        XCTAssertEqual(side.advice.x, layout.margin + side.sideWidth / 2, accuracy: 0.001)
        XCTAssertEqual(side.ratio.x, layout.size.width - side.advice.x, accuracy: 0.001)
        XCTAssertEqual(side.advice.y, layout.ratioY + 65, accuracy: 0.001)
        XCTAssertEqual(side.ratio.y, side.advice.y, accuracy: 0.001)
        XCTAssertEqual(early.ratio.y, (center.ratio.y + side.ratio.y) / 2, accuracy: 0.001)
        XCTAssertEqual(half.ratio, side.ratio)
        XCTAssertEqual(half.advice.x, center.advice.x)
        XCTAssertEqual(half.advice.y, (center.advice.y + side.advice.y) / 2, accuracy: 0.001)
        XCTAssertEqual(late.advice.x, (center.advice.x + side.advice.x) / 2, accuracy: 0.001)
        XCTAssertEqual(center.width(center: 180, side: 80), 180)
        XCTAssertEqual(early.width(center: 180, side: 80), 130)
        XCTAssertEqual(side.width(center: 180, side: 80), 80)
        XCTAssertEqual(side.width(center: 240, side: 200), side.sideWidth, accuracy: 0.001)
    }

    func testFullWidthCaptionsClearEachOtherAndTheToolsOnSmallScreens() {
        for size in [CGSize(width: 320, height: 568), CGSize(width: 375, height: 667)] {
            let small = ViewfinderLayout(size: size,
                                         insets: EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0))
            let toolEdge = small.margin + 22 + 18
            for frame in 1...120 {
                let pose = ReadoutPlacement(layout: small, progress: CGFloat(frame) / 120)
                let prompt = pose.width(center: size.width - 118, side: pose.sideWidth)
                let badge = pose.width(center: size.width - 116, side: pose.sideWidth)
                let dx = pose.ratio.x - pose.advice.x
                let dy = pose.ratio.y - pose.advice.y
                XCTAssertTrue(dx >= (prompt + badge) / 2 || dy >= 50, "frame \(frame)")
                XCTAssertTrue(pose.advice.x - prompt / 2 >= toolEdge || pose.advice.y - small.ratioY >= 50)
                XCTAssertTrue(pose.ratio.x + badge / 2 <= size.width - toolEdge || pose.ratio.y - small.ratioY >= 36)
            }
        }
    }
}
