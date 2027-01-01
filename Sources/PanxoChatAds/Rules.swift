import Foundation

/// A pattern of the shared rules. They are written so that every language reads them the same way.
struct Pattern: @unchecked Sendable {
  private let regex: NSRegularExpression
  init(_ pattern: String, anyCase: Bool = false) { regex = try! NSRegularExpression(pattern: pattern, options: anyCase ? .caseInsensitive : []) }
  private static func all(_ s: NSString) -> NSRange { NSRange(location: 0, length: s.length) }
  func found(in s: NSString) -> Bool { regex.firstMatch(in: s as String, range: Self.all(s)) != nil }
  func matches(in s: NSString) -> [NSTextCheckingResult] { regex.matches(in: s as String, range: Self.all(s)) }
  func replacing(in s: NSString, with template: String) -> NSString { regex.stringByReplacingMatches(in: s as String, range: Self.all(s), withTemplate: template) as NSString }
  func parts(of s: NSString) -> [NSString] {
    var parts: [NSString] = [], from = 0
    for m in matches(in: s) { parts.append(s.substring(with: NSRange(location: from, length: m.range.location - from)) as NSString); from = m.range.location + m.range.length }
    return parts + [s.substring(from: from) as NSString]
  }
}

/// Reads a conversation on the phone: sensitive words, ages and personal details. The rules are the ones of the server and of every other SDK.
final class Rules: Sendable {
  enum Screen: String { case close, skip }
  private enum Said { case minor, maybe }
  private struct Step { let pattern: Pattern, by: String }
  private struct Follow { let drop: Pattern?, rules: [(Pattern, Said?)], otherwise: Said? }

  /// Made once, when it is first used. `ChatAds` does that away from the main thread.
  static let shared = Rules()

  private let sensitive: Pattern, stems: [Pattern], phrases: [Substring: [[Substring]]]
  private let spaced: [Step], said: [Step], sentence: Pattern, clause: Pattern, year: Pattern, supposed: Pattern
  private let born: [(Pattern, own: Bool)], frames: [(Pattern, Follow)], personal: [Step]

  init() {
    typealias Object = [String: Any]
    let words = try! JSONSerialization.jsonObject(with: Data(wordsJSON.utf8)) as! Object, ages = words["ages"] as! Object
    func steps(_ list: Any?) -> [Step] { (list as! [Object]).map { Step(pattern: Pattern($0["p"] as! String, anyCase: $0["i"] != nil), by: $0["by"] as! String) } }
    func pattern(_ key: String) -> Pattern { Pattern(ages[key] as! String) }
    func said(_ value: Any) -> Said? { switch value as? String { case "minor": .minor; case "maybe": .maybe; default: nil } }
    sensitive = Pattern(words["sensitive"] as! String)
    stems = (words["stems"] as! [String]).map { Pattern($0) }
    phrases = Dictionary(grouping: (words["phrases"] as! [String]).map { $0.split(separator: " ") }) { $0[0] }
    spaced = steps(ages["spaced"]); self.said = steps(ages["said"]); personal = steps(words["redact"])
    sentence = pattern("sentence"); clause = pattern("clause"); year = pattern("year"); supposed = pattern("supposed")
    born = (ages["born"] as! [Object]).map { (Pattern($0["p"] as! String), own: $0["own"] as! Bool) }
    let follows = (ages["follows"] as! [Object]).map { f in
      Follow(drop: (f["drop"] as? String).map { Pattern($0) }, rules: (f["rules"] as! [[Any]]).map { (Pattern($0[0] as! String), said($0[1])) }, otherwise: said(f["otherwise"]!))
    }
    frames = (ages["frames"] as! [[Any]]).map { (Pattern($0[0] as! String), follows[$0[1] as! Int]) }
  }

  /// The same, away from the main thread.
  static func read(_ text: String, now: Date) async -> Screen? { shared.screen(text, now: now) }

  /// `close`: no more ads in the conversation. `skip`: it may say that the person is under 18, and there is no ad for this request.
  func screen(_ text: String, now: Date = Date()) -> Screen? {
    let folded = fold(text as NSString), inside = folded.substring(with: NSRange(location: 1, length: folded.length - 2))
    let age = self.age(text as NSString, now: now)
    if inside.utf16.count >= 2, sensitive.found(in: folded) || age == .minor || hasPhrase(inside) || stems.contains(where: { $0.found(in: inside as NSString) }) { return .close }
    return age == .maybe ? .skip : nil
  }

  func redact(_ text: String) -> String {
    // The rule for addresses is the slow one, and most texts have none.
    Self.apply(text.utf8.contains(UInt8(ascii: "@")) ? personal : personal.filter { $0.by != "[email]" }, to: text as NSString) as String
  }

  private static func apply(_ steps: [Step], to text: NSString) -> NSString { steps.reduce(text) { $1.pattern.replacing(in: $0, with: $1.by) } }

  /// Lowercase, without accents, and one space for every run of anything else.
  private func fold(_ text: NSString) -> NSString {
    let bare = String(String.UnicodeScalarView((text as String).lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36f).contains($0.value) }))
    return " \((Self.apply(spaced, to: bare as NSString) as String).trimmingCharacters(in: [" "])) " as NSString
  }

  private func hasPhrase(_ inside: String) -> Bool {
    let words = inside.split(separator: " ")
    return words.indices.contains { i in phrases[words[i]]?.contains { words[i...].starts(with: $0) } ?? false }
  }

  private func age(_ text: NSString, now: Date) -> Said? {
    var found: Said?
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
    let thisYear = calendar.component(.year, from: now)
    for part in sentence.parts(of: text) {
      let folded = fold(part)
      guard year.found(in: folded) else { continue }
      for (pattern, own) in born { for m in pattern.matches(in: folded) {
        let turns = thisYear - Int(folded.substring(with: m.range(at: 1)))! // the age of this year's birthday, which may still be to come
        guard (0...18).contains(turns) else { continue }
        if own && turns < 18 { return .minor }
        found = .maybe
      } }
    }
    for part in clause.parts(of: Self.apply(said, to: text)) {
      let folded = fold(part)
      guard folded.length >= 4 else { continue }
      for (pattern, next) in frames { for m in pattern.matches(in: folded) {
        let rest = (folded.substring(from: m.range.location + m.range.length) as String).drop { $0 == " " }
        let says = decide(next, String(rest) as NSString)
        if says == .minor && !supposed.found(in: folded.substring(to: m.range.location + 1) as NSString) { return .minor }
        if says != nil { found = .maybe }
      } }
    }
    return found
  }

  private func decide(_ follow: Follow, _ after: NSString) -> Said? {
    let rest = follow.drop?.replacing(in: after, with: "") ?? after
    return follow.rules.first { $0.0.found(in: rest) }.map(\.1) ?? follow.otherwise
  }
}
