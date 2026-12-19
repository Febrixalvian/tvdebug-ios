import SwiftUI

extension Color {
    static let bg = Color(red: 0.05, green: 0.05, blue: 0.07)
    static let card = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let cardHigh = Color(red: 0.17, green: 0.17, blue: 0.18)
    static let accentBlue = Color(red: 0.22, green: 0.45, blue: 0.93)
    static let danger = Color(red: 0.89, green: 0.27, blue: 0.32)
    static let okGreen = Color(red: 0.20, green: 0.62, blue: 0.30)
}

struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardStyle(padding: padding)) }
}

enum PillKind { case primary, neutral, danger }

struct PillButton: View {
    let title: String
    let systemImage: String
    var kind: PillKind = .neutral
    var disabled: Bool = false
    let action: () -> Void

    private var fill: Color {
        switch kind {
        case .primary: return .accentBlue
        case .neutral: return .card
        case .danger: return Color.danger.opacity(0.22)
        }
    }

    private var textColor: Color {
        kind == .danger ? .danger : .white
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                Text(title).fontWeight(.semibold)
            }
            .font(.title3)
            .foregroundColor(textColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(fill, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

struct QuickActionTile: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentBlue
    var highlighted: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundColor(tint)
                    .frame(width: 60, height: 60)
                    .background(tint.opacity(highlighted ? 0.35 : 0.16),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(tint == .danger ? .danger : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.footnote.weight(.bold))
            .tracking(1.5)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatusPill: View {
    let status: DeviceStatus

    private var label: String {
        switch status {
        case .online: return "ONLINE"
        case .offline: return "OFFLINE"
        case .checking: return "MENGHUBUNGKAN"
        case .disconnected: return "TERPUTUS"
        case .unknown: return "—"
        }
    }

    private var color: Color {
        switch status {
        case .online: return .okGreen
        case .offline: return .danger
        default: return .gray
        }
    }

    var body: some View {
        Text(label)
            .font(.subheadline.weight(.bold))
            .foregroundColor(color)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(color.opacity(0.18), in: Capsule())
    }
}

struct EmptyState: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}
