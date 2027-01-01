import AppKit
import CoreImage
import ImageIO

// Decode once on the URLSession worker queue. Keep full-resolution images
// and the Gaussian filter out of the SwiftUI progress update path.
struct Artwork {
  let image: NSImage
  let backdrop: NSImage?

  private static let context = CIContext(options: [.cacheIntermediates: false])

  init?(data: Data) {
    guard data.count < 12_000_000,
      let source = CGImageSourceCreateWithData(data as CFData, nil)
    else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: Int(Mini.coverSide * 2),
    ]
    guard let cover = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    image = NSImage(cgImage: cover, size: .zero)
    let input = CIImage(cgImage: cover)
    let scale = 96 / min(input.extent.width, input.extent.height)
    let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let rect = CGRect(x: small.extent.midX - 48, y: small.extent.midY - 48, width: 96, height: 96)
    let blur = small.clampedToExtent().applyingGaussianBlur(sigma: 46 * 96 / Mini.side)
    backdrop = Self.context.createCGImage(blur, from: rect).map {
      NSImage(cgImage: $0, size: .zero)
    }
  }
}
