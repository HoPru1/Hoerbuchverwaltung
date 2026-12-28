import SwiftUI

/// Farbthemen. „Standard“ folgt dem Hell-/Dunkelmodus des Geräts, die anderen bringen feste Farben mit.
enum AppTheme: String, CaseIterable, Identifiable {
    case standard, parchment, frost, forest, night, crimson
    var id: Self { self }

    struct Palette {
        let accent, background, row: UInt32
        let isDark: Bool
    }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .parchment: "Perbooknt"
        case .frost: "Frost"
        case .forest: "Wald"
        case .night: "Nacht"
        case .crimson: "Blutrot"
        }
    }

    var palette: Palette? {
        switch self {
        case .standard: nil
        case .parchment: Palette(accent: 0x7A3B12, background: 0xEFE4CC, row: 0xFAF4E4, isDark: false)
        case .frost: Palette(accent: 0x1F5F99, background: 0xDCE8F2, row: 0xF8FBFE, isDark: false)
        case .forest: Palette(accent: 0x8FCB7A, background: 0x101A12, row: 0x1C2A1F, isDark: true)
        case .night: Palette(accent: 0xE0B04A, background: 0x000000, row: 0x18181C, isDark: true)
        case .crimson: Palette(accent: 0xFF8A80, background: 0x1A0B0D, row: 0x2E1519, isDark: true)
        }
    }

    var accent: Color { palette.map { Color(hex: $0.accent) } ?? Color("AccentColor") }
    var background: Color? { palette.map { Color(hex: $0.background) } }
    var row: Color? { palette.map { Color(hex: $0.row) } }
    var colorScheme: ColorScheme? { palette.map { $0.isDark ? .dark : .light } }
}

enum AppFont: String, CaseIterable, Identifiable {
    case standard, rounded, serif, monospaced
    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .rounded: "Rund"
        case .serif: "Buchschrift"
        case .monospaced: "Schreibmaschine"
        }
    }

    var design: Font.Design {
        switch self {
        case .standard: .default
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        }
    }

    var systemDesign: UIFontDescriptor.SystemDesign {
        switch self {
        case .standard: .default
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        }
    }
}

enum AppTextSize: String, CaseIterable, Identifiable {
    case system, small, medium, large, extraLarge
    var id: Self { self }

    var title: String {
        switch self {
        case .system: "Wie in iOS eingestellt"
        case .small: "Klein"
        case .medium: "Mittel"
        case .large: "Groß"
        case .extraLarge: "Sehr groß"
        }
    }

    var dynamicTypeSize: DynamicTypeSize? {
        switch self {
        case .system: nil
        case .small: .small
        case .medium: .large
        case .large: .xxLarge
        case .extraLarge: .accessibility1
        }
    }

    var contentSizeCategory: UIContentSizeCategory {
        switch self {
        case .system: .unspecified
        case .small: .small
        case .medium: .large
        case .large: .extraExtraLarge
        case .extraLarge: .accessibilityMedium
        }
    }
}

enum AppearanceKey {
    static let theme = "appearance.theme"
    static let font = "appearance.font"
    static let textSize = "appearance.textSize"
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension EnvironmentValues {
    @Entry var appTheme: AppTheme = .standard
}

/// Wendet die gewählte Darstellung auf die ganze App an.
struct AppearanceModifier: ViewModifier {
    @AppStorage(AppearanceKey.theme) private var theme = AppTheme.standard
    @AppStorage(AppearanceKey.font) private var font = AppFont.standard
    @AppStorage(AppearanceKey.textSize) private var textSize = AppTextSize.system

    func body(content: Content) -> some View {
        content
            .environment(\.appTheme, theme)
            .tint(theme.accent)
            .fontDesign(font.design)
            .transformEnvironment(\.dynamicTypeSize) { if let size = textSize.dynamicTypeSize { $0 = size } }
            .preferredColorScheme(theme.colorScheme)
            .onChange(of: [font.rawValue, textSize.rawValue], initial: true) {
                NavigationTitleStyle.apply(font: font, textSize: textSize)
            }
    }
}

/// Titel in der Navigationsleiste zeichnet UIKit, sie übernehmen die SwiftUI-Schrift nicht von selbst.
@MainActor
enum NavigationTitleStyle {
    static func apply(font: AppFont, textSize: AppTextSize) {
        let isDefault = font == .standard && textSize == .system
        let large = isDefault ? nil : [NSAttributedString.Key.font: AppFontBuilder.uiFont(.largeTitle, .bold, font, textSize)]
        let inline = isDefault ? nil : [NSAttributedString.Key.font: AppFontBuilder.uiFont(.headline, .semibold, font, textSize)]
        func set(_ bar: UINavigationBar) {
            bar.largeTitleTextAttributes = large
            bar.titleTextAttributes = inline
        }
        set(UINavigationBar.appearance())
        // Schon sichtbare Leisten lesen die Vorgabe nicht neu ein.
        func visit(_ view: UIView) {
            if let bar = view as? UINavigationBar { set(bar) }
            view.subviews.forEach(visit)
        }
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .forEach(visit)
    }
}

enum AppFontBuilder {
    static func uiFont(_ style: UIFont.TextStyle, _ weight: UIFont.Weight, _ font: AppFont, _ textSize: AppTextSize) -> UIFont {
        let traits = textSize == .system ? nil : UITraitCollection(preferredContentSizeCategory: textSize.contentSizeCategory)
        let size = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style, compatibleWith: traits).pointSize
        let descriptor = UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        return UIFont(descriptor: descriptor.withDesign(font.systemDesign) ?? descriptor, size: size)
    }
}

/// Liste in den Farben des Themas.
struct ThemedList<Content: View>: View {
    @Environment(\.appTheme) private var theme
    var image: UIImage?
    @ViewBuilder let content: Content

    var body: some View {
        if let image {
            // Jede Zeile als eigene, umrandete Karte, damit sie sich vom Bild abhebt.
            List { content.listRowBackground(CardBackground()).listRowSeparator(.hidden) }
                .listRowSpacing(10)
                .themedBackground(theme, image: image)
        } else {
            List { content.listRowBackground(theme.row) }.themedBackground(theme)
        }
    }
}

/// Deckende Fläche mit Rand in der Akzentfarbe, lesbar auf jedem Hintergrundbild.
struct CardBackground: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(theme.row ?? Color(.secondarySystemGroupedBackground))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent, lineWidth: 1.5) }
    }
}

/// Formular in den Farben des Themas.
struct ThemedForm<Content: View>: View {
    @Environment(\.appTheme) private var theme
    @ViewBuilder let content: Content

    var body: some View {
        Form { content.listRowBackground(theme.row) }.themedBackground(theme)
    }
}

extension View {
    func themedBackground(_ theme: AppTheme, image: UIImage? = nil) -> some View {
        scrollContentBackground(theme.background == nil && image == nil ? .automatic : .hidden)
            .background {
                if let image {
                    let base = theme.background ?? Color(.systemGroupedBackground)
                    Color.clear
                        .overlay { Image(uiImage: image).resizable().scaledToFill() }
                        // Bild gedämpft, oben stärker wegen Uhrzeit und Statusleiste.
                        .overlay {
                            LinearGradient(stops: [
                                .init(color: base.opacity(0.7), location: 0),
                                .init(color: base.opacity(0.35), location: 0.15),
                                .init(color: base.opacity(0.25), location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                        }
                        .clipped()
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                } else {
                    theme.background?.ignoresSafeArea()
                }
            }
    }
}
