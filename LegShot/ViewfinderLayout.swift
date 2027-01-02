import SwiftUI

struct ViewfinderLayout {
    let size: CGSize
    let insets: EdgeInsets
    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    var midX: CGFloat { size.width / 2 }
    var unit: CGFloat { min(size.width, size.height * 0.56, 510) }
    var margin: CGFloat { max(12, (size.width - 600) / 2) }
    var topY: CGFloat { max(insets.top + 23, size.height * 0.123) }
    var ratioY: CGFloat { max(topY + max(52, unit * 0.152), size.height * 0.207) }
    var cardHeight: CGFloat { max(46, unit * 0.137) }
    var shutterSize: CGFloat { max(66, unit * 0.21) }
    var shutterY: CGFloat {
        min(size.height * 0.895, size.height - insets.bottom - 8 - shutterSize / 2)
    }
    var trayWidth: CGFloat { min(size.width - 118, max(212, unit * 0.605)) }
    var trayHeight: CGFloat { trayWidth * 0.44 }
    var trayBottom: CGFloat { shutterY - shutterSize / 2 - max(14, unit * 0.047) }
    var trayY: CGFloat { trayBottom - trayHeight / 2 }
    var trayTop: CGFloat { trayBottom - trayHeight }
    var guideWidth: CGFloat { max(trayWidth + 14, unit * 0.64) }

    func demoRect(aspect: CGFloat) -> CGRect {
        let y = ratioY + cardHeight * 0.35
        let height = min(size.height * 0.62, shutterY - shutterSize * 0.4 - y)
        let width = max(1, height) * aspect
        return CGRect(x: midX - width / 2, y: y, width: width, height: max(1, height))
    }

    func libraryRect(aspect: CGFloat) -> CGRect {
        let top = ratioY + cardHeight / 2 + 18
        let bottom = size.height - insets.bottom - 72
        let region = CGRect(x: 16, y: top, width: size.width - 32, height: max(1, bottom - top))
        return Geometry.pictureRect(aspect: aspect, in: region, fill: false)
    }
}

struct DemoScene: View {
    let art: PhotoArt
    let photo: UIImage
    let area: CGRect
    let size: CGSize

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if let canopy = art.canopy {
                    Image(uiImage: canopy).resizable().scaledToFill()
                        .frame(width: size.width, height: area.minY + 36).clipped()
                }
                Spacer(minLength: 0)
                if let pavement = art.pavement {
                    Image(uiImage: pavement).resizable().scaledToFill()
                        .frame(width: size.width, height: size.height - area.maxY + 36).clipped()
                }
            }
            .frame(width: size.width, height: size.height)
            ZStack {
                if area.width < size.width {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: size.width, height: area.height).clipped()
                }
                Image(uiImage: photo).resizable()
                    .frame(width: area.width, height: area.height)
                    .mask {
                        if area.width < size.width {
                            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.17),
                                                   .init(color: .white, location: 0.83), .init(color: .clear, location: 1)],
                                           startPoint: .leading, endPoint: .trailing)
                        } else {
                            Color.white
                        }
                    }
            }
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.05),
                                       .init(color: .white, location: 0.98), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .position(x: area.midX, y: area.midY)
            LinearGradient(colors: [Color.orange.opacity(0.14), .clear, .clear, Color.black.opacity(0.2)],
                           startPoint: .top, endPoint: .bottom)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}
