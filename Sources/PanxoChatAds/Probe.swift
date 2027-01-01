import SwiftUI
#if canImport(UIKit)
import UIKit
private typealias Native = UIView
#else
import AppKit
private typealias Native = NSView
#endif

/// Looks at how much of the ad is in view, five times a second while it is in a window.
/// It counts what clips it, the edges of the window, the keyboard, and a screen that is presented over it. It cannot see a view of the app that is drawn on top of it in the same screen.
struct Probe {
  let look: @MainActor (_ share: Double, _ active: Bool) -> Void
  @MainActor fileprivate func make() -> ProbeView { let view = ProbeView(); view.look = look; return view }
}

#if canImport(UIKit)
/// Where the keyboard is. It is followed from the moment that `ChatAds` is made, because an ad often comes when the keyboard is already open, and the phone only says where it is when it moves.
@MainActor final class Keyboard: NSObject {
  static let shared = Keyboard()
  private(set) var frame = CGRect.null
  private override init() {
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(moved), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
  }
  @objc private func moved(_ note: Notification) { frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .null }
}
#endif

private final class ProbeView: Native {
  var look: (@MainActor (Double, Bool) -> Void)?
  private var timer: Timer?
  private func watch(_ on: Bool) {
    timer?.invalidate(); timer = nil
    guard on else { return }
    let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if let self { self.look?(self.share, self.active) } } }
    RunLoop.main.add(timer, forMode: .common) // also while the person scrolls
    self.timer = timer
  }

  #if canImport(UIKit)
  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false; isAccessibilityElement = false
  }
  required init?(coder: NSCoder) { nil }
  override func didMoveToWindow() { super.didMoveToWindow(); watch(window != nil) }
  private var active: Bool { window?.windowScene?.activationState == .foregroundActive }
  private var share: Double {
    guard let window, bounds.width > 0, bounds.height > 0 else { return 0 }
    var seen = convert(bounds, to: window).intersection(window.bounds), view: UIView? = self
    while let v = view, v !== window {
      if v.isHidden || v.alpha < 0.05 { return 0 }
      if v.clipsToBounds || v is UIScrollView { seen = seen.intersection(v.convert(v.bounds, to: window)) }
      view = v.superview
    }
    var top = window.rootViewController
    while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
    if let top, top !== window.rootViewController, let over = top.viewIfLoaded, !isDescendant(of: over) { return 0 }
    let keyboard = Keyboard.shared.frame
    let covered = keyboard.isNull ? .null : seen.intersection(window.convert(keyboard, from: window.screen.coordinateSpace))
    guard !seen.isNull else { return 0 }
    return Double((seen.width * seen.height - (covered.isNull ? 0 : covered.width * covered.height)) / (bounds.width * bounds.height))
  }
  #else
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); watch(window != nil) }
  private var active: Bool { window?.isVisible == true }
  private var share: Double { bounds.width > 0 && bounds.height > 0 ? Double(visibleRect.width * visibleRect.height / (bounds.width * bounds.height)) : 0 }
  #endif
}

#if canImport(UIKit)
extension Probe: UIViewRepresentable {
  func makeUIView(context: Context) -> UIView { make() }
  func updateUIView(_ view: UIView, context: Context) { (view as? ProbeView)?.look = look }
  static func dismantleUIView(_ view: UIView, coordinator: ()) { (view as? ProbeView)?.look = nil }
}
@MainActor func announce(_ text: String) { UIAccessibility.post(notification: .announcement, argument: text) }
#else
extension Probe: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView { make() }
  func updateNSView(_ view: NSView, context: Context) { (view as? ProbeView)?.look = look }
  static func dismantleNSView(_ view: NSView, coordinator: ()) { (view as? ProbeView)?.look = nil }
}
@MainActor func announce(_ text: String) {}
#endif
