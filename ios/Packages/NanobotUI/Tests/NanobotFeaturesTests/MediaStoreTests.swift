import NanobotDesign
import NanobotModel
import Testing
import UIKit
@testable import NanobotFeatures

@MainActor
@Suite struct MediaStoreTests {
    private let gateway = FakeGateway()

    private func png(_ width: CGFloat, _ height: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func attachment(_ name: String, source: String? = "/api/media/s/a") -> MediaAttachment {
        MediaAttachment(kind: .image, name: name, source: source)
    }

    @Test func keepsASmallerCopyForTheTranscript() async throws {
        gateway.files = ["/api/media/s/a": png(3_000, 1_500)]
        let store = MediaStore(gateway: gateway)
        #expect(store.thumbnail(attachment("a.png")) == nil)
        let image = try await store.loadThumbnail(attachment("a.png"))
        #expect(image.size == CGSize(width: 1_200, height: 600))
        #expect(store.thumbnail(attachment("a.png")) === image)
        _ = try await store.loadThumbnail(attachment("a.png"))
        #expect(gateway.mediaReads == ["/api/media/s/a"], "the second look costs no request")
        #expect(try await store.loadPicture(attachment("a.png")).image.size == CGSize(width: 3_000, height: 1_500))
    }

    @Test func tellsAFileItCantDrawFromOneThatIsGone() async {
        gateway.files = ["/api/media/s/a": Data("not a picture".utf8)]
        let store = MediaStore(gateway: gateway)
        await #expect(throws: MediaError.notAnImage) { try await store.loadThumbnail(attachment("a.png")) }
        await #expect(throws: MediaError.unavailable) { try await store.loadThumbnail(attachment("a.png", source: nil)) }
        await #expect(throws: GatewayError.http(404)) { try await store.loadThumbnail(attachment("a.png", source: "/api/media/s/b")) }
    }

    /// Left half red, right half clear; the script and the outside image must do nothing.
    @Test func drawsAnSVGWithItsClearParts() async throws {
        gateway.files = ["/api/media/s/a": Data("""
            <?xml version="1.0"?>
            <svg xmlns="http://www.w3.org/2000/svg" width="200" height="100">
              <script>document.documentElement.remove()</script>
              <rect width="100" height="100" fill="#ff0000"/>
              <image href="https://example.invalid/a.png" x="100" width="100" height="100"/>
            </svg>
            """.utf8)]
        let image = try await MediaStore(gateway: gateway).loadThumbnail(attachment("a.svg"))
        #expect(abs(image.size.width / image.size.height - 2) < 0.02)
        #expect(image.size.width > 1_000, "sharp at the transcript's size")
        let red = try pixel(of: image, x: 0.25, y: 0.5)
        #expect(red[0] > 200 && red[1] < 60 && red[3] == 255, "\(red)")
        #expect(try pixel(of: image, x: 0.75, y: 0.5)[3] == 0, "clear stays clear")
    }

    private func pixel(of image: UIImage, x: CGFloat, y: CGFloat) throws -> [UInt8] {
        let source = try #require(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let size = CGSize(width: source.width, height: source.height)
        context.draw(source, in: CGRect(x: -size.width * x, y: -size.height * (1 - y), width: size.width, height: size.height))
        return bytes
    }

    @Test func sharesACopyUnderItsOwnNameUntilSignOut() async throws {
        gateway.files = ["/api/media/s/a": png(4, 4)]
        let store = MediaStore(gateway: gateway)
        let file = try await store.file(attachment("Evening ridge"))
        #expect(file.lastPathComponent == "Evening ridge.png", "other apps go by the extension")
        #expect(try Data(contentsOf: file) == gateway.files["/api/media/s/a"])
        #expect(try await store.file(attachment("Evening ridge")) == file)
        store.clear()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try await store.file(attachment("Evening ridge")) != file)
    }

    @Test func aNameFromTheWireCannotLeaveTheFolder() {
        for (name, expected) in [("../../etc/passwd", "passwd"), ("..", "attachment"), ("", "attachment"), ("/", "attachment"),
                                 ("notes.md", "notes.md")] {
            #expect(MediaStore.fileName(name, data: Data()) == expected, "\(name)")
        }
    }

    @Test func saysWhichFileCouldNotBeOpened() async {
        var toasts: [String] = []
        let store = MediaStore(gateway: gateway) { toasts.append($0.text) }
        #expect(await store.fileToOpen(attachment("brief.pdf")) == nil)
        #expect(toasts.first?.hasPrefix("Couldn't open brief.pdf.") == true)
    }

    @Test func signingOutRemovesFiles() async throws {
        gateway.files = ["/api/media/s/a": png(4, 4)]
        let workspace = Workspace(gateway: gateway)
        let file = try await workspace.media.file(attachment("a.png"))
        workspace.close()
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
