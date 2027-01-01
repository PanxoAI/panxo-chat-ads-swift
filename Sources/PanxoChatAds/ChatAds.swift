import Foundation
import SwiftUI
import os

/// Orbit by Panxo: native ads in AI chats. Make one for the whole app and keep it.
@MainActor public final class ChatAds: ObservableObject {
  nonisolated public static let version = "0.1.0"
  nonisolated public static let defaultEndpoint = URL(string: "https://api.panxo.ai/v1/chat-ads")!

  public let appId: String
  /// The person is known to be 18 or over. Without it there are no ads.
  public var adult: Bool
  public var contextLevel = ContextLevel.messages
  public var redact = Redact.on
  public var relevance = Relevance.standard
  public var surface = Surface.assistant
  /// Limits how often one person sees the same campaign, with a random id kept in your app.
  public var limitPerPerson = true
  /// Asked before every request. Answer with your app's App Tracking Transparency status, such as `{ ATTrackingManager.trackingAuthorizationStatus == .authorized }`.
  /// The SDK never asks the person and never reads the advertising id. While it is false, there is no id of any kind.
  public var trackingAllowed: @MainActor () -> Bool = { false }
  /// Give the person's choices yourself, when your consent tool does not keep them in `UserDefaults`.
  public var consent: (@MainActor () -> Consent)?
  /// Without it the ad takes whichever its images allow.
  public var layout: Layout?
  public var theme = Theme()

  let platform: Platform?, endpoint: URL
  private let key: String
  private var conversations: [String: Conversation] = [:]
  /// The conversation of each ad, by the ad's id, until it expires, because later it is not drawn. An app stays open for hours, so nothing here may grow with every request.
  private var owners: [String: (conversation: Conversation, until: Date)] = [:]
  /// What was drawn, so that an ad that leaves the screen and comes back is the same one, and is reported once.
  private var drawn: [String: Slot] = [:]

  /// - Parameters:
  ///   - publishableKey: `pk_test_…` or `pk_live_…`. Never put a secret key in an app.
  ///   - adult: The person is known to be 18 or over.
  ///   - appId: The id registered with Panxo: the App Store number or the bundle id. By default, the bundle id.
  public convenience init(publishableKey: String, adult: Bool, appId: String? = nil, endpoint: URL = ChatAds.defaultEndpoint) {
    self.init(publishableKey: publishableKey, adult: adult, appId: appId ?? Bundle.main.bundleIdentifier ?? "", endpoint: endpoint, platform: .phone)
  }
  init(publishableKey: String, adult: Bool, appId: String, endpoint: URL, platform: Platform?) {
    let valid = Self.isPublishable(publishableKey)
    assert(valid, "ChatAds needs a publishable key (pk_test_… or pk_live_…). Never put a secret key in an app.")
    if !valid { Self.log.error("There are no ads: the key is not a publishable one.") }
    key = publishableKey; self.adult = adult; self.appId = appId; self.endpoint = endpoint; self.platform = valid ? platform : nil
    Task.detached(priority: .utility) { _ = Rules.shared } // ready before the first message
    #if canImport(UIKit)
    _ = Keyboard.shared
    #endif
  }
  nonisolated static func isPublishable(_ key: String) -> Bool { key.hasPrefix("pk_test_") || key.hasPrefix("pk_live_") }
  nonisolated static let log = Logger(subsystem: "ai.panxo.chat-ads", category: "ads")

  /// The same conversation for the same id, in the language given last, such as `en` or `es-MX`.
  public func conversation(id: String, language: String) -> Conversation {
    if let known = conversations[id] { if !language.isEmpty { known.language = language }; return known }
    let new = Conversation(id: id, language: language, ads: self)
    conversations[id] = new
    return new
  }

  func choices() -> Consent.Reading? { platform.flatMap { (consent?() ?? Consent(stored: $0.stored())).reading(limited: !trackingAllowed()) } }
  func request(_ body: [String: Any], of conversation: Conversation, personal: Bool) async throws -> Platform.Answer {
    guard let platform else { throw URLError(.unsupportedURL) }
    var user: [String: Any] = ["adult": true]
    user["id"] = platform.person(personal && limitPerPerson)
    let whole = body.merging(["key": key, "user": user, "surface": ["type": "app", "kind": surface.rawValue, "bundle": appId], "device": platform.device, "relevance": relevance.rawValue]) { $1 }
    return try await platform.post(endpoint.appendingPathComponent("request"), whole)
  }
  func close(_ id: String, reason: String) async throws -> Int {
    guard let platform else { return 400 }
    return try await platform.post(endpoint.appendingPathComponent("close"), ["key": key, "conversation": ["id": id], "reason": reason]).status
  }

  /// The words of everything that the app adds are read away from the main thread, one text after another.
  private var reading: Task<Void, Never>?, unread = 0
  func read(_ text: String, then: @escaping @MainActor (Rules.Screen?) -> Void) {
    let before = reading, now = now
    unread += 1
    reading = Task { await before?.value; then(await Rules.read(text, now: now)); unread -= 1 }
  }
  /// All that was added is read, also what is added meanwhile.
  func settled() async { while unread > 0 { await reading?.value } }

  var now: Date { platform?.now() ?? Date() }
  func own(_ ad: ChatAd, _ conversation: Conversation) {
    owners = owners.filter { $0.value.until > now }
    owners[ad.id] = (conversation, ad.expires)
  }
  func owner(of ad: ChatAd) -> Conversation? { owners[ad.id]?.conversation }

  /// The place where an ad is drawn. nil: it expired, it lacks something, or its conversation was closed to ads meanwhile.
  func draw(_ ad: ChatAd, in place: Slot? = nil) -> Slot? {
    if let known = drawn[ad.id] {
      if place == nil || place === known { return known }
      return nil // two answers that asked at once were given one ad: it is drawn once
    }
    guard ad.canBeDrawn(at: now), owner(of: ad)?.isClosed != true else { return nil }
    let slot = place ?? Slot(ads: self)
    // A message that is being read now may close the conversation: the ad waits for it.
    if unread > 0, owner(of: ad) != nil { Task { await settled(); _ = draw(ad, in: slot) }; return slot }
    slot.take(ad, of: owner(of: ad))
    drawn[ad.id] = slot
    return slot
  }
  /// Its ads leave the screen without a report: nobody hid them.
  func takeAway(from conversation: Conversation) { for (id, slot) in drawn where slot.conversation === conversation { drawn[id] = nil; slot.leave() } }
  /// One that is sensitive, or where the person hid an ad, is remembered while the app is open. The app may have closed it before, and opened it again.
  func keep(_ conversation: Conversation) {
    guard let other = conversations[conversation.id] else { conversations[conversation.id] = conversation; return }
    if other !== conversation { if conversation.isSensitive { other.shut() } else { other.stop() } }
  }
  /// The app closed it. What is on the screen stays there, and the rest is forgotten.
  func forget(_ conversation: Conversation) {
    if !conversation.isSensitive, !conversation.isHidden, conversations[conversation.id] === conversation { conversations[conversation.id] = nil }
    for (id, slot) in drawn where slot.conversation === conversation && !slot.isOnScreen { drawn[id] = nil }
  }
  func left(_ slot: Slot) { if slot.conversation?.isForgotten == true, let id = slot.ad?.id, drawn[id] === slot { drawn[id] = nil } }
}

extension ChatAds {
  /// The look that your app gives to the ad. The label and the advertiser's name are always there.
  public struct Theme {
    public enum Mode: Sendable { case auto, light, dark }
    public var mode: Mode, font: String?, radius: CGFloat, background: Color?, text: Color?
    /// - Parameter font: The name of a font of your app. By default, the system's.
    public init(mode: Mode = .auto, font: String? = nil, radius: CGFloat = 20, background: Color? = nil, text: Color? = nil) {
      self.mode = mode; self.font = font; self.radius = radius; self.background = background; self.text = text
    }
  }
}
