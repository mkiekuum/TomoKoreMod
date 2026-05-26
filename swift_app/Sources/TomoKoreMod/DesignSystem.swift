import AppKit
import SwiftUI

struct AppSpacing {
    static let xsmall: CGFloat = 4
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let xlarge: CGFloat = 24
    static let xxlarge: CGFloat = 32
}

struct AppRadius {
    static let small: CGFloat = 6
    static let medium: CGFloat = 8
    static let card: CGFloat = 14
    static let panel: CGFloat = 16
    static let capsule: CGFloat = 999
}

struct AppShadow {
    static let color = Color.black.opacity(0.05)
    static let radius: CGFloat = 6
    static let y: CGFloat = 1
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xff) / 255.0,
            green: Double((hex >> 8) & 0xff) / 255.0,
            blue: Double(hex & 0xff) / 255.0
        )
    }
}

struct AppTheme {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x101418) : Color(hex: 0xF4F6F8)
    }

    static func sidebar(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x171C23) : Color(hex: 0xEEF1F4)
    }

    static func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x1B2028) : Color.white
    }

    static func recessed(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x151A21) : Color(hex: 0xF8FAFC)
    }

    static func thumbnailBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x20242B) : Color(hex: 0xF4F6F8)
    }

    static func border(_ scheme: ColorScheme, opacity: Double = 0.08) -> Color {
        scheme == .dark ? Color.white.opacity(opacity) : Color.black.opacity(opacity)
    }

    static func selectedFill(_ scheme: ColorScheme) -> Color {
        Color.accentColor.opacity(scheme == .dark ? 0.18 : 0.12)
    }
}

struct AdaptiveGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let radius: CGFloat
    let tint: Color
    let strokeOpacity: Double

    func body(content: Content) -> some View {
        content
            .background(AppTheme.card(colorScheme))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(AppTheme.border(colorScheme, opacity: strokeOpacity), lineWidth: 1)
            }
            .shadow(color: colorScheme == .dark ? Color.clear : AppShadow.color, radius: AppShadow.radius, x: 0, y: AppShadow.y)
    }
}

extension View {
    func appGlassCard(radius: CGFloat = AppRadius.card, tint: Color = .white, strokeOpacity: Double = 0.08) -> some View {
        modifier(AdaptiveGlassModifier(radius: radius, tint: tint, strokeOpacity: strokeOpacity))
    }
}

struct LayeredGlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        AppTheme.background(colorScheme)
            .ignoresSafeArea()
    }
}

struct GlassCard<Content: View>: View {
    let title: String?
    let systemImage: String?
    let tint: Color
    @ViewBuilder let content: Content

    init(
        title: String? = nil,
        systemImage: String? = nil,
        tint: Color = .white,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.medium) {
            if let title {
                SectionHeader(title: title, systemImage: systemImage)
            }
            content
        }
        .padding(AppSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appGlassCard()
    }
}

struct GlassButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    var prominent = false
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, prominent ? AppSpacing.large : AppSpacing.medium)
            .padding(.vertical, prominent ? AppSpacing.medium : AppSpacing.small)
            .background(prominent ? tint.opacity(configuration.isPressed ? 0.78 : 0.94) : AppTheme.recessed(colorScheme))
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                    .strokeBorder(AppTheme.border(colorScheme), lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.86 : 1.0)
    }
}

struct SectionHeader: View {
    let title: String
    let systemImage: String?
    var subtitle: String?

    init(title: String, systemImage: String? = nil, subtitle: String? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.subtitle = subtitle
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.medium) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 20)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                Text(title)
                    .font(.headline)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color

    init(text: String, color: Color = .secondary) {
        self.text = text
        self.color = color
    }

    init(status: QueueStatus) {
        self.text = Localization.t(status.rawValue)
        switch status {
        case .queued: self.color = .secondary
        case .running: self.color = .blue
        case .success: self.color = .green
        case .failed: self.color = .red
        case .skipped: self.color = .orange
        }
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, AppSpacing.medium)
            .padding(.vertical, AppSpacing.xsmall)
            .background(color.opacity(0.10))
            .clipShape(Capsule())
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

struct FileTypeBadge: View {
    let text: String

    init(_ fileType: FileType) {
        self.text = Localization.t(fileType.displayName)
    }

    init(text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, AppSpacing.medium)
            .padding(.vertical, AppSpacing.xsmall)
            .background(Color.accentColor.opacity(0.10))
            .clipShape(Capsule())
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
    }
}

struct PrimaryActionButton: View {
    let title: String
    let systemImage: String
    var isDisabled = false
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(width: 220)
        }
        .buttonStyle(GlassButtonStyle(prominent: true, tint: tint))
        .controlSize(.large)
        .disabled(isDisabled)
    }
}

struct IconGlassButton: View {
    let systemImage: String
    let help: String
    var role: ButtonRole?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: systemImage)
                .frame(width: 18, height: 18)
        }
        .buttonStyle(GlassButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

struct EmptyGlassState: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: AppSpacing.small) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
