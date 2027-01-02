import CoreGraphics
import Foundation

enum Demo: String {
    case guide, ready, compare

    static func fromArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> Demo? {
        if let flag = arguments.firstIndex(of: "-demo"), arguments.indices.contains(flag + 1) {
            return Demo(rawValue: arguments[flag + 1])
        }
        #if targetEnvironment(simulator)
        return .ready
        #else
        return nil
        #endif
    }

    var picture: String { self == .guide ? "demo_casual" : "demo_guided" }

    var pitch: Double { self == .guide ? -2 : 10 }

    var subject: Subject {
        if self == .guide {
            return Subject(kind: .person, box: CGRect(x: 0.325, y: 0.049, width: 0.355, height: 0.799), hipY: 0.508, ankleY: 0.81, stance: .standing)
        }
        return Subject(kind: .person, box: CGRect(x: 0.33, y: 0.068, width: 0.32, height: 0.911), hipY: 0.469, ankleY: 0.93, stance: .standing)
    }
}
