import SwiftUI

enum AppTab: Hashable {
    case books, settings
}

/// Die beiden Hauptbereiche mit der unteren Menüleiste.
struct RootView: View {
    @State private var tab = AppTab.books

    var body: some View {
        TabView(selection: $tab) {
            Tab("Hörbücher", systemImage: "headphones", value: AppTab.books) {
                BookListView { tab = .settings }
            }
            Tab("Einstellungen", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
    }
}
