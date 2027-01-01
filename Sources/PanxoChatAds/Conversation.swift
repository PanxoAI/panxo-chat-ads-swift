import Foundation

extension ChatAds {
  /// One chat. Add every message once, in its final form, and ask for an ad after an answer.
  @MainActor public final class Conversation {
    public let id: String
    public internal(set) var language: String
    private(set) weak var ads: ChatAds?

    private static let messages = 8, messageLength = 1000, summaryLength = 500, keywords = 20, keywordLength = 80, signalLength = 120
    /// Waits between the attempts to tell the server that a conversation is closed.
    private static let retries: [TimeInterval] = [1, 5, 30, 120]

    private var messages: [(role: Role, text: String, unclear: Bool)] = [], turn = 0, summary = "", signals: Signals?
    /// The summary or the signals may say an age.
    private var unclear = false
    private(set) var isSensitive = false
    /// No more ads: the person hid one, or the app closed it.
    private var isOver = false
    private(set) var isHidden = false
    private(set) var isForgotten = false
    private var nextTurn = 0, running: Task<Answer, Never>?
    private enum Ending: String { case hidden, sensitive }
    private var told: Ending?, wanted: Ending?, calling = false, again: Task<Void, Never>?
    private var slots: [String: Slot] = [:]

    init(id: String, language: String, ads: ChatAds) { self.id = id; self.language = language; self.ads = ads }

    /// Its words are read here, on the phone and away from the main thread: a sensitive one closes the conversation to ads, and only its id is sent.
    public func add(_ role: Role, _ text: String) {
      guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
      if role == .user { turn += 1 }
      read(text) { $0.messages = ($0.messages + [(role, text, $1)]).suffix(Self.messages) }
    }
    /// With `contextLevel = .summary`, what to send in place of the messages.
    public func setSummary(_ text: String) { read(text) { $0.summary = text; $0.unclear = $1 } }
    /// With `contextLevel = .signals`, what to send in place of the messages.
    public func setSignals(_ signals: Signals) {
      let text = (signals.keywords + [signals.intent, signals.task, signals.category].compactMap { $0 }).filter { !$0.isEmpty }.joined(separator: "\n")
      read(text) { $0.signals = signals; $0.unclear = $1 }
    }
    /// Your app knows that this conversation is sensitive. Panxo is told at once, without any text, and shows no ads in it for 30 days after its last request. It cannot be undone.
    /// Call it again when a person opens the conversation again: if Panxo was not told the first time, it is told now.
    public func markSensitive() { shut(); tell(.sensitive) }
    /// Forgets the messages.
    public func close() { forget(); isOver = true; isForgotten = true; slots = [:]; ads?.forget(self) }

    /// Asks for an ad. It never fails: without one it says why. Two calls at the same time are one request.
    /// - Parameter titleMax: The title space of your slot, 30 to 50 characters. 50 by default.
    public func request(placement: String, formats: [ChatAd.Format] = [.card], titleMax: Int? = nil) async -> Answer {
      if let running { return await running.value }
      let asking = Task { await ask(placement, formats, titleMax) }
      let task = Task { let result = await Self.inTime(asking); running = nil; return result }
      running = task
      return await task.value
    }

    /// The longest that an ad is waited for, whole: the words are read and cleaned in it too.
    private static let limit: UInt64 = 4_000_000_000
    private static func inTime(_ asking: Task<Answer, Never>) async -> Answer {
      await withCheckedContinuation { next in
        let first = First(next)
        let clock = Task { try? await Task.sleep(nanoseconds: limit); asking.cancel(); first.give(.init(.unavailable)) }
        Task { first.give(await asking.value); clock.cancel() }
      }
    }
    /// The first answer counts.
    @MainActor private final class First {
      private var next: CheckedContinuation<Answer, Never>?
      init(_ next: CheckedContinuation<Answer, Never>) { self.next = next }
      func give(_ answer: Answer) { next?.resume(returning: answer); next = nil }
    }

    /// The place under an answer. It asks once for each answer, also when the list takes its view away and brings it back.
    func slot(after answer: String, placement: String, formats: [ChatAd.Format], titleMax: Int?, onResult: (@MainActor (Answer) -> Void)?) -> Slot {
      if let known = slots[answer] { return known }
      let slot = Slot(ads: ads)
      slots[answer] = slot
      Task {
        let result = await request(placement: placement, formats: formats, titleMax: titleMax)
        if let ad = result.ad { _ = ads?.draw(ad, in: slot) }
        onResult?(result)
      }
      return slot
    }

    /// Why this conversation gets no ad, whatever is asked.
    private var ended: NoAdReason? { isSensitive ? .contextNotEligible : ads?.adult != true ? .audience : isOver ? .pacing : nil }
    /// The same, or a text that may say an age. The app can close the conversation or add a message at any moment, so this is asked again after every wait and before drawing.
    private var refused: NoAdReason? { ended ?? (messages.contains { $0.unclear } || (ads?.contextLevel != .messages && unclear) ? .contextNotEligible : nil) }
    var isClosed: Bool { refused != nil }

    private func ask(_ placement: String, _ formats: [ChatAd.Format], _ titleMax: Int?) async -> Answer {
      guard let ads else { ChatAds.log.error("There are no ads: ChatAds was released. Keep it for as long as the app is open."); return .init(.unavailable) }
      await ads.settled()
      if let ended { return .init(ended) }
      // The server decides the pace; this only saves a request whose answer is already known.
      let first = max(2, nextTurn)
      if turn < first { return .init(.pacing, nextTurn: first) }
      if let refused { return .init(refused) }
      let turn = turn // of these messages: the app may add another one while they are cleaned
      guard let (content, cut) = try? await context(ads) else { return .init(.unavailable) }
      guard let content else { return .init(.contextNotEligible) }
      await ads.settled() // what was added meanwhile may close the conversation
      if let refused { return .init(refused) }
      if Task.isCancelled { return .init(.unavailable) } // nobody waits for it any more: nothing leaves now
      // Consent first: without a clear answer, or under the GDPR in this version, no text leaves the phone.
      guard let consent = ads.choices() else { return .init(ads.platform == nil ? .unavailable : .consent) }
      if consent.gdpr { _ = ads.platform?.person(false); return .init(.consent) } // an id from before does not stay either
      var conversation = content.merging(["id": id, "turn": turn, "language": language]) { $1 }, place: [String: Any] = ["id": placement, "formats": formats.map(\.rawValue)]
      if cut { conversation["cut"] = "screened" }
      place["title_max"] = titleMax
      struct Body: Decodable { let ad: ChatAd?, reason: String?, next_turn: Int?, closed: Bool? }
      guard let answer = try? await ads.request(["conversation": conversation, "placement": place, "privacy": consent.signals], of: self, personal: consent.personal),
        (200..<300).contains(answer.status), let body = try? JSONDecoder().decode(Body.self, from: answer.body) else { return .init(.unavailable) }
      if let next = body.next_turn { nextTurn = next }
      // Only when the server says that it stays closed: the same reason without it is about this request alone.
      if body.closed == true { shut() }
      // An ad that comes too late is not given. Nobody has to be told: it is billed only when it is seen, and its budget is free again in minutes.
      if let refused { return .init(refused) }
      guard let ad = body.ad else { return .init(body.reason.map(NoAdReason.init) ?? .unavailable, nextTurn: body.next_turn) }
      ads.own(ad, self)
      return .init(ad: ad, nextTurn: body.next_turn)
    }

    /// What the server reads, and whether a text was cut after it was read here whole.
    private func context(_ ads: ChatAds) async throws -> ([String: Any]?, cut: Bool) {
      switch ads.contextLevel {
      case .summary:
        guard !summary.isEmpty else { return (nil, false) }
        let (texts, cut) = try await Self.clean([(summary, Self.summaryLength)], ads.redact)
        return (["summary": texts[0]], cut)
      case .signals:
        guard let signals else { return (nil, false) }
        let n = signals.keywords.count, others = [signals.intent, signals.task, signals.category].map { ($0 ?? "", Self.signalLength) }
        let (texts, cut) = try await Self.clean(signals.keywords.map { ($0, Self.keywordLength) } + others, ads.redact)
        var sent: [String: Any] = ["keywords": Array(texts[..<n].filter { !$0.isEmpty }.prefix(Self.keywords))]
        if signals.intent?.isEmpty == false { sent["intent"] = texts[n] }
        if signals.task?.isEmpty == false { sent["task"] = texts[n + 1] }
        if signals.category != nil { var c = ["name": texts[n + 2]]; c["taxonomy"] = signals.taxonomy; sent["category"] = c }
        return (["signals": sent], cut)
      case .messages:
        let roles = messages.map(\.role.rawValue), (texts, cut) = try await Self.clean(messages.map { ($0.text, Self.messageLength) }, ads.redact)
        let sent = zip(roles, texts).filter { !$1.isEmpty }.map { ["role": $0, "content": $1] }
        return (sent.contains { $0["role"] == "user" } ? ["messages": sent] : nil, cut)
      }
    }
    /// Takes the personal details out of each text, and then cuts it. Away from the main thread, because a text can be a long paste.
    private nonisolated static func clean(_ texts: [(String, Int)], _ redact: Redact) async throws -> ([String], cut: Bool) {
      var wasCut = false
      let all = try texts.map { text, length in
        var clean = text
        switch redact { case .off: break; case .on: clean = Rules.shared.redact(text); case .also(let more): clean = try more(Rules.shared.redact(text)) }
        clean = clean.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.utf16.count > length else { return clean }
        wasCut = true
        var end = clean.utf16.index(clean.startIndex, offsetBy: length)
        if end.samePosition(in: clean.unicodeScalars) == nil { end = clean.utf16.index(before: end) } // never in the middle of a pair
        return String(clean[..<end])
      }
      return (all, wasCut)
    }

    /// Reads the whole text before any of it is cut or sent, and then keeps it. `unclear`: it may say that the person is under 18, and is not sent.
    private func read(_ text: String, keep: @escaping @MainActor (Conversation, _ unclear: Bool) -> Void) {
      if isSensitive { return }
      ads?.read(text) { found in
        if self.isSensitive { return }
        if found == .close { self.markSensitive() } else if !self.isForgotten { keep(self, found == .skip) }
      }
    }
    private func forget() { messages = []; summary = ""; signals = nil }
    func shut() { isSensitive = true; forget(); ads?.takeAway(from: self); ads?.keep(self) }
    /// The person hid an ad: no more of them in this conversation.
    func hide() { stop(); tell(.hidden) }
    func stop() { isHidden = true; isOver = true; ads?.keep(self) }

    /// The server keeps a closed conversation closed after the app is opened again too. It gets the id and the reason, never a text.
    private func tell(_ ending: Ending) {
      if wanted != .sensitive { wanted = ending }
      guard !calling, let ads, ads.adult, told != .sensitive, told != wanted else { return }
      again?.cancel() // a new call does not wait for the next attempt of the last one
      attempt(0, ads)
    }
    private func attempt(_ n: Int, _ ads: ChatAds) {
      guard let now = wanted else { return }
      calling = true
      Task {
        let consent = ads.choices()
        if consent?.gdpr == true { calling = false; return } // nothing is ever requested there
        var done = false
        if consent != nil, let status = try? await ads.close(id, reason: now.rawValue) { done = (200..<300).contains(status) || ((400..<500).contains(status) && status != 429) }
        calling = false
        if done { told = now }
        if now != wanted { attempt(0, ads) } // it became sensitive while a hidden ad was being told
        else if !done, n < Self.retries.count { again = Task { await ads.platform?.wait(Self.retries[n]); if !Task.isCancelled { attempt(n + 1, ads) } } }
      }
    }
  }
}
