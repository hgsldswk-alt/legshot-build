import ImageIO
import UIKit

struct PhotoArt {
    let poses: [String: UIImage]
    let tray: UIImage?
    let paper: UIImage?
    let demos: [String: UIImage]
    let canopy: UIImage?
    let pavement: UIImage?

    static func load(demo: Demo?) async -> PhotoArt {
        await Task.detached(priority: .userInitiated) {
            var poses: [String: UIImage] = [:]
            for pose in Pose.allCases {
                poses[pose.rawValue] = thumbnail(pose.rawValue, maxSide: 300)
            }
            var demos: [String: UIImage] = [:]
            if demo != nil {
                for name in [Demo.guide.picture, Demo.ready.picture] {
                    let photo = UIImage(named: name)
                    demos[name] = photo?.preparingForDisplay() ?? photo
                }
            }
            let scene = demo.flatMap { demos[$0.picture] }
            let top = CGRect(x: 0.69, y: 0.01, width: 0.30, height: 0.19)
            let bottom = CGRect(x: 0.01, y: 0.87, width: 0.29, height: 0.13)
            return PhotoArt(poses: poses, tray: thumbnail("pose_tray", maxSide: 920),
                            paper: thumbnail("ivory_paper", maxSide: 640), demos: demos,
                            canopy: background(scene, crop: top), pavement: background(scene, crop: bottom))
        }.value
    }

    private static func thumbnail(_ name: String, maxSide: CGFloat) -> UIImage? {
        guard let image = UIImage(named: name) else { return nil }
        return image.preparingThumbnail(of: CGSize(width: maxSide, height: maxSide))
            ?? image.preparingForDisplay()
    }

    private static func background(_ image: UIImage?, crop: CGRect) -> UIImage? {
        guard let source = image?.cgImage else { return nil }
        let pixels = CGRect(x: 0, y: 0, width: CGFloat(source.width), height: CGFloat(source.height))
        guard let tile = source.cropping(to: Geometry.project(crop, into: pixels).integral) else { return nil }
        return UIImage(cgImage: tile).preparingThumbnail(of: CGSize(width: 86, height: 86))
    }

    static func libraryPhoto(from data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2560,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }.value
    }
}
