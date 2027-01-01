import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// What the SDK takes from the phone. The tests give their own.
@MainActor struct Platform {
  struct Answer { let status: Int, body: Data }
  /// POST with JSON. It throws when there is no answer.
  var post: @MainActor (URL, [String: Any]) async throws -> Answer
  /// A call whose answer nobody reads.
  var tell: (URL, _ method: String) -> Void
  var stored: () -> [String: Any]
  /// A random id, kept in the app only to limit repetition. `personal` false: it is removed and there is none.
  var person: (_ personal: Bool) -> String?
  var device: [String: String]
  var now: () -> Date = { Date() }
  /// Milliseconds that the clock of the phone cannot move.
  var uptime: () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }
  var wait: (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }

  /// nil where no ads are asked for.
  static let phone: Platform? = {
    #if os(iOS) && !targetEnvironment(macCatalyst)
    let device = UIDevice.current, tablet = device.userInterfaceIdiom == .pad
    return Platform(network: Network(userAgent: userAgent(version: device.systemVersion, tablet: tablet)), defaults: .standard, type: tablet ? "tablet" : "mobile")
    #else
    return nil
    #endif
  }()
}
extension Platform {
  static let personKey = "ai.panxo.chat-ads.id"
  init(network: Network, defaults: UserDefaults, type: String) {
    self.init(post: network.post, tell: network.tell,
      stored: { ChatAds.Consent.keys.reduce(into: [:]) { $0[$1] = defaults.object(forKey: $1) } },
      person: { personal in
        guard personal else { defaults.removeObject(forKey: Self.personKey); return nil }
        if let id = defaults.string(forKey: Self.personKey) { return id }
        let id = UUID().uuidString.lowercased(); defaults.set(id, forKey: Self.personKey); return id
      }, device: ["os": "ios", "type": type])
  }
}

/// No cookies, no cache and no credentials, and the same user agent in every call.
final class Network: NSObject, URLSessionTaskDelegate, Sendable {
  private let userAgent: String, limit: TimeInterval
  /// `limit`: the longest that a request may take, whole.
  init(userAgent: String, limit: TimeInterval = 4) { self.userAgent = userAgent; self.limit = limit }

  static func configuration(userAgent: String, limit: TimeInterval) -> URLSessionConfiguration {
    let c = URLSessionConfiguration.ephemeral
    c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.httpCookieStorage = nil; c.urlCredentialStorage = nil; c.urlCache = nil
    c.requestCachePolicy = .reloadIgnoringLocalCacheData; c.timeoutIntervalForResource = limit; c.httpAdditionalHeaders = ["User-Agent": userAgent]
    return c
  }
  private static let pool = Pool()
  private func session(_ limit: TimeInterval) -> URLSession { Self.pool.session(userAgent: userAgent, limit: limit, delegate: self) }

  @MainActor func post(_ url: URL, _ body: [String: Any]) async throws -> Platform.Answer {
    var request = URLRequest(url: url); request.httpMethod = "POST"; request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    let (data, response) = try await session(limit).data(for: request)
    return .init(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
  }
  @MainActor func tell(_ url: URL, _ method: String) {
    var request = URLRequest(url: url); request.httpMethod = method
    session(30).dataTask(with: request).resume()
  }
  /// The API never redirects, and a conversation must not be sent anywhere else. A tracker may, to another https address.
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
    task.originalRequest?.httpBody == nil && request.url?.scheme == "https" ? request : nil
  }

  /// One session for each limit: making one for every call would open a connection each time.
  private final class Pool: @unchecked Sendable {
    private let lock = NSLock(); private var sessions: [String: URLSession] = [:]
    func session(userAgent: String, limit: TimeInterval, delegate: URLSessionDelegate) -> URLSession {
      lock.lock(); defer { lock.unlock() }
      let key = "\(limit) \(userAgent)"
      if let known = sessions[key] { return known }
      let made = URLSession(configuration: Network.configuration(userAgent: userAgent, limit: limit), delegate: delegate, delegateQueue: nil)
      sessions[key] = made
      return made
    }
  }
}
