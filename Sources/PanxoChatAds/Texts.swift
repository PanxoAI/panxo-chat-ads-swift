import Foundation

/// The words of the SDK, in the language of the ad's label.
struct Words {
  let from, why, hide, options, hidden, ask, was: String, reasons: [(id: String, text: String)]
  static func of(_ ad: ChatAd) -> Words { ad.label == "Anuncio" ? spanish : english }
  static let english = Words(from: "Ad from", why: "Why this ad", hide: "Hide this ad", options: "Ad options", hidden: "Ad hidden. No more ads in this conversation.", ask: "What was wrong with it?", was: "Before",
    reasons: [("not_relevant", "Not relevant"), ("inappropriate", "Inappropriate"), ("repetitive", "Seen too often")])
  static let spanish = Words(from: "Anuncio de", why: "Por qué veo este anuncio", hide: "Ocultar este anuncio", options: "Opciones del anuncio", hidden: "Anuncio oculto. No habrá más anuncios en esta conversación.", ask: "¿Cuál era el problema?", was: "Antes",
    reasons: [("not_relevant", "No es relevante"), ("inappropriate", "Inapropiado"), ("repetitive", "Lo he visto demasiado")])
}
