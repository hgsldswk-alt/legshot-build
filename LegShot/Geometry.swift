import CoreGraphics
import Foundation

struct Subject: Equatable {
    enum Kind: Equatable { case person, animal, object }
    enum Stance: Equatable { case incomplete, standing, bent, group }
    var kind: Kind
    var box: CGRect
    var hipY: CGFloat?
    var ankleY: CGFloat?
    var stance: Stance = .incomplete

    var legRatio: Double? {
        guard kind == .person, stance == .standing, let hipY, let ankleY,
              hipY < ankleY, ankleY <= min(0.97, box.maxY + 0.02) else { return nil }
        return Geometry.legRatio(box: box, hipY: hipY)
    }
}

enum Advice: Equatable {
    case find, feetCut, headCut, stepBack, closer, tiltedDown, tooHigh, feetHigh, tooSteep, moveLeft, moveRight, ready, group, bent

    var text: String {
        switch self {
        case .find: return String(localized: "对准要拍的人")
        case .group: return String(localized: "合照不测比例，可手动拍")
        case .bent: return String(localized: "屈腿时不测比例，可手动拍")
        case .feetCut: return String(localized: "脚没拍全，退后一步")
        case .headCut: return String(localized: "头顶要留空，退后一点")
        case .stepBack: return String(localized: "退后一步，拍全身体")
        case .closer: return String(localized: "走近一点")
        case .tiltedDown: return String(localized: "别往下拍，手机立直")
        case .tooHigh: return String(localized: "手机再放低，放到肚子下面")
        case .feetHigh: return String(localized: "手机上仰一点，让脚贴到下边")
        case .tooSteep: return String(localized: "仰得太多了，脸会变形")
        case .moveLeft: return String(localized: "镜头往左一点")
        case .moveRight: return String(localized: "镜头往右一点")
        case .ready: return String(localized: "现在拍！")
        }
    }

    var symbol: String {
        switch self {
        case .find: return "viewfinder"
        case .group: return "person.2"
        case .bent: return "figure.seated.seatbelt"
        case .feetCut, .headCut, .stepBack: return "arrow.down.right.and.arrow.up.left"
        case .closer: return "arrow.up.left.and.arrow.down.right"
        case .tiltedDown, .feetHigh: return "iphone.gen3.radiowaves.left.and.right"
        case .tooHigh: return "arrow.down.to.line"
        case .tooSteep: return "arrow.turn.right.down"
        case .moveLeft: return "arrow.left"
        case .moveRight: return "arrow.right"
        case .ready: return "checkmark.circle.fill"
        }
    }
}

enum Geometry {
    static func legStance(hip: CGPoint?, knee: CGPoint?, ankle: CGPoint?, aspect: CGFloat) -> Subject.Stance {
        guard let h = hip, let n = knee, let a = ankle, aspect > 0, aspect.isFinite,
              [h,n,a].allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }),
              a.y - h.y > 0.07 else { return .incomplete }
        let part = (n.y - h.y) / (a.y - h.y)
        guard (0.29...0.78).contains(part) else { return .bent }
        let hx = (h.x-n.x)*aspect, hy = h.y-n.y, ax = (a.x-n.x)*aspect, ay = a.y-n.y
        let cosine = Double((hx*ax+hy*ay) / (hypot(hx,hy)*hypot(ax,ay)))
        if cosine > cos(130 * Double.pi / 180) { return .bent }
        return cosine <= cos(148 * Double.pi / 180) ? .standing : .incomplete
    }

    static func pictureRect(aspect: CGFloat, in bounds: CGRect, fill: Bool) -> CGRect {
        guard aspect > 0, bounds.width > 0, bounds.height > 0 else { return bounds }
        let h = fill ? max(bounds.width / aspect, bounds.height) : min(bounds.width / aspect, bounds.height)
        let w = h * aspect
        return CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)
    }

    static func project(_ normalized: CGRect, into picture: CGRect) -> CGRect {
        CGRect(x: picture.minX + normalized.minX * picture.width, y: picture.minY + normalized.minY * picture.height,
               width: normalized.width * picture.width, height: normalized.height * picture.height)
    }

    static func horizonY(pitch: Double, verticalFOV: Double, roll: Double = 0, x: Double = 0.5, aspect: Double = 0.75) -> Double {
        let lean = roll * .pi / 180
        return 0.5 + tan(pitch * .pi / 180) / (2 * tan(verticalFOV * .pi / 360) * cos(lean)) - (x - 0.5) * aspect * tan(lean)
    }

    static func legRatio(box: CGRect, hipY: CGFloat?) -> Double? {
        guard let hipY, box.height > 0.2, box.minY >= 0.01, box.maxY <= 0.985 else { return nil }
        let ratio = Double((box.maxY - hipY) / box.height)
        return (0.25...0.75).contains(ratio) ? ratio : nil
    }

    static func advise(subject: Subject?, pitch: Double, verticalFOV: Double, roll: Double = 0,
                       aspect: Double = 0.75, previewSize: CGSize = .zero) -> Advice {
        guard let subject else { return .find }
        let box = subject.box
        let person = subject.kind == .person
        if person && subject.stance == .group { return .group }
        if person && subject.stance == .bent { return .bent }
        if box.maxY > 0.985 || (subject.ankleY ?? 0) > 0.97 { return .feetCut }
        if box.minY < 0.04 { return .headCut }
        if previewSize.width > 0, previewSize.height > 0 {
            let bounds = CGRect(origin: .zero, size: previewSize)
            let picture = pictureRect(aspect: CGFloat(aspect), in: bounds, fill: true)
            let projected = project(box, into: picture)
            if projected.maxY > bounds.maxY { return .feetCut }
            if projected.minY < 0 { return .headCut }
            if projected.width > bounds.width { return .stepBack }
            if projected.minX < 0 { return .moveLeft }
            if projected.maxX > bounds.maxX { return .moveRight }
        }
        if box.height < 0.5 { return .closer }
        if pitch < -3 { return .tiltedDown }
        if pitch > 22 { return .tooSteep }
        if person, let hip = subject.hipY,
           Double(hip) > horizonY(pitch: pitch, verticalFOV: verticalFOV, roll: roll,
                                  x: Double(box.midX), aspect: aspect) + 0.03 { return .tooHigh }
        if box.maxY < 0.9 { return pitch > 15 ? .closer : .feetHigh }
        if box.midX < 0.36 { return .moveLeft }
        if box.midX > 0.64 { return .moveRight }
        if person, subject.legRatio == nil { return .stepBack }
        return .ready
    }
}
