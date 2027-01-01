# Orbit by Panxo for iOS

Native ads under the answers of an AI chat, for apps made with SwiftUI or UIKit.

- iOS 15 or later. The UIKit view needs iOS 16
- Xcode 15 or later
- No third-party code and no web view

## Before you start

You need a publishable key and your app [registered with Panxo](https://developers.panxo.ai/orbit/register): its App Store number or its bundle id. With a `pk_test_` key you get test ads that are not billed.

## Add the package

In Xcode, choose **File > Add Package Dependencies** and enter this address:

```
https://github.com/PanxoAI/panxo-chat-ads-swift
```

Then add `PanxoChatAds` to your app's target. In a `Package.swift`:

```swift
.package(url: "https://github.com/PanxoAI/panxo-chat-ads-swift", from: "0.1.0")
```

## Your first ad

Make one `ChatAds` for the whole app and keep it:

```swift
import PanxoChatAds

@StateObject private var ads = ChatAds(publishableKey: "pk_test_…", adult: user.isAdult, appId: "1234567890")
```

Add each message once, when it is complete, and put a `ChatAdView` after each answer:

```swift
let chat = ads.conversation(id: conversation.id, language: "en")
chat.add(.user, question)
chat.add(.assistant, answer)

ForEach(messages) { message in
  MessageView(message)
  if message.isAnswer { ChatAdView(chat, after: message.id, placement: "below_answer") }
}
```

The view asks for an ad once for each answer. It takes no space while there is none, and it can leave a lazy list and come back: it is the same ad, and it is counted once.

With UIKit:

```swift
let view = ChatAdUIView(chat, after: message.id, placement: "below_answer")
view.onResize = { [weak self] in self?.layOutCellAgain() }
stack.addArrangedSubview(view)
```

[Example/ExampleApp.swift](Example/ExampleApp.swift) is a whole chat in one file.

### Ask by yourself

```swift
let result = await chat.request(placement: "below_answer")
if let ad = result.ad { show(ChatAdView(ad, with: ads)) } else { print(result.reason) }
```

`ChatAd` is `Codable`, so you can also draw an ad that your server asked for with the API.

## When there is an ad

An ad is possible from the person's second question. `request` never fails: without an ad it gives a reason, such as `pacing`, `consent`, `audience`, `context_not_eligible`, `no_relevant_campaign` or `unavailable`. It waits 4 seconds at most.

## Options

They can change while the app is open.

| | |
| --- | --- |
| `adult` | The person is known to be 18 or over. Without it there are no ads |
| `contextLevel` | `.messages` (default), `.summary` with `setSummary`, or `.signals` with `setSignals` |
| `redact` | `.on` (default), `.off`, or `.also { text in … }` to remove formats that are specific to your product |
| `layout` | `.compact`, `.large` or `.logo`. Without it, whichever the ad's images allow |
| `theme` | `Theme(mode:font:radius:background:text:)`. By default it follows the system and uses its font |
| `relevance` | `.standard` (default) or `.strict` |
| `surface` | `.assistant` (default), `.search`, `.publisherChat` or `.tool`, as registered |
| `limitPerPerson` | `true` by default. Limits how often one person sees the same campaign, with a random id kept in your app |
| `trackingAllowed` | See below |
| `consent` | See below |

For a wide slot pass `formats: [.card, .carousel]` to also accept a row of products.

## Tracking permission and consent

The SDK never asks the person anything, never reads the advertising id and does not link App Tracking Transparency. Tell it what the person answered to your app:

```swift
import AppTrackingTransparency
ads.trackingAllowed = { ATTrackingManager.trackingAuthorizationStatus == .authorized }
```

Until you do, it counts as "no": there are ads, chosen by the conversation alone, and no id of any kind.

If your app has a consent tool, the SDK reads what the tool keeps in `UserDefaults` under the IAB's names (`IABTCF_…`, `IABGPP_…` and `IABUSPrivacy_String`). While the person has not answered, and wherever the GDPR applies, nothing is sent and there are no ads. If your tool keeps them in another place:

```swift
ads.consent = { ChatAds.Consent(gdprApplies: false, gpp: "DBABLA~…", gppSections: [7]) }
```

## Sensitive conversations

The SDK reads every message on the phone. When the words are about health, money trouble, religion, politics, sexuality, violence, addiction, a loss or a minor, the conversation is closed to ads for good. Only its id is sent, without any text. When your app knows more than the words say, tell it:

```swift
chat.markSensitive()
```

## What leaves the phone

| | |
| --- | --- |
| The last 8 messages, a summary or signals | As you choose, without the personal details that the SDK finds |
| The id and language of the conversation | The id is yours. Do not use one that identifies the person |
| Your app's id, the kind of phone and its iOS version | Not the model |
| The person's privacy choices | As the consent tool keeps them |
| A random id | Only when tracking is allowed and nothing says otherwise. It is made by the SDK for your app, and deleted when the person objects |
| Views, hides and the reason | Without text |

Panxo takes the country from the IP address. The text is read to choose the ad and is not stored.

## App Store forms

The package carries a privacy manifest. It declares `UserDefaults` (CA92.1), a random id and advertising data, not linked to the person and not used for tracking. In **App Privacy**, declare what your app shares for ads too. What to answer depends on your whole app: check it with whoever is responsible for privacy in your company.

Publish an `app-ads.txt` file in the website of your app's store page, with the lines that Panxo gives you.

## How a view is counted

Half of the ad in view for one second without a break, with the app in front. The SDK looks five times a second and takes away what a scroll view, a parent that clips, the keyboard or a screen on top of it covers. It cannot see a view of your app that is drawn over the ad on the same screen, so do not cover it.

Do not change the ad, hide its label or the advertiser's name, or open it without a tap of the person.
