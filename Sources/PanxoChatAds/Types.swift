import Foundation

/// The names that an app may use for something of its own are inside `ChatAds`.
extension ChatAds {
  public enum Role: String, Sendable { case user, assistant }
  /// What leaves the phone: the last messages, a summary that you write, or only signals.
  public enum ContextLevel: Sendable { case messages, summary, signals }
  public enum Relevance: String, Sendable { case standard, strict }
  /// Where the chat is. It must match the one registered for the key.
  public enum Surface: String, Sendable { case assistant, search, publisherChat = "publisher_chat", tool }
  /// How a card is drawn: a square image beside the text, a wide image above it, or no image.
  public enum Layout: Sendable { case compact, large, logo }
  /// Personal details that are removed before anything is sent. `.also` runs your own function after ours; when it fails there is no ad.
  public enum Redact: Sendable { case on, off, also(@Sendable (String) throws -> String) }

  /// What to send in place of the messages with `contextLevel = .signals`.
  public struct Signals: Sendable {
    public var keywords: [String], intent: String?, task: String?, category: String?, taxonomy: String?
    public init(keywords: [String], intent: String? = nil, task: String? = nil, category: String? = nil, taxonomy: String? = nil) {
      self.keywords = keywords; self.intent = intent; self.task = task; self.category = category; self.taxonomy = taxonomy
    }
  }

  /// Why there is no ad.
  public struct NoAdReason: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let noRelevantCampaign = Self(rawValue: "no_relevant_campaign"), contextNotEligible = Self(rawValue: "context_not_eligible"), pacing = Self(rawValue: "pacing"), consent = Self(rawValue: "consent"),
      audience = Self(rawValue: "audience"), blocked = Self(rawValue: "blocked"), traffic = Self(rawValue: "traffic")
    /// The request could not be made or answered.
    public static let unavailable = Self(rawValue: "unavailable")
  }

  public struct Answer: Sendable {
    public let ad: ChatAd?, reason: NoAdReason?
    /// With `.pacing`, the question of the person from which an ad is possible.
    public let nextTurn: Int?
    init(_ reason: NoAdReason, nextTurn: Int? = nil) { ad = nil; self.reason = reason; self.nextTurn = nextTurn }
    init(ad: ChatAd, nextTurn: Int?) { self.ad = ad; reason = nil; self.nextTurn = nextTurn }
  }
}

/// An ad, as the API gives it. Decode it yourself when your server asks for the ads, and draw it with `ChatAdView(ad, with: ads)`.
public struct ChatAd: Codable, Hashable, Identifiable, Sendable {
  public enum Format: String, Sendable, Codable { case card, carousel }
  public struct Advertiser: Codable, Hashable, Sendable {
    public let name: String, domain: String?, logoURL: String?
    enum CodingKeys: String, CodingKey { case name, domain, logoURL = "logo_url" }
  }
  public struct Picture: Codable, Hashable, Sendable { public let url: String, w: Double?, h: Double? }
  public struct Product: Codable, Hashable, Sendable {
    public let title: String, price: String?, compareAtPrice: String?, image: Picture?, clickURL: String
    enum CodingKeys: String, CodingKey { case title, price, compareAtPrice = "compare_at_price", image, clickURL = "click_url" }
  }
  public struct Assets: Codable, Hashable, Sendable {
    public let title: String, description: String?, cta: String?, image: Picture?, wideImage: Picture?, products: [Product]?
    enum CodingKeys: String, CodingKey { case title, description, cta, image, wideImage = "image_wide", products }
  }
  public struct Trackers: Codable, Hashable, Sendable { public let rendered: [String], viewable: [String] }
  public let id: String, format: Format, label: String, advertiser: Advertiser, assets: Assets
  public let clickURL: String, whyURL: String?, feedbackURL: String?, trackers: Trackers?, expiresAt: String
  enum CodingKeys: String, CodingKey { case id, format, label, advertiser, assets, clickURL = "click_url", whyURL = "why_url", feedbackURL = "feedback_url", trackers, expiresAt = "expires_at" }

  var expires: Date {
    let format = ISO8601DateFormatter(); format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return format.date(from: expiresAt) ?? ISO8601DateFormatter().date(from: expiresAt) ?? .distantPast
  }
  /// An ad that expired, or without its label, its advertiser, its title or a safe address, is not drawn.
  func canBeDrawn(at now: Date) -> Bool { !label.isEmpty && !advertiser.name.isEmpty && !assets.title.isEmpty && safeURL(clickURL) != nil && expires > now }
}

/// Only `https` addresses are opened or loaded.
func safeURL(_ text: String?) -> URL? { text.flatMap(URL.init(string:)).flatMap { $0.scheme?.lowercased() == "https" && $0.host?.isEmpty == false ? $0 : nil } }
