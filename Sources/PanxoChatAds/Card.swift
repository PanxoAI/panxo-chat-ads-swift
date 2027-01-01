import SwiftUI

/// Colours and sizes of one ad. Every size of text follows the person's text size.
struct Style {
  let background: Color, text: Color, soft: Color, line: Color, fill: Color, radius: CGFloat, scale: CGFloat, family: String?
  init(_ theme: ChatAds.Theme, dark: Bool, scale: CGFloat) {
    func grey(_ light: Int, _ night: Int) -> Color { Color(white: Double(dark ? night : light) / 255) }
    background = theme.background ?? grey(0xff, 0x1f); text = theme.text ?? grey(0x0d, 0xf3)
    soft = grey(0x5d, 0xb4); line = grey(0xdc, 0x3d); fill = grey(0xf2, 0x30)
    radius = theme.radius; self.scale = scale; family = theme.font
  }
  func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { family.map { .custom($0, fixedSize: size * scale).weight(weight) } ?? .system(size: size * scale, weight: weight) }
  /// What is added between two lines, over the 1.19 of the system's font.
  func leading(_ size: CGFloat, _ height: CGFloat) -> CGFloat { size * scale * (height - 1.19) }
}

struct Card: View {
  let ad: ChatAd, theme: ChatAds.Theme, asked: ChatAds.Layout?
  @ObservedObject var slot: Slot
  @Environment(\.colorScheme) private var scheme
  @Environment(\.chatAdTextScale) private var fixedScale
  @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1
  @State private var broken: Set<ChatAds.Layout> = []
  @State private var width: CGFloat = 0

  private var dark: Bool { theme.mode == .auto ? scheme == .dark : theme.mode == .dark }
  private var style: Style { Style(theme, dark: dark, scale: fixedScale ?? textScale) }
  private var words: Words { .of(ad) }
  private var products: [ChatAd.Product]? { ad.format == .carousel && (ad.assets.products?.count ?? 0) >= 3 ? ad.assets.products.map { Array($0.filter { safeURL($0.clickURL) != nil }.prefix(6)) } : nil }

  /// The asked layout, or the next one that the ad has an image for. Nobody asked: whichever its images allow.
  static func layout(of ad: ChatAd, asked: ChatAds.Layout?, broken: Set<ChatAds.Layout> = []) -> ChatAds.Layout {
    let order: [ChatAds.Layout] = switch asked { case .logo: []; case .compact: [.compact]; case .large: [.large, .compact]; case nil: [.compact, .large] }
    return order.first { !broken.contains($0) && safeURL(($0 == .compact ? ad.assets.image : ad.assets.wideImage)?.url) != nil } ?? .logo
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(style.background).clipShape(shape).overlay(shape.strokeBorder(style.line, lineWidth: 1).allowsHitTesting(false))
      .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { width = $0 } })
      .background(Probe { [slot] in slot.look(share: $0, active: $1) })
      .frame(maxWidth: 640)
      .foregroundColor(style.text)
      .environment(\.colorScheme, dark ? .dark : .light)
      // An app may open its own links inside itself. An ad opens in the person's browser.
      .environment(\.openURL, OpenURLAction { _ in .systemAction })
      .accessibilityElement(children: .contain)
  }

  @ViewBuilder private var content: some View {
    if slot.hidden { HiddenNote(words: words, style: style) { slot.feedback($0) } }
    else if let products { Carousel(ad: ad, products: products, words: words, style: style, hide: slot.hide) }
    else { Single(ad: ad, layout: Self.layout(of: ad, asked: asked, broken: broken), wide: width >= 520, words: words, style: style, hide: slot.hide) { broken.insert($0) } }
  }
}

private struct Single: View {
  let ad: ChatAd, layout: ChatAds.Layout, wide: Bool, words: Words, style: Style, hide: () -> Void, failed: (ChatAds.Layout) -> Void
  @Environment(\.openURL) private var openURL
  private func open() { if let url = safeURL(ad.clickURL) { openURL(url) } }

  var body: some View {
    Group {
      switch layout {
      case .compact:
        HStack(spacing: 0) {
          if let url = safeURL(ad.assets.image?.url) { Picture(url, background: style.fill) { failed(.compact) }.frame(width: wide ? 196 : 116) }
          copy.padding(wide ? EdgeInsets(top: 18, leading: 22, bottom: 18, trailing: 22) : EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 13)).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(minHeight: wide ? 196 : 132).fixedSize(horizontal: false, vertical: true)
      case .large:
        VStack(spacing: 0) {
          if let url = safeURL(ad.assets.wideImage?.url) { Picture(url, mode: .fit, background: style.fill) { failed(.large) }.aspectRatio(ratio, contentMode: .fit) }
          copy.padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
        }
      case .logo: copy.padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
      }
    }
    .contentShape(Rectangle()).onTapGesture(perform: open)
  }
  /// The image's own, when it is a wide one. It never changes afterwards, so the card does not move.
  private var ratio: CGFloat { let p = ad.assets.wideImage, r = (p?.w ?? 0) / max(p?.h ?? 0, 1); return (1.7...1.95).contains(r) ? r : 1.91 }
  private var large: Bool { layout == .compact && wide }

  private var copy: some View {
    let title: CGFloat = large ? 20 : layout == .large ? 17 : 16, text: CGFloat = large ? 16 : 14
    return VStack(alignment: .leading, spacing: 0) {
      TopRow(ad: ad, words: words, style: style, row: large ? 26 : 20, name: large ? 15 : 13, hide: hide)
      Text(ad.assets.title).font(style.font(title, .semibold)).lineSpacing(style.leading(title, 1.28)).padding(.top, large ? 12 : 7).padding(.bottom, large ? 4 : 2)
        .accessibilityLabel([ad.assets.title, ad.assets.description, layout == .compact ? nil : ad.assets.cta].compactMap { $0 }.joined(separator: ". "))
        .accessibilityAddTraits(.isLink).accessibilityAction(.default, open)
      if let description = ad.assets.description, !description.isEmpty { Text(description).font(style.font(text)).foregroundColor(style.soft).lineSpacing(style.leading(text, 1.38)).accessibilityHidden(true) }
      if layout != .compact, let cta = ad.assets.cta, !cta.isEmpty {
        Text(cta).font(style.font(14, .medium)).foregroundColor(style.background).padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 36).background(Capsule(style: .circular).fill(style.text)).padding(.top, 13).accessibilityHidden(true)
      }
    }
    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
  }
}

/// Logo, advertiser, label and menu. The name is never cut: one that does not fit goes whole to the line below, and the label stays by the logo.
private struct TopRow: View {
  let ad: ChatAd, words: Words, style: Style, row: CGFloat, name: CGFloat, hide: () -> Void
  @Environment(\.openURL) private var openURL
  @Environment(\.chatAdPlain) private var plain

  var body: some View {
    let parts = Group {
      logo.part(.logo)
      Text(ad.label).font(style.font(12)).foregroundColor(style.soft).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule(style: .circular).fill(style.fill)).fixedSize().accessibilityHidden(true).part(.label)
      Text(ad.advertiser.name).font(style.font(name)).accessibilityLabel("\(words.from) \(ad.advertiser.name)").accessibilitySortPriority(2).part(.name)
      menu.part(.menu)
    }
    if #available(iOS 16, macOS 13, *), !plain { TopLine(row: row) { parts } } else {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 7) { logo; Text(ad.label).font(style.font(12)).foregroundColor(style.soft).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule(style: .circular).fill(style.fill)).accessibilityHidden(true); Spacer(minLength: 0); menu.frame(width: 16, height: row) }
        Text(ad.advertiser.name).font(style.font(name)).accessibilityLabel("\(words.from) \(ad.advertiser.name)")
      }
    }
  }
  @ViewBuilder private var logo: some View { if let url = safeURL(ad.advertiser.logoURL) { Picture(url, background: style.fill).frame(width: row, height: row).clipShape(Circle()) } }
  private var menu: some View {
    Menu {
      if let why = safeURL(ad.whyURL) { Button(words.why) { openURL(why) } }
      Button(words.hide, action: hide)
    } label: {
      HStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in Circle().fill(style.text).frame(width: 3, height: 3) } }.frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .menuStyle(.borderlessButton).menuIndicatorHidden().frame(width: 44, height: 44).accessibilityLabel(words.options)
  }
}
private extension View {
  @ViewBuilder func menuIndicatorHidden() -> some View { if #available(iOS 15, macOS 12, *) { menuIndicator(.hidden) } else { self } }
  @ViewBuilder func part(_ part: TopPart) -> some View { if #available(iOS 16, macOS 13, *) { layoutValue(key: TopPartKey.self, value: part) } else { self } }
}
enum TopPart { case logo, label, name, menu }
@available(iOS 16, macOS 13, *) private struct TopPartKey: LayoutValueKey { static let defaultValue: TopPart? = nil }
@available(iOS 16, macOS 13, *) private struct TopLine: Layout {
  let row: CGFloat
  private let gap: CGFloat = 7, menuWidth: CGFloat = 27, apart: CGFloat = 3
  private func plan(_ width: CGFloat, _ views: Subviews) -> (height: CGFloat, places: [(Int, CGRect)]) {
    func size(_ part: TopPart, _ proposal: ProposedViewSize = .unspecified) -> (Int, CGSize)? { views.indices.first { views[$0][TopPartKey.self] == part }.map { ($0, views[$0].sizeThatFits(proposal)) } }
    guard let label = size(.label), let name = size(.name), let menu = size(.menu) else { return (0, []) }
    var x: CGFloat = 0, places: [(Int, CGRect)] = []
    let logo = size(.logo), inline = (logo.map { $0.1.width + gap } ?? 0) + name.1.width + gap + label.1.width <= width - menuWidth
    let line = max(row, label.1.height, inline ? name.1.height : 0)
    func put(_ part: (Int, CGSize)) { places.append((part.0, CGRect(x: x, y: (line - part.1.height) / 2, width: part.1.width, height: part.1.height))); x += part.1.width + gap }
    if let logo { put(logo) }
    if inline { put(name) }
    put(label)
    places.append((menu.0, CGRect(x: width - 8 - menu.1.width / 2, y: (line - menu.1.height) / 2, width: menu.1.width, height: menu.1.height)))
    guard !inline else { return (line, places) }
    let below = views[name.0].sizeThatFits(.init(width: width, height: nil))
    places.append((name.0, CGRect(x: 0, y: line + apart, width: width, height: below.height)))
    return (line + apart + below.height, places)
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
    return CGSize(width: width, height: plan(width, subviews).height)
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (i, r) in plan(bounds.width, subviews).places { subviews[i].place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY), proposal: .init(r.size)) }
  }
}

private struct Carousel: View {
  let ad: ChatAd, products: [ChatAd.Product], words: Words, style: Style, hide: () -> Void
  @Environment(\.openURL) private var openURL
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        TopRow(ad: ad, words: words, style: style, row: 20, name: 13, hide: hide)
        Text(ad.assets.title).font(style.font(16, .semibold)).lineSpacing(style.leading(16, 1.28)).padding(.top, 7).fixedSize(horizontal: false, vertical: true)
      }.padding(.horizontal, 16)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: 10) { ForEach(Array(products.enumerated()), id: \.offset) { tile($1) } }.padding(EdgeInsets(top: 9, leading: 16, bottom: 4, trailing: 16))
      }
    }.padding(.top, 14).padding(.bottom, 12)
  }
  private func tile(_ product: ChatAd.Product) -> some View {
    Button { if let url = safeURL(product.clickURL) { openURL(url) } } label: {
      VStack(alignment: .leading, spacing: 0) {
        Group { if let url = safeURL(product.image?.url) { Picture(url, background: style.fill) } else { style.fill } }.frame(width: 142, height: 142).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).padding(.bottom, 8)
        Text(product.title).font(style.font(13.5, .semibold)).lineSpacing(style.leading(13.5, 1.35)).lineLimit(2)
        if let price = product.price { (Text(price) + (product.compareAtPrice.map { Text("  ") + Text($0).strikethrough().foregroundColor(style.soft) } ?? Text(""))).font(style.font(13.5).monospacedDigit()) }
      }.multilineTextAlignment(.leading).frame(width: 142, alignment: .leading).fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
    }
    .buttonStyle(.plain).accessibilityAddTraits(.isLink)
    .accessibilityLabel([product.title, product.price, product.compareAtPrice.map { "\(words.was) \($0)" }].compactMap { $0 }.joined(separator: ", "))
  }
}

private struct HiddenNote: View {
  let words: Words, style: Style, because: (String) -> Void
  @State private var answered = false
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(words.hidden)
      if !answered {
        Text(words.ask).foregroundColor(style.soft).padding(.top, 2)
        if #available(iOS 16, macOS 13, *) { Flow(gap: 8) { reasons } } else { VStack(alignment: .leading, spacing: 8) { reasons } }
      }
    }
    .font(style.font(14)).fixedSize(horizontal: false, vertical: true).padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16)).frame(maxWidth: .infinity, alignment: .leading)
    .onAppear { announce(words.hidden) }
  }
  private var reasons: some View {
    ForEach(words.reasons, id: \.id) { reason in
      Button { because(reason.id); answered = true } label: { Text(reason.text).padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 36).overlay(Capsule(style: .circular).strokeBorder(style.line, lineWidth: 1)).contentShape(Capsule(style: .circular)) }.buttonStyle(.plain)
    }
  }
}
@available(iOS 16, macOS 13, *) private struct Flow: Layout {
  let gap: CGFloat
  private func plan(_ width: CGFloat, _ views: Subviews) -> (CGSize, [CGPoint]) {
    var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
    for view in views {
      let size = view.sizeThatFits(.unspecified)
      if x > 0, x + size.width > width { x = 0; y += line + gap; line = 0 }
      points.append(CGPoint(x: x, y: y)); x += size.width + gap; line = max(line, size.height); widest = max(widest, x - gap)
    }
    return (CGSize(width: widest, height: y + line), points)
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { plan(proposal.width ?? .infinity, subviews).0 }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (view, p) in zip(subviews, plan(bounds.width, subviews).1) { view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
  }
}

private struct TextScaleKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
private struct PlainKey: EnvironmentKey { static let defaultValue = false }
/// For the tests and the pictures, which are made on a Mac: a text size, which the Mac does not have, and the first line as it is on iOS 15, where a name cannot be measured before it is placed.
extension EnvironmentValues {
  var chatAdTextScale: CGFloat? { get { self[TextScaleKey.self] } set { self[TextScaleKey.self] = newValue } }
  var chatAdPlain: Bool { get { self[PlainKey.self] } set { self[PlainKey.self] = newValue } }
}
