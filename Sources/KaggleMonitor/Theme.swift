import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// A colour that follows the light / dark appearance of the phone (or the theme chosen in Settings).
    init(light: UInt32, dark: UInt32) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { trait in
            let h = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((h >> 16) & 0xFF) / 255,
                green: CGFloat((h >> 8) & 0xFF) / 255,
                blue: CGFloat(h & 0xFF) / 255,
                alpha: 1
            )
        })
        #else
        self.init(hex: dark)
        #endif
    }
}

/// Running green, queued orange, finished blue, stopped red. Each has a darker variant for the light theme
/// so text stays readable on white.
enum Theme {
    static let bg = Color(light: 0xF2F4F8, dark: 0x0E121A)
    static let card = Color(light: 0xFFFFFF, dark: 0x181D27)
    static let line = Color(light: 0xD9DFE8, dark: 0x2A3242)
    static let kaggle = Color(light: 0x0A84C1, dark: 0x20BEFF)
    static let run = Color(light: 0x168A4A, dark: 0x3DDC84)
    static let queue = Color(light: 0xD96A00, dark: 0xFF9F43)
    static let done = Color(light: 0x2F63D6, dark: 0x6AA2FF)
    static let fail = Color(light: 0xD13434, dark: 0xFF7070)
    static let warn = Color(light: 0xB87300, dark: 0xFFC04A)
    static let muted = Color(light: 0x5B6678, dark: 0x9AA6B8)
    static let tpu = Color(light: 0x7A5BC4, dark: 0xB29CF0)

    static func quotaColor(left: Double) -> Color {
        left < 2 ? fail : (left < 6 ? warn : kaggle)
    }

    static func statusColor(_ k: KernelInfo) -> Color {
        if Status.isStaleQueued(k) { return muted }
        switch k.status {
        case "RUNNING": return run
        case "QUEUED", "NEW_SCRIPT": return queue
        case "COMPLETE": return done
        case "ERROR": return fail
        default: return muted
        }
    }
}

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

/// An account name that is blurred while names are hidden.
struct NameText: View {
    let name: String
    let hidden: Bool

    var body: some View {
        Text(name)
            .lineLimit(1)
            .blur(radius: hidden ? 6 : 0)
            .animation(.easeOut(duration: 0.15), value: hidden)
    }
}
