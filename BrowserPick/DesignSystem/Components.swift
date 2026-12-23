import SwiftUI

/// ✓ Default / ✗ Not default pill.
struct DefaultStatusBadge: View {
    let isDefault: Bool
    var compact = false

    var body: some View {
        Label {
            Text(isDefault ? "Default browser" : "Not the default browser")
        } icon: {
            Image(systemName: isDefault ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(isDefault ? .green : .orange)
        }
        .font(compact ? .caption.weight(.semibold) : .callout.weight(.semibold))
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.vertical, compact ? 4 : 6)
        .background(.quaternary.opacity(0.6), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isDefault ? "BrowserPick is the default browser" : "BrowserPick is not the default browser")
    }
}

/// Keyboard hint badge ("1", "⏎").
struct Keycap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(minWidth: 16, minHeight: 16)
            .padding(.horizontal, 3)
            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(.primary.opacity(0.1), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// Empty state built from SF Symbols.
struct EmptyStateView: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var secondarySymbol: String?

    var body: some View {
        VStack(spacing: Tokens.Spacing.m) {
            ZStack {
                Circle()
                    .fill(Tokens.brandGradient.opacity(0.14))
                    .frame(width: 88, height: 88)
                Image(systemName: symbol)
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(Tokens.brandGradient)
                if let secondarySymbol {
                    Image(systemName: secondarySymbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .offset(x: 32, y: 30)
                }
            }
            .accessibilityHidden(true)
            Text(title).font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .padding(Tokens.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A rounded settings card used across Settings and Onboarding.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) { content }
            .padding(Tokens.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
    }
}

/// App icon rendered from the bundle.
struct AppIconView: View {
    var size: CGFloat = 96

    /// Rasterised once; some small representations of a Liquid Glass icon render empty when scaled directly.
    private static let image = BrowserDiscovery.rasterize(NSApp.applicationIconImage ?? NSImage(), points: 128)

    var body: some View {
        Image(nsImage: Self.image)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Small permission row: green check for things BrowserPick uses, shield for things it never touches.
struct PermissionRow: View {
    enum Style { case uses, never, optional }
    let style: Style
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.m) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .font(.body.weight(.semibold))
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(style == .never ? .regular : .medium))
                    .foregroundStyle(style == .never ? .secondary : .primary)
                if let detail {
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(Text(accessibilityPrefix))\(Text(title))"))
    }

    private var symbol: String {
        switch style {
        case .uses: "checkmark.circle.fill"
        case .never: "shield.lefthalf.filled"
        case .optional: "circle.dashed"
        }
    }

    private var color: Color {
        switch style {
        case .uses: .green
        case .never: .secondary
        case .optional: .orange
        }
    }

    private var accessibilityPrefix: String {
        switch style {
        case .uses: String(localized: "Uses: ")
        case .never: String(localized: "Never uses: ")
        case .optional: String(localized: "Optional: ")
        }
    }
}
