import Foundation

extension ChatAds {
  /// The person's choices. By default they are read from where a consent tool keeps them on the phone, under the names that the IAB gives them.
  /// The SDK never asks for consent and never writes these values.
  public struct Consent: Sendable {
    public var gdprApplies: Bool?, tcf: String?, gpp: String?, gppSections: [Int], usPrivacy: String?
    /// A consent tool is there and the person has not answered yet. Nothing is sent until they do.
    public var undecided: Bool
    public init(gdprApplies: Bool? = nil, tcf: String? = nil, gpp: String? = nil, gppSections: [Int] = [], usPrivacy: String? = nil, undecided: Bool = false) {
      self.gdprApplies = gdprApplies; self.tcf = tcf; self.gpp = gpp; self.gppSections = gppSections; self.usPrivacy = usPrivacy; self.undecided = undecided
    }

    static let keys = ["IABTCF_CmpSdkID", "IABTCF_gdprApplies", "IABTCF_TCString", "IABGPP_HDR_GppString", "IABGPP_GppSID", "IABUSPrivacy_String"]
    init(stored: [String: Any]) {
      func text(_ key: String) -> String? { (stored[key] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
      // A tool may keep the number as a text.
      func number(_ key: String) -> Int? { text(key).map { Int($0) } ?? (stored[key] as? NSNumber)?.intValue }
      let applies = number("IABTCF_gdprApplies")
      self.init(gdprApplies: applies == 1 ? true : applies == 0 ? false : nil, tcf: text("IABTCF_TCString"), gpp: text("IABGPP_HDR_GppString"),
        gppSections: (text("IABGPP_GppSID") ?? "").split { "_,".contains($0) }.compactMap { Int($0) }, usPrivacy: text("IABUSPrivacy_String"), undecided: (number("IABTCF_CmpSdkID") ?? 0) != 0)
    }

    /// nil: not known, and nothing is sent.
    struct Reading { let signals: [String: Any], personal: Bool; var gdpr: Bool { signals["gdpr"] as? Bool == true } }
    /// `limited`: the person does not allow tracking, or the app cannot tell.
    /// The sections of a GPP text are not read on the phone. With one of the United States an opt-out cannot be ruled out here, so no id is kept:
    /// the server reads the text, and the ad goes by the conversation alone.
    func reading(limited: Bool) -> Reading? {
      if gdprApplies == nil && (undecided || tcf != nil) { return nil }
      let sections = gppSections.filter { $0 > 0 }.reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }, europe = 2, firstOfTheUS = 6
      var signals: [String: Any] = [:]
      if let gdprApplies { signals["gdpr"] = gdprApplies } else if sections.contains(europe) { signals["gdpr"] = true }
      signals["tcf"] = tcf; signals["gpp"] = gpp
      if gpp != nil || !sections.isEmpty { signals["gpp_sid"] = sections }
      let objects = usPrivacy.map { $0.range(of: "^1[YNyn-][Nn-][YNyn-]$", options: .regularExpression) == nil } ?? false
      if limited || objects { signals["limit_ad_tracking"] = true }
      let free = signals["gdpr"] as? Bool != true && signals["limit_ad_tracking"] == nil
      return Reading(signals: signals, personal: free && !(gpp != nil && sections.isEmpty) && !sections.contains { $0 >= firstOfTheUS })
    }
  }
}

/// What an app says about the phone in each request: its kind and version, and not its model.
func userAgent(version: String, tablet: Bool, sdk: String = ChatAds.version) -> String {
  "Mozilla/5.0 (\(tablet ? "iPad; CPU OS" : "iPhone; CPU iPhone OS") \(version.replacingOccurrences(of: ".", with: "_")) like Mac OS X) PanxoChatAds/\(sdk)\(tablet ? "" : " Mobile")"
}

/// When it makes a view: half of the ad for one second without a break.
struct ViewClock {
  private var since: Double?, last = 0.0, done = false
  /// True once: this look completes the view. `at`, in milliseconds. Two looks that are far apart do not join, because nobody can say that it stayed in view between them.
  mutating func look(at: Double, share: Double, active: Bool) -> Bool {
    guard !done else { return false }
    guard active, share >= 0.5 else { since = nil; return false }
    if since == nil || at - last > 500 { since = at }
    last = at; done = at - since! >= 1000
    return done
  }
}
