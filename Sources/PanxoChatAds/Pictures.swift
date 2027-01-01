import Foundation
import ImageIO
import SwiftUI

/// Images of the ads: without cookies, decoded away from the main thread, no larger than they are drawn, and kept only in memory.
final class Pictures: Sendable {
  static let shared = Pictures()
  struct Image: @unchecked Sendable { let cg: CGImage }
  private final class Box { let image: Image; init(_ image: Image) { self.image = image } }
  private struct Kept: @unchecked Sendable { let cache: NSCache<NSURL, Box> = { let c = NSCache<NSURL, Box>(); c.totalCostLimit = 24_000_000; return c }() }
  private let kept = Kept(), session: URLSession
  private static let longest = 1300

  private init() {
    let c = Network.configuration(userAgent: "PanxoChatAds/\(ChatAds.version)", limit: 30)
    session = URLSession(configuration: c, delegate: Network(userAgent: ""), delegateQueue: nil)
  }
  func known(_ url: URL) -> Image? { kept.cache.object(forKey: url as NSURL)?.image }
  /// nil: it cannot be had, or it is not an image.
  func load(_ url: URL) async -> Image? {
    if let image = known(url) { return image }
    guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200,
      let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
      let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Self.longest] as CFDictionary)
    else { return nil }
    let image = Image(cg: cg)
    kept.cache.setObject(Box(image), forKey: url as NSURL, cost: cg.bytesPerRow * cg.height)
    return image
  }
  #if DEBUG
  /// For the tests and the pictures of the README.
  func keep(_ cg: CGImage, for url: URL) { kept.cache.setObject(Box(Image(cg: cg)), forKey: url as NSURL, cost: cg.bytesPerRow * cg.height) }
  #endif
}

/// An image in a place that is there before it loads, so that the chat does not move.
struct Picture: View {
  let url: URL, mode: ContentMode, background: Color, failed: () -> Void
  @State private var image: Pictures.Image?
  init(_ url: URL, mode: ContentMode = .fill, background: Color, failed: @escaping () -> Void = {}) {
    self.url = url; self.mode = mode; self.background = background; self.failed = failed
    _image = State(initialValue: Pictures.shared.known(url))
  }
  var body: some View {
    background.overlay { if let image { Image(decorative: image.cg, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: mode) } }.clipped()
      .task(id: url) {
        guard image == nil else { return }
        let loaded = await Pictures.shared.load(url)
        if Task.isCancelled { return } // the list took it away
        if let loaded { image = loaded } else { failed() }
      }
      .accessibilityHidden(true)
  }
}
