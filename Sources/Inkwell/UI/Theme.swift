import SwiftUI
import AppKit

/// Visual tokens. Neutral light and dark; the accent only marks unread, selection, primary actions
/// and your own messages. The toolbar and sidebar sit on the window "chrome"; content sits on cards.
enum Theme {
    static let cardRadius: CGFloat = 14
    static let gap: CGFloat = 10
    static let rowRadius: CGFloat = 9
    static let toolbarHeight: CGFloat = 52

    // Window chrome (toolbar + sidebar).
    static let chrome = dynamic(light: "#EDEDF0", dark: "#08080A")
    static let chromeHover = dynamic(light: "#E3E3E7", dark: "#131316")
    static let chromeSelected = dynamic(light: "#FFFFFF", dark: "#18181C")
    static let chromeInk = dynamic(light: "#1C1C1F", dark: "#F4F4F5")
    static let chromeMuted = dynamic(light: "#4A4A51", dark: "#A6A6AF", hcLight: "#2E2E33", hcDark: "#D2D2D8")
    static let chromeFaint = dynamic(light: "#6A6A72", dark: "#7C7C85", hcLight: "#4A4A51", hcDark: "#A6A6AF")
    static let chromeField = dynamic(light: "#E2E2E6", dark: "#111114")
    static let chromeFieldHi = dynamic(light: "#D8D8DD", dark: "#1A1A1E")

    // Content.
    static let ink = dynamic(light: "#1C1C1F", dark: "#F4F4F5")
    // Secondary text stays at 4.5:1 or better on its surface; "Increase contrast" steps each up a level.
    static let ink2 = dynamic(light: "#3C3C42", dark: "#BDBDC5", hcLight: "#1C1C1F", hcDark: "#E4E4E8")   // read rows, secondary labels
    static let muted = dynamic(light: "#616168", dark: "#9A9AA3", hcLight: "#3C3C42", hcDark: "#C8C8CF")  // counts, snippets, meta
    static let faint = dynamic(light: "#76767D", dark: "#7C7C85", hcLight: "#4E4E55", hcDark: "#A6A6AF")  // placeholders, read times
    static let hairline = dynamic(light: "#ECECEF", dark: "#1D1D21", hcLight: "#C8C8CE", hcDark: "#3A3A40")
    /// Thin light edge that outlines controls in dark mode (clear in light mode).
    static let edge = dynamic(light: "#00000000", dark: "#FFFFFF12", hcLight: "#0000002E", hcDark: "#FFFFFF38")
    static let fieldFill = dynamic(light: "#F6F6F8", dark: "#161619")
    static let selectedRow = dynamic(light: "#F1F1F4", dark: "#1A1A1E")
    static let tint = dynamic(light: "#F1F1F4", dark: "#1B1B1F")
    static let tint2 = dynamic(light: "#E8E8EC", dark: "#222227")
    static let pillFill = dynamic(light: "#FFFFFF", dark: "#00000000")
    static let pillStroke = dynamic(light: "#E4E4E8", dark: "#FFFFFF12")
    /// Raised surfaces on a card: file chips, segmented control.
    static let raised = dynamic(light: "#FFFFFF", dark: "#1A1A1E")
    static let composerFill = dynamic(light: "#F6F6F8", dark: "#0C0C0E")
    static let composerStroke = dynamic(light: "#ECECEF", dark: "#FFFFFF12")

    static let cardFill = dynamic(light: "#FFFFFF", dark: "#111113")
    static func stroke(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06) }
    static func field(_ scheme: ColorScheme) -> Color { fieldFill }
    static func bubbleIn(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: "#19191C") : Color(hex: "#F2F2F5") }

    /// Graphite: near-black in light mode, a soft cobalt in dark mode.
    static let graphiteHex = "#2B2F38"

    static func accent(_ hex: String) -> Color {
        hex == graphiteHex ? dynamic(light: "#2B2F38", dark: "#6E8FD8") : Color(hex: hex)
    }
    /// Text/icon colour on top of a filled accent shape.
    static func onAccent(_ hex: String) -> Color {
        hex == "#FFD60A" ? Color(hex: "#1C1C1F") : .white
    }
    /// Fill for primary buttons.
    static func accentFill(_ hex: String) -> Color { accent(hex) }
    /// Your own chat bubbles: the accent, a little deeper in dark mode so white text sits well.
    static func accentDeep(_ hex: String) -> Color { mix(accent(hex), light: (.black, 0), dark: (.black, 0.18)) }
    /// Accent used as text on a soft accent wash: darker in light mode, lighter in dark mode.
    static func accentText(_ hex: String) -> Color { mix(accent(hex), light: (.black, 0.15), dark: (.white, 0.28)) }

    /// Light/dark pair, with optional stronger variants for System Settings → Accessibility → Increase contrast.
    static func dynamic(light: String, dark: String, hcLight: String? = nil, hcDark: String? = nil) -> Color {
        let l = NSColor(Color(hex: light)), d = NSColor(Color(hex: dark))
        let hl = NSColor(Color(hex: hcLight ?? light)), hd = NSColor(Color(hex: hcDark ?? dark))
        return Color(nsColor: NSColor(name: nil) { ap in
            switch ap.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua: return d
            case .accessibilityHighContrastAqua: return hl
            case .accessibilityHighContrastDarkAqua: return hd
            default: return l
            }
        })
    }
    private static func mix(_ c: Color, light: (NSColor, CGFloat), dark: (NSColor, CGFloat)) -> Color {
        let base = NSColor(c)
        return Color(nsColor: NSColor(name: nil) { ap in
            let isDark = ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            var resolved = base
            ap.performAsCurrentDrawingAppearance { resolved = base.usingColorSpace(.sRGB) ?? base }
            let (other, f) = isDark ? dark : light
            return resolved.blended(withFraction: f, of: other) ?? resolved
        })
    }

    static func accentName(_ hex: String) -> String {
        ["#0A84FF": "Blue", graphiteHex: "Graphite", "#8E5CF5": "Purple", "#E64AC0": "Pink", "#FF375F": "Rose", "#FF453A": "Red",
         "#FF9F0A": "Orange", "#FFD60A": "Yellow", "#30D158": "Green", "#00C7BE": "Teal", "#8E8E93": "Grey"][hex] ?? "Custom"
    }

    static let accentPalette = ["#0A84FF", graphiteHex, "#8E5CF5", "#E64AC0", "#FF375F", "#FF453A", "#FF9F0A", "#FFD60A", "#30D158", "#00C7BE", "#8E8E93"]
}

private struct AccentKey: EnvironmentKey { static let defaultValue: Color = .blue }
private struct OnAccentKey: EnvironmentKey { static let defaultValue: Color = .white }
private struct AccentFillKey: EnvironmentKey { static let defaultValue: Color = .blue }
private struct AccentTextKey: EnvironmentKey { static let defaultValue: Color = .blue }
private struct AccentDeepKey: EnvironmentKey { static let defaultValue: Color = .blue }
extension EnvironmentValues {
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
    var accentFill: Color {
        get { self[AccentFillKey.self] }
        set { self[AccentFillKey.self] = newValue }
    }
    var accentText: Color {
        get { self[AccentTextKey.self] }
        set { self[AccentTextKey.self] = newValue }
    }
    var accentDeep: Color {
        get { self[AccentDeepKey.self] }
        set { self[AccentDeepKey.self] = newValue }
    }
    var onAccent: Color {
        get { self[OnAccentKey.self] }
        set { self[OnAccentKey.self] = newValue }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        content
            .background {
                if scheme == .dark {
                    // A faint lift at the top so cards read as surfaces, not holes.
                    shape.fill(LinearGradient(colors: [Color(hex: "#141417"), Theme.cardFill], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.25)))
                } else {
                    shape.fill(Theme.cardFill)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(scheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.06), lineWidth: 0.5))
            .overlay(alignment: .top) {
                if scheme == .dark { Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1).padding(.horizontal, Theme.cardRadius) }
            }
            .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.04), radius: 1, y: 1)
            .shadow(color: .black.opacity(scheme == .dark ? 0.6 : 0.06), radius: scheme == .dark ? 24 : 12, y: scheme == .dark ? 12 : 6)
    }
}

/// Round icon button used in headers and the composer. Grey disc in light mode, outlined in dark.
struct CircleIconButton: View {
    var systemImage: String
    var active = false
    var help: String = ""
    var size: CGFloat = 28
    var action: () -> Void
    var body: some View {
        Button(action: action) { CircleIconLabel(systemImage: systemImage, active: active, size: size) }
            .buttonStyle(.plain)
            .help(help)
            .accessibilityLabel(Self.spokenLabel(help))
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// "Archive (E)" → "Archive": tooltips carry the shortcut, VoiceOver doesn't need it.
    static func spokenLabel(_ help: String) -> String {
        help.range(of: " (", options: .backwards).map { String(help[..<$0.lowerBound]) } ?? help
    }
}

struct CircleIconLabel: View {
    var systemImage: String
    var active = false
    var size: CGFloat = 28
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accent) private var accent
    @Environment(\.accentText) private var accentText
    @State private var hover = false
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(active ? accentText : Theme.ink2)
            .frame(width: size, height: size)
            .background(active ? accent.opacity(scheme == .dark ? 0.16 : 0.13) : hover ? Theme.tint2 : scheme == .dark ? .clear : Theme.fieldFill, in: Circle())
            .overlay(Circle().strokeBorder(active ? .clear : Theme.edge))
            .contentShape(Circle())
            .onHover { hover = $0 }
    }
}

/// Behind-window blur so the desktop shows through ("Glass" / "Clear").
struct VisualEffectBackground: NSViewRepresentable {
    var mode: WindowBackground
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        switch mode {
        case .solid, .dither: v.material = .windowBackground; v.alphaValue = 1
        case .glass: v.material = .underWindowBackground; v.alphaValue = 1
        case .clear: v.material = .hudWindow; v.alphaValue = 0.55
        }
    }
}

/// Makes the hosting window borderless-looking: transparent titlebar, content under it, no opaque fill.
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { configure(v.window) }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) { DispatchQueue.main.async { configure(v.window) } }
    private func configure(_ w: NSWindow?) {
        guard let w else { return }
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.styleMask.insert(.fullSizeContentView)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.isMovableByWindowBackground = true
        // An empty unified toolbar makes the titlebar taller, which drops the traffic lights
        // down and in so they sit inside the sidebar card.
        if w.toolbar == nil {
            let t = NSToolbar(identifier: "inkwell.main")
            t.showsBaselineSeparator = false
            t.displayMode = .iconOnly
            w.toolbar = t
        }
        w.toolbarStyle = .unified
        WindowConfigurator.allowFullScreen(w)
    }

    /// SwiftUI keeps resetting this window to "fullScreenNone" (hidden title bar + custom toolbar);
    /// put full screen back whenever it does, so the green button and ⌃⌘F work.
    static func allowFullScreen(_ w: NSWindow) {
        guard w.collectionBehavior.contains(.fullScreenNone) || !w.collectionBehavior.contains(.fullScreenPrimary) else { return }
        w.collectionBehavior.remove(.fullScreenNone)
        w.collectionBehavior.insert(.fullScreenPrimary)
    }
}

/// Account picture: custom image if set, otherwise a monogram in the account colour.
struct AccountAvatar: View {
    var account: Account
    var size: CGFloat = 36
    var body: some View {
        Group {
            if let img = AccountPictures.image(account.id) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Circle().fill(account.color.gradient)
                    Text(String(account.label.prefix(1)).uppercased())
                        .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.black.opacity(0.06)))
    }
}

enum AccountPictures {
    nonisolated(unsafe) private static var cache: [UUID: NSImage] = [:]
    static func url(_ id: UUID) -> URL { Paths.appSupport.appendingPathComponent("account-\(id.uuidString).png") }
    static func image(_ id: UUID) -> NSImage? {
        if let i = cache[id] { return i }
        guard let i = NSImage(contentsOf: url(id)) else { return nil }
        cache[id] = i
        return i
    }
    static func set(_ id: UUID, from source: URL) {
        guard let img = NSImage(contentsOf: source), let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url(id))
        cache[id] = NSImage(data: png)
    }
}
