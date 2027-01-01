import SwiftUI

/// An ad under an answer. It takes no space while there is none.
public struct ChatAdView: View {
  private let id: String, ads: ChatAds?, place: @MainActor () -> Slot?
  /// Asks once for each answer, and draws what it gets.
  /// - Parameters:
  ///   - answer: The id of the answer that the ad follows.
  ///   - placement: A name of yours for this place, such as `below_answer`. It is in your reports.
  public init(_ conversation: ChatAds.Conversation, after answer: String, placement: String, formats: [ChatAd.Format] = [.card], titleMax: Int? = nil, onResult: (@MainActor (ChatAds.Answer) -> Void)? = nil) {
    id = "\(conversation.id)\n\(answer)"; ads = conversation.ads
    place = { conversation.slot(after: answer, placement: placement, formats: formats, titleMax: titleMax, onResult: onResult) }
  }
  /// Draws an ad that your app asked for with `conversation.request`, or that it got from your server.
  public init(_ ad: ChatAd, with ads: ChatAds) { id = ad.id; self.ads = ads; place = { ads.draw(ad) } }
  public var body: some View { Placed(place: place, ads: ads).id(id) }
}

private struct Placed: View {
  /// Who this view is, for as long as it is there.
  private final class Me: ObservableObject {}
  @StateObject private var me = Me()
  @StateObject private var slot: Slot
  private let ads: ChatAds?
  init(place: @escaping @MainActor () -> Slot?, ads: ChatAds?) { _slot = StateObject(wrappedValue: place() ?? Slot(ads: ads)); self.ads = ads }
  var body: some View {
    if let ad = slot.ad, let ads, slot.isFree(for: me) {
      Card(ad: ad, theme: ads.theme, asked: ads.layout, slot: slot).onAppear { slot.appeared(in: me) }.onDisappear { slot.disappeared(from: me) }
    }
  }
}
