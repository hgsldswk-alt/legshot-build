import UIKit
import XCTest
@testable import LegShot

final class ArtTests: XCTestCase {
    func testVisionMeasuresPhotosWithoutDemoCoordinates() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Vision body pose needs a real device")
        #endif
        for name in ["demo_casual", "demo_guided"] {
            let image = try XCTUnwrap(UIImage(named: name, in: Bundle(for: ShotModel.self), compatibleWith: nil))
            XCTAssertNotNil(Analyzer.subject(in: image)?.legRatio, name)
        }
    }
    func testEveryPhotoAndSurfaceLoadsFromAppBundle() {
        let app = Bundle(for: ShotModel.self)
        let names = [
            "demo_casual", "demo_guided",
            "pose_step", "pose_cross", "pose_heel",
            "pose_turn", "pose_sit", "pose_walk",
            "pose_tray", "ivory_paper"
        ]
        for name in names {
            let image = UIImage(named: name, in: app, compatibleWith: nil)
            XCTAssertNotNil(image, "Missing or unreadable imageset: \(name)")
        }
    }
}
