import SwiftUI

// The palette from the Figma Make design, kept but used more sparingly:
// one accent (apple red) for actions, olive for "done", cream for highlights.
extension Color {
    static let apple = Color(hex: 0xE52B00)
    static let appleDeep = Color(hex: 0xB81F00)
    static let olive = Color(hex: 0x68752D)
    static let cream = Color(hex: 0xFFE8AE)
    static let creamSoft = Color(hex: 0xFFF6DF)
    static let brown = Color(hex: 0x87472F)
    static let ink = Color(hex: 0x34251F)
    static let paper = Color(hex: 0xFFFAF0)
    static let line = Color(hex: 0xEFE0C0)

    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

extension LessonStatus {
    var color: Color {
        switch self {
        case .notStarted: .secondary
        case .inProgress: .apple
        case .completed: .olive
        case .partial: .brown
        }
    }
}

// MARK: - Reusable pieces

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
    }
}

struct Pill: View {
    let text: String
    var symbol: String? = nil
    var color: Color = .ink
    var body: some View {
        Label {
            Text(text)
        } icon: {
            if let symbol { Image(systemName: symbol) }
        }
        .labelStyle(.titleAndIcon)
        .font(.caption.weight(.bold))
        .foregroundStyle(color)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(color.opacity(0.12), in: Capsule())
    }
}

struct StatusBadge: View {
    let status: LessonStatus
    var body: some View { Pill(text: status.short, symbol: status.symbol, color: status.color) }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(.white)
            .background(isEnabled ? Color.apple : Color.secondary.opacity(0.4),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

struct AvatarButton: View {
    let profile: Profile
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(profile.initials)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Color.brown)
                .frame(width: 36, height: 36)
                .background(Color.cream, in: Circle())
        }
        .accessibilityLabel("Account")
    }
}

/// Inline error text under forms.
struct ErrorText: View {
    let message: String?
    var body: some View {
        if let message, !message.isEmpty {
            Label(message, systemImage: "exclamationmark.circle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.appleDeep)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
        }
    }
}

/// A thin progress bar for "X of Y lessons done".
struct ProgressStrip: View {
    let done: Int
    let total: Int
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.line)
                Capsule().fill(Color.olive)
                    .frame(width: total == 0 ? 0 : geo.size.width * CGFloat(done) / CGFloat(total))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("\(done) of \(total) lessons done")
    }
}

extension View {
    /// Warm paper background behind lists and scroll views.
    func paperBackground() -> some View {
        scrollContentBackground(.hidden).background(Color.paper.ignoresSafeArea())
    }
}
