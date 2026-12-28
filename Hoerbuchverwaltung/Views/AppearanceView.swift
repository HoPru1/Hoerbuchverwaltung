import SwiftUI

/// Farben, Schriftart und Schriftgröße. Jede Auswahl wirkt sofort in der ganzen App.
struct AppearanceView: View {
    @AppStorage(AppearanceKey.theme) private var theme = AppTheme.standard
    @AppStorage(AppearanceKey.font) private var font = AppFont.standard
    @AppStorage(AppearanceKey.textSize) private var textSize = AppTextSize.system

    @State private var background = StartBackground.shared
    @State private var searchesImage = false
    @State private var errorText: String?

    var body: some View {
        ThemedForm {
            Section {
                ForEach(AppTheme.allCases) { option in
                    row(isSelected: option == theme) { theme = option } label: {
                        Swatch(theme: option)
                        Text(option.title)
                    }
                }
            } header: {
                Text("Farben")
            } footer: {
                Text("„Standard“ folgt dem Hell- und Dunkelmodus deines Geräts.")
            }
            backgroundSection
            Section("Schriftart") {
                ForEach(AppFont.allCases) { option in
                    row(isSelected: option == font) { font = option } label: {
                        // Feste UIFont, denn über fontDesign gewinnt immer die Schrift der App.
                        Text(option.title).font(Font(AppFontBuilder.uiFont(.body, .regular, option, textSize)))
                    }
                }
            }
            Section("Schriftgröße") {
                ForEach(AppTextSize.allCases) { option in
                    row(isSelected: option == textSize) { textSize = option } label: { Text(option.title) }
                }
            }
        }
        .navigationTitle("Darstellung")
        .sheet(isPresented: $searchesImage) {
            // Der Suchtext ist nur ein Anfang und lässt sich im Browserfenster ändern.
            ImageSearchView(query: "Bücher Wallpaper", maxSide: 2800, recommendedSide: 1000) { result in
                change { try background.set(result.photo) }
            }
        }
        .alert("Fehler", isPresented: $errorText.isPresent) {
            Button("OK") {}
        } message: { Text(errorText ?? "") }
    }

    private var backgroundSection: some View {
        Section("Hintergrundbild der Startseite") {
            if let image = background.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 200)
                    .clipShape(.rect(cornerRadius: 12))
                    .accessibilityLabel("Aktuelles Hintergrundbild")
            }
            Button(background.image == nil ? "Bild im Internet suchen" : "Anderes Bild suchen", systemImage: "globe") {
                searchesImage = true
            }
            if background.image != nil {
                Button("Hintergrundbild entfernen", systemImage: "trash", role: .destructive) {
                    change { try background.remove() }
                }
            }
        }
    }

    private func change(_ action: () throws -> Void) {
        do { try action() } catch { errorText = error.localizedDescription }
    }

    private func row(isSelected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                label().foregroundStyle(Color.primary)
                Spacer()
                if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct Swatch: View {
    let theme: AppTheme

    var body: some View {
        HStack(spacing: 0) {
            theme.background ?? Color(.systemGroupedBackground)
            theme.row ?? Color(.secondarySystemGroupedBackground)
            theme.accent
        }
        .frame(width: 60, height: 26)
        .clipShape(.rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.5)) }
        .accessibilityHidden(true)
    }
}
