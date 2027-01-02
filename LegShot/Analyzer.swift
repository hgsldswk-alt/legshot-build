import UIKit
import Vision

enum Analyzer {
    static func subject(in buffer: CVPixelBuffer) -> Subject? {
        let aspect = CGFloat(CVPixelBufferGetWidth(buffer)) / CGFloat(max(1, CVPixelBufferGetHeight(buffer)))
        return subject(with: VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up), aspect: aspect)
    }

    static func subject(in image: UIImage) -> Subject? {
        guard let cg = image.cgImage else { return nil }
        return subject(with: VNImageRequestHandler(cgImage: cg, orientation: CGImagePropertyOrientation(image.imageOrientation)),
                       aspect: image.size.width / max(1,image.size.height))
    }

    private static func subject(with handler: VNImageRequestHandler, aspect: CGFloat) -> Subject? {
        let people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = false
        let poses = VNDetectHumanBodyPoseRequest()
        try? handler.perform([people, poses])
        if let person = person(boxes: people.results ?? [], poses: poses.results ?? [], aspect: aspect) { return person }

        let animals = VNRecognizeAnimalsRequest()
        try? handler.perform([animals])
        if let best = (animals.results ?? []).max(by: { area($0.boundingBox) < area($1.boundingBox) }) {
            return Subject(kind: .animal, box: topLeft(best.boundingBox))
        }

        let salient = VNGenerateAttentionBasedSaliencyImageRequest()
        try? handler.perform([salient])
        guard let object = salient.results?.first?.salientObjects?.first, area(object.boundingBox) > 0.06 else { return nil }
        return Subject(kind: .object, box: topLeft(object.boundingBox))
    }

    private static func person(boxes: [VNHumanObservation], poses: [VNHumanBodyPoseObservation], aspect: CGFloat) -> Subject? {
        if boxes.count > 1 || poses.count > 1 {
            let group = boxes.reduce(CGRect.null) { $0.union(topLeft($1.boundingBox)) }
            return Subject(kind:.person, box:group.isNull ? .zero : group, stance:.group)
        }
        var box = boxes.first.map { topLeft($0.boundingBox) }
        var stance = Subject.Stance.incomplete
        var hip: CGFloat?
        var ankle: CGFloat?
        var head: CGFloat?
        for pose in poses {
            guard let points = try? pose.recognizedPoints(.all) else { continue }
            func y(_ name: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
                guard let p = points[name], p.confidence > 0.25,
                      (0...1).contains(p.location.x), (0...1).contains(p.location.y) else { return nil }
                return CGPoint(x:p.location.x, y:1-p.location.y)
            }
            let hips = [y(.leftHip), y(.rightHip), y(.root)].compactMap { $0 }
            guard !hips.isEmpty else { continue }
            let center = CGPoint(x: hips.map { $0.x }.reduce(0, +) / CGFloat(hips.count),
                                 y: hips.map { $0.y }.reduce(0, +) / CGFloat(hips.count))
            if let b = box, !b.insetBy(dx: -0.02, dy: -0.02).contains(center) { continue }
            hip = center.y
            let ankles = [y(.leftAnkle), y(.rightAnkle)].compactMap { $0 }
            ankle = ankles.map { $0.y }.max()
            if let nose = y(.nose), let neck = y(.neck) { head = nose.y - (neck.y - nose.y) * 1.3 }
            let legs = [Geometry.legStance(hip:y(.leftHip),knee:y(.leftKnee),ankle:y(.leftAnkle),aspect:aspect),
                        Geometry.legStance(hip:y(.rightHip),knee:y(.rightKnee),ankle:y(.rightAnkle),aspect:aspect)]
            if legs.contains(.bent) { stance = .bent }
            else if legs.contains(.standing), y(.leftHip) != nil, y(.rightHip) != nil,
                    let shoulder = y(.neck) ?? y(.leftShoulder) ?? y(.rightShoulder),
                    let face = y(.nose) ?? y(.leftEar) ?? y(.rightEar), face.y < shoulder.y, shoulder.y < center.y,
                    box != nil || head != nil { stance = .standing }
            if box == nil {
                let all = [y(.leftShoulder), y(.rightShoulder), y(.leftAnkle), y(.rightAnkle)].compactMap { $0 } + hips
                let xs = all.map { $0.x }, ys = all.map { $0.y }
                let top = head ?? (ys.min() ?? 0) - 0.08
                let bottom = (ankle ?? ys.max() ?? 1) + 0.03
                box = CGRect(x: (xs.min() ?? 0) - 0.05, y: top, width: (xs.max() ?? 1) - (xs.min() ?? 0) + 0.1,
                             height: bottom - top)
            }
            break
        }
        guard let box else { return nil }
        return Subject(kind: .person, box: box, hipY: hip, ankleY: ankle, stance:stance)
    }

    private static func area(_ r: CGRect) -> CGFloat { r.width * r.height }

    private static func topLeft(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
