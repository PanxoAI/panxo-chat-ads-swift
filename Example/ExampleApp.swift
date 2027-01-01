import AppTrackingTransparency
import PanxoChatAds
import SwiftUI

/// A chat with an ad under each answer. Put this file in a new iOS app in Xcode, add the package, and write your test key.
@main struct ExampleApp: App {
  // One for the whole app.
  @StateObject private var ads = ChatAds(publishableKey: "pk_test_your_key", adult: true)

  var body: some Scene {
    WindowGroup { ChatScreen(ads: ads, chat: ads.conversation(id: UUID().uuidString, language: "en")).onAppear { ads.trackingAllowed = { ATTrackingManager.trackingAuthorizationStatus == .authorized } } }
  }
}

struct Message: Identifiable { let id = UUID().uuidString, mine: Bool, text: String }

struct ChatScreen: View {
  let ads: ChatAds
  @State var chat: ChatAds.Conversation
  @State private var messages: [Message] = []
  @State private var draft = ""

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 14) {
          ForEach(messages) { message in
            Text(message.text).padding(message.mine ? 12 : 0).background(message.mine ? Color.gray.opacity(0.15) : .clear).cornerRadius(16).frame(maxWidth: .infinity, alignment: message.mine ? .trailing : .leading)
            if !message.mine { ChatAdView(chat, after: message.id, placement: "below_answer") }
          }
        }.padding()
      }
      HStack { TextField("Ask anything", text: $draft).textFieldStyle(.roundedBorder).onSubmit(send); Button("Send", action: send) }.padding()
    }
  }

  private func send() {
    guard !draft.isEmpty else { return }
    let question = draft, answer = "This is where the answer of your assistant goes."
    draft = ""
    messages.append(Message(mine: true, text: question)); chat.add(.user, question)
    // Add the answer once it is complete, and then show it: the ad is asked for when its view appears.
    chat.add(.assistant, answer); messages.append(Message(mine: false, text: answer))
  }
}
