import SwiftUI

/// Applies the theme chosen in Settings (System, Light or Dark) and the accent colour.
struct Themed: ViewModifier {
    @EnvironmentObject var m: Monitor

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(m.settings.appearance.scheme)
            .tint(Theme.kaggle)
    }
}

extension View {
    func themed() -> some View { modifier(Themed()) }
}
