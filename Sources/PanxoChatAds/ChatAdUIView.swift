#if canImport(UIKit)
import Combine
import SwiftUI
import UIKit

/// The same ad for a chat made with UIKit. It sizes itself with Auto Layout. While there is no ad it is hidden and its height is zero, so a stack view closes the gap.
/// On iOS 15, put a `ChatAdView` in a hosting controller of your own.
@available(iOS 16, *)
public final class ChatAdUIView: UIView {
  /// The height changed: an ad came, or it went away. In a table or a collection view, lay out the cell again.
  public var onResize: (() -> Void)?
  private let host: UIHostingController<ChatAdView>
  private var watching: AnyCancellable?

  public init(_ conversation: ChatAds.Conversation, after answer: String, placement: String, formats: [ChatAd.Format] = [.card], titleMax: Int? = nil) {
    host = UIHostingController(rootView: ChatAdView(conversation, after: answer, placement: placement, formats: formats, titleMax: titleMax))
    super.init(frame: .zero)
    start(conversation.slot(after: answer, placement: placement, formats: formats, titleMax: titleMax, onResult: nil))
  }
  /// nil: the ad cannot be drawn any more.
  public init?(_ ad: ChatAd, with ads: ChatAds) {
    guard let slot = ads.draw(ad) else { return nil }
    host = UIHostingController(rootView: ChatAdView(ad, with: ads))
    super.init(frame: .zero)
    start(slot)
  }
  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  private func start(_ slot: Slot) {
    host.sizingOptions = .intrinsicContentSize
    if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
    host.view.backgroundColor = .clear; host.view.translatesAutoresizingMaskIntoConstraints = false
    addSubview(host.view)
    let bottom = host.view.bottomAnchor.constraint(equalTo: bottomAnchor); bottom.priority = .required - 1 // a cell may be taller for a moment
    NSLayoutConstraint.activate([host.view.topAnchor.constraint(equalTo: topAnchor), host.view.leadingAnchor.constraint(equalTo: leadingAnchor), host.view.trailingAnchor.constraint(equalTo: trailingAnchor), bottom])
    isHidden = slot.ad == nil
    watching = slot.$ad.map { $0 == nil }.combineLatest(slot.$hidden).dropFirst().receive(on: DispatchQueue.main).sink { [weak self] empty, _ in
      self?.isHidden = empty; self?.invalidateIntrinsicContentSize(); self?.onResize?()
    }
  }
  public override func didMoveToWindow() {
    super.didMoveToWindow()
    guard window != nil else { host.willMove(toParent: nil); host.removeFromParent(); return }
    var next: UIResponder? = superview
    while let r = next, !(r is UIViewController) { next = r.next }
    if let parent = next as? UIViewController, host.parent !== parent { parent.addChild(host); host.didMove(toParent: parent) }
  }
}
#endif
