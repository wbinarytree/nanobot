import SwiftUI
import UIKit

/// The WebUI's theme artwork. The app target bundles it straight from `webui/src/assets` (see
/// `ios/project.yml`), so both clients paint from the same files. Previews and package tests have no
/// copy, and their scenes draw without the pictures.
@MainActor
enum ThemeArt {
    private static var images: [String: UIImage] = [:]

    static func image(_ name: String) -> UIImage? {
        if let image = images[name] { return image }
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp"),
              let image = UIImage(contentsOfFile: url.path)?.preparingForDisplay() else { return nil }
        images[name] = image
        return image
    }

    /// The image `points` wide, to tile at the stylesheet's `background-size`.
    static func tile(_ name: String, points: CGFloat) -> UIImage? {
        let key = "\(name)@\(points)"
        if let image = images[key] { return image }
        guard let source = image(name)?.cgImage else { return nil }
        let tile = UIImage(cgImage: source, scale: CGFloat(source.width) / points, orientation: .up)
        images[key] = tile
        return tile
    }
}

/// `url(…) x% y% / cover`: fills `size`, lining the picture's point at `position` up with the frame's.
struct CoverImage: View {
    let name: String
    let size: CGSize
    var position = UnitPoint(x: 0.78, y: 0.7)

    var body: some View {
        if let image = ThemeArt.image(name), image.size.width > 0, image.size.height > 0 {
            let scale = max(size.width / image.size.width, size.height / image.size.height)
            let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            Image(uiImage: image)
                .resizable()
                .frame(width: drawn.width, height: drawn.height)
                .offset(x: (size.width - drawn.width) * position.x, y: (size.height - drawn.height) * position.y)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
        }
    }
}
