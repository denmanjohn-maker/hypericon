import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Draws a theme's artwork on top of a plain folder and writes the result as a PNG.
enum IconComposer {
    private static func load(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func modified(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// A cached icon is reused only if it is newer than the artwork and folder it was drawn from, so an
    /// updated theme (or a new app version with redrawn artwork) replaces it.
    private static func isFresh(_ destination: URL, sources: [URL]) -> Bool {
        guard let built = modified(destination) else { return false }
        return sources.allSatisfy { source in
            guard let date = modified(source) else { return true }
            return date <= built
        }
    }

    /// Returns `destination` if it was written (or is already up to date), nil on failure. `folderOpacity` (0–100)
    /// is how solid the folder under the artwork is drawn; at 0 only the artwork is drawn.
    static func compose(base: URL?, artwork: URL, to destination: URL, folderOpacity: Int = 100) -> URL? {
        if isFresh(destination, sources: [artwork] + (base.map { [$0] } ?? [])) { return destination }
        guard let art = load(artwork) else { return nil }
        let folder = base.flatMap(load)
        let width = folder?.width ?? art.width
        let height = folder?.height ?? art.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.interpolationQuality = .high
        if let folder, folderOpacity > 0 {
            context.saveGState()
            context.setAlpha(CGFloat(min(100, folderOpacity)) / 100)
            context.draw(folder, in: rect)
            context.restoreGState()
        }
        context.draw(art, in: rect)
        guard let image = context.makeImage() else { return nil }

        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let output = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(output, image, nil)
        return CGImageDestinationFinalize(output) ? destination : nil
    }
}
