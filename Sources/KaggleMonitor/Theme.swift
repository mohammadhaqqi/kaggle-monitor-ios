import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Same palette as the Windows app: running green, queued orange, finished blue, stopped red.
enum Theme {
    static let bg = Color(hex: 0x0E121A)
    static let card = Color(hex: 0x181D27)
    static let line = Color(hex: 0x2A3242)
    static let kaggle = Color(hex: 0x20BEFF)
    static let run = Color(hex: 0x3DDC84)
    static let queue = Color(hex: 0xFF9F43)
    static let done = Color(hex: 0x6AA2FF)
    static let fail = Color(hex: 0xFF7070)
    static let warn = Color(hex: 0xFFC04A)
    static let muted = Color(hex: 0x9AA6B8)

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
