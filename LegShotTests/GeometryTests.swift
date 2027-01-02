import UIKit
import XCTest
@testable import LegShot

final class GeometryTests: XCTestCase {
    func testOnlyCompleteStandingSubjectsCanReportRatios() {
        let hip = CGPoint(x:0.5,y:0.51), knee = CGPoint(x:0.5,y:0.70), ankle = CGPoint(x:0.5,y:0.92)
        XCTAssertEqual(Geometry.legStance(hip:hip,knee:knee,ankle:ankle,aspect:0.75),.standing)
        XCTAssertEqual(Geometry.legStance(hip:hip,knee:CGPoint(x:0.72,y:0.55),ankle:ankle,aspect:0.75),.bent)
        XCTAssertEqual(Geometry.legStance(hip:hip,knee:nil,ankle:ankle,aspect:0.75),.incomplete)
        XCTAssertEqual(Geometry.legStance(hip:hip,knee:knee,ankle:CGPoint(x:0.2,y:1.04),aspect:1),.incomplete)
        var value = Demo.ready.subject
        XCTAssertNotNil(value.legRatio)
        for stance in [Subject.Stance.bent, .group, .incomplete] {
            value.stance = stance
            XCTAssertNil(value.legRatio)
            XCTAssertNotEqual(Geometry.advise(subject:value,pitch:Demo.ready.pitch,verticalFOV:67),.ready)
        }
    }
    func testHorizonFollowsTheTilt() {
        XCTAssertEqual(Geometry.horizonY(pitch: 0, verticalFOV: 67), 0.5, accuracy: 0.001)
        XCTAssertGreaterThan(Geometry.horizonY(pitch: 10, verticalFOV: 67), 0.6)
        XCTAssertLessThan(Geometry.horizonY(pitch: -10, verticalFOV: 67), 0.4)
    }

    func testDemoPhotosGetTheRightAdvice() throws {
        XCTAssertEqual(Geometry.advise(subject: Demo.guide.subject, pitch: Demo.guide.pitch, verticalFOV: 67), .tooHigh)
        XCTAssertEqual(Geometry.advise(subject: Demo.ready.subject, pitch: Demo.ready.pitch, verticalFOV: 67), .ready)
        let casual = try XCTUnwrap(Demo.guide.subject.legRatio)
        let guided = try XCTUnwrap(Demo.ready.subject.legRatio)
        XCTAssertGreaterThan(guided, casual + 0.1)
    }

    func testEachProblemHasItsAdvice() {
        XCTAssertEqual(Geometry.advise(subject: nil, pitch: 0, verticalFOV: 67), .find)
        let cut = Subject(kind: .person, box: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.8))
        XCTAssertEqual(Geometry.advise(subject: cut, pitch: 5, verticalFOV: 67), .feetCut)
        let standing = Subject(kind: .person, box: CGRect(x: 0.3, y: 0.15, width: 0.4, height: 0.8), hipY: 0.5, ankleY: 0.92)
        XCTAssertEqual(Geometry.advise(subject: standing, pitch: -8, verticalFOV: 67), .tiltedDown)
        XCTAssertEqual(Geometry.advise(subject: standing, pitch: 30, verticalFOV: 67), .tooSteep)
        let pet = Subject(kind: .animal, box: CGRect(x: 0.6, y: 0.2, width: 0.35, height: 0.75))
        XCTAssertEqual(Geometry.advise(subject: pet, pitch: 5, verticalFOV: 67), .moveRight)
        XCTAssertNil(pet.legRatio)
    }

    func testLeaningAndCroppedCases() {
        XCTAssertGreaterThan(Geometry.horizonY(pitch: 0, verticalFOV: 67, roll: 15, x: 0), 0.55)
        XCTAssertLessThan(Geometry.horizonY(pitch: 0, verticalFOV: 67, roll: 15, x: 1), 0.45)
        let low = Subject(kind: .person, box: CGRect(x: 0.3, y: 0.15, width: 0.4, height: 0.83), hipY: 0.5, ankleY: 0.975)
        XCTAssertEqual(Geometry.advise(subject: low, pitch: 5, verticalFOV: 67), .feetCut)
        let high = Subject(kind: .person, box: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.65), hipY: 0.5, ankleY: 0.8)
        XCTAssertEqual(Geometry.advise(subject: high, pitch: 25, verticalFOV: 67), .tooSteep)
        XCTAssertEqual(Geometry.advise(subject: high, pitch: 18, verticalFOV: 67), .closer)
        XCTAssertEqual(Geometry.advise(subject: high, pitch: 8, verticalFOV: 67), .feetHigh)
        XCTAssertNil(Subject(kind: .person, box: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.8), hipY: 0.55).legRatio)
    }

    func testCompareCard() {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400)).image { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
        }
        let card = Compare.render(casual: Shot(image: photo, ratio: 0.43), guided: Shot(image: photo, ratio: 0.56))
        XCTAssertEqual(card.size, Compare.size)
    }
}
