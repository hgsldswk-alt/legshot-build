import SwiftUI
import XCTest
@testable import LegShot

final class ViewfinderTests: XCTestCase {
    func testCameraProjectionUsesTheWholeBuffer() {
        let phone = CGRect(x: 0, y: 0, width: 390, height: 844)
        let frame = Geometry.pictureRect(aspect: 0.75, in: phone, fill: true)
        XCTAssertEqual(frame, CGRect(x: -121.5, y: 0, width: 633, height: 844))
        let box = Geometry.project(Demo.ready.subject.box, into: frame)
        XCTAssertEqual(box.minX, 87.39, accuracy: 0.01)
        XCTAssertEqual(box.maxX, 289.95, accuracy: 0.01)
        XCTAssertEqual(box.maxY, 826.276, accuracy: 0.01)
        let pad = CGRect(x: 0, y: 0, width: 768, height: 1024)
        XCTAssertEqual(Geometry.pictureRect(aspect: 0.75, in: pad, fill: true), pad)
    }

    func testAutoShutterNeverTreatsClippedSidesAsReady() {
        let phone = CGSize(width: 390, height: 844)
        func advice(for box: CGRect) -> Advice {
            Geometry.advise(subject: Subject(kind: .person, box: box), pitch: 10, verticalFOV: 67,
                            previewSize: phone)
        }
        XCTAssertEqual(Geometry.advise(subject: Demo.ready.subject, pitch: 10, verticalFOV: 67, previewSize: phone), .ready)
        XCTAssertEqual(advice(for: Demo.ready.subject.box), .stepBack)
        let missingAnkle = Subject(kind: .person, box: Demo.ready.subject.box, hipY: Demo.ready.subject.hipY)
        XCTAssertEqual(Geometry.advise(subject: missingAnkle, pitch: 10, verticalFOV: 67, previewSize: phone), .stepBack)
        XCTAssertEqual(advice(for: CGRect(x: 0.17, y: 0.08, width: 0.45, height: 0.86)), .moveLeft)
        XCTAssertEqual(advice(for: CGRect(x: 0.38, y: 0.08, width: 0.45, height: 0.86)), .moveRight)
        XCTAssertEqual(advice(for: CGRect(x: 0.16, y: 0.08, width: 0.68, height: 0.86)), .stepBack)
    }

    func testPhotoAndControlsAtPortraitSizes() {
        let sizes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (320, 568, 20, 0), (375, 667, 20, 0), (375, 812, 44, 34),
            (390, 844, 47, 34), (402, 874, 62, 34), (440, 956, 62, 34),
            (768, 1024, 24, 20), (1024, 1366, 24, 20)
        ]
        for (w, h, top, bottom) in sizes {
            let layout = ViewfinderLayout(size: CGSize(width: w, height: h),
                                          insets: EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
            let sample = layout.demoRect(aspect: 0.75)
            for demo in [Demo.ready, .guide] {
                let box = Geometry.project(demo.subject.box, into: sample)
                XCTAssertGreaterThan(box.minY, layout.ratioY + layout.cardHeight / 2)
                XCTAssertTrue(layout.bounds.contains(box))
            }
            XCTAssertGreaterThanOrEqual(layout.topY - 22, top)
            XCTAssertGreaterThan(layout.ratioY - layout.cardHeight / 2, layout.topY + 22)
            XCTAssertGreaterThan(layout.trayTop, h * 0.624)
            XCTAssertLessThan(layout.trayBottom + 7, layout.shutterY - layout.shutterSize / 2)
            XCTAssertLessThan(layout.shutterY + layout.shutterSize / 2, h - bottom)
            for aspect in [CGFloat(0.45), 0.75, 1, 1.78, 3.0] {
                let image = layout.libraryRect(aspect: aspect)
                XCTAssertTrue(layout.bounds.contains(image))
                XCTAssertGreaterThan(image.minY, layout.ratioY + layout.cardHeight / 2)
                XCTAssertLessThan(image.maxY, h - bottom - 57)
                XCTAssertEqual(image.width / image.height, aspect, accuracy: 0.001)
            }
        }
    }
}
