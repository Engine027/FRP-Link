import SwiftUI

// The standalone command-line SDK ships the State wrapper but not the same-named macro.
typealias ViewState<Value> = SwiftUI.State<Value>

extension Color {
    static let link = Color(light: 0x4E59D5, dark: 0x929BFF)
    static let action = Color(light: 0x4E59D5, dark: 0x535ED9)
    static let workspace = Color(light: 0xFAFBFE, dark: 0x1B1D24)
    static let panel = Color(light: 0xFFFFFF, dark: 0x252730)
    static let rail = Color(light: 0xF0F2F8, dark: 0x21232C)
    static let ink = Color(light: 0x1C2340, dark: 0xEFF1FF)
    static let subtle = Color(light: 0x68718B, dark: 0xACB3C9)
    static let rule = Color(light: 0xE2E6F0, dark: 0x383C49)
    static let mintInk = Color(light: 0x09876F, dark: 0x59D8B6)

    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
                           blue: Double(rgb & 255) / 255, alpha: 1)
        })
    }
}

struct ActionStyle: ButtonStyle {
    var primary = true
    var large = false
    var destructive = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let base = destructive ? Color.red : Color.action
        return configuration.label
            .font(.system(size: large ? 14 : 13, weight: .semibold))
            .foregroundStyle(primary ? Color.white : Color.ink)
            .padding(.horizontal, large ? 22 : 15).frame(height: large ? 41 : 34)
            .background(primary ? base : Color.panel, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(primary ? Color.clear : .rule, lineWidth: 1))
            .contentShape(Rectangle()).opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.46)
    }
}

struct IconButton: View {
    let icon: String
    let hint: String
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .frame(width: 26, height: 26)
                .foregroundStyle(hover ? Color.link : .subtle)
                .background(hover ? Color.link.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(hint).accessibilityLabel(hint).onHover { hover = $0 }
    }
}

extension View {
    func card(_ radius: CGFloat = 15) -> some View {
        background(Color.panel, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.rule, lineWidth: 1))
    }
}

extension Phase {
    var tint: Color {
        switch self {
        case .offline: return .subtle
        case .online: return .mintInk
        case .failed: return .red
        case .starting, .stopping, .reconnecting: return .orange
        }
    }
}

struct StatusBadge: View {
    let phase: Phase
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(phase.tint).frame(width: 7, height: 7)
            Text(phase.title).font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(phase.tint).padding(.horizontal, 11).frame(height: 26)
        .background(phase.tint.opacity(0.09), in: Capsule())
    }
}
