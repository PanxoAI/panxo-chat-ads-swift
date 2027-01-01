import Foundation

/// The place of one ad in the chat: what is there now, and what was told about it.
@MainActor final class Slot: ObservableObject {
  @Published private(set) var ad: ChatAd?
  /// The person hid it, and is asked why.
  @Published private(set) var hidden = false
  private(set) weak var conversation: ChatAds.Conversation?
  /// The view that draws it. Another view of the same ad is empty while this one is there, because an ad is in one place.
  private weak var view: AnyObject?
  var isOnScreen: Bool { view != nil }
  private weak var ads: ChatAds?
  private var reported = false, clock = ViewClock()

  init(ads: ChatAds?) { self.ads = ads }
  func take(_ ad: ChatAd, of conversation: ChatAds.Conversation?) { self.ad = ad; self.conversation = conversation }
  func leave() { ad = nil }

  func isFree(for view: AnyObject) -> Bool { self.view == nil || self.view === view }
  func appeared(in view: AnyObject) {
    guard isFree(for: view) else { return objectWillChange.send() } // two came at once: this one goes
    if self.view == nil { objectWillChange.send(); self.view = view }
    guard let ad, !reported else { return }
    reported = true
    ad.trackers?.rendered.forEach { tell($0) }
  }
  func disappeared(from view: AnyObject) {
    guard self.view === view else { return }
    objectWillChange.send(); self.view = nil; ads?.left(self)
    _ = clock.look(at: 0, share: 0, active: false) // the second in view starts again when it comes back
  }
  /// How much of it is in view now. `active`: the app is in front of the person.
  func look(share: Double, active: Bool) {
    guard let ad, !hidden, clock.look(at: ads?.platform?.uptime() ?? 0, share: share, active: active) else { return }
    ad.trackers?.viewable.forEach { tell($0) }
  }
  func hide() { guard !hidden else { return }; hidden = true; feedback("hide"); conversation?.hide() }
  func feedback(_ reason: String) {
    guard let url = safeURL(ad?.feedbackURL), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
    parts.queryItems = (parts.queryItems ?? []) + [URLQueryItem(name: "reason", value: reason)]
    tell(parts.string, "POST")
  }
  private func tell(_ address: String?, _ method: String = "GET") { if let url = safeURL(address) { ads?.platform?.tell(url, method) } }
}
