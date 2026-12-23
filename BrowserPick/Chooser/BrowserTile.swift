import BrowserPickCore
import SwiftUI

extension Browser {
    /// The name on a picker tile: the vendor prefix dropped ("Google Chrome" → "Chrome") so it fits.
    /// The full name stays in the tooltip and the VoiceOver label.
    var tileName: String {
        for prefix in ["Google ", "Microsoft ", "Mozilla "] where displayName.hasPrefix(prefix) && displayName.count > prefix.count + 2 {
            return String(displayName.dropFirst(prefix.count))
        }
        if displayName.hasSuffix(" Browser"), displayName.count > 10 { return String(displayName.dropLast(8)) }
        return displayName
    }
}

/// Horizontal row of browsers, wrapping to a grid above six.
struct BrowserGrid: View {
    let model: ChooserModel
    let controller: ChooserController

    /// Names longer than this wrap onto a second line; every tile then reserves two lines so the row stays even.
    private var twoLineNames: Bool { model.browsers.contains { $0.tileName.count > 12 } }

    var body: some View {
        if model.browsers.isEmpty {
            EmptyStateView(
                symbol: "safari",
                title: "No browsers to show",
                message: "Every browser is hidden. Show one in Settings › Browsers.",
                secondarySymbol: "eye.slash"
            )
            .frame(height: 180)
        } else {
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(ChooserMetrics.tileWidth), spacing: ChooserMetrics.tileSpacing), count: model.columns),
                spacing: ChooserMetrics.tileSpacing
            ) {
                ForEach(Array(model.browsers.enumerated()), id: \.element.id) { index, browser in
                    BrowserTile(
                        browser: browser,
                        index: index,
                        isSelected: model.selection == index,
                        isFallback: model.fallbackID == browser.id,
                        showsOptions: model.optionsFor == browser.id,
                        twoLineName: twoLineNames,
                        controller: controller,
                        model: model
                    )
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct BrowserTile: View {
    let browser: Browser
    let index: Int
    let isSelected: Bool
    let isFallback: Bool
    let showsOptions: Bool
    var twoLineName = false
    let controller: ChooserController
    let model: ChooserModel

    @State private var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast

    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        Button {
            if NSEvent.modifierFlags.contains(.option) {
                controller.toggleOptions(for: browser.id)
            } else {
                controller.choose(index)
            }
        } label: {
            VStack(spacing: 7) {
                Image(nsImage: browser.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: ChooserMetrics.icon, height: ChooserMetrics.icon)
                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if isFallback {
                        Circle()
                            .fill(Tokens.brandGradient)
                            .frame(width: 5, height: 5)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                            .help("Fallback browser: Return and auto-open use it")
                    }
                    Text(browser.tileName)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(twoLineName ? 2 : 1)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
                .frame(height: twoLineName ? 30 : nil, alignment: .top)
            }
            .padding(.top, 12)
            .padding(.bottom, 9)
            .frame(width: ChooserMetrics.tileWidth)
            .background(shape.fill(background))
            .overlay(shape.strokeBorder(ring, lineWidth: isSelected ? 1.5 : 1))
            .overlay(alignment: .topTrailing) {
                if index < 9 {
                    Keycap(text: "\(index + 1)")
                        .padding(5)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(PressScaleStyle(scale: 0.96))
        .onHover { hovering = $0 }
        .motionAware(Tokens.Motion.hover, value: hovering)
        .motionAware(Tokens.Motion.hover, value: isSelected)
        .onLongPressGesture(minimumDuration: 0.45) { controller.toggleOptions(for: browser.id) }
        .contextMenu { BrowserActions(browser: browser, index: index, model: model, controller: controller) }
        .help(helpText)
        .accessibilityLabel(browser.displayName)
        .accessibilityIdentifier("chooser.tile.\(index)")
        .accessibilityHint("Opens the link in \(browser.displayName). Keyboard shortcut \(index + 1).")
        .accessibilityValue(isFallback ? "Fallback browser" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: "More options") { controller.toggleOptions(for: browser.id) }
    }

    private var helpText: String {
        var text = String(localized: "Open in \(browser.displayName)")
        if index < 9 { text += " (\(index + 1))" }
        text += String(localized: " — ⌥-click or right-click for more")
        return text
    }

    private var background: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Color.accentColor.opacity(0.16)) }
        if showsOptions || hovering { return AnyShapeStyle(.primary.opacity(0.07)) }
        return AnyShapeStyle(.clear)
    }

    private var ring: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Color.accentColor.opacity(contrast == .increased ? 1 : 0.6)) }
        if showsOptions { return AnyShapeStyle(.primary.opacity(0.12)) }
        return AnyShapeStyle(.clear)
    }
}

/// Secondary actions shared by the context menu and the options card.
struct BrowserActions: View {
    let browser: Browser
    let index: Int
    let model: ChooserModel
    let controller: ChooserController

    var body: some View {
        Button("Open in \(browser.displayName)") { controller.choose(index) }
        if browser.supportsPrivate {
            Button("Open in \(browser.privateLabel) Window") { controller.choose(index, privateWindow: true) }
        }
        let profiles = AppModel.shared.profiles.profiles(for: browser.id)
        if !profiles.isEmpty {
            Menu("Open in Profile") {
                ForEach(profiles) { profile in
                    Button(profile.name) { controller.choose(index, profile: profile) }
                }
            }
        } else if browser.supportsProfiles {
            Button("Show \(browser.displayName) Profiles…") { controller.requestProfiles(for: browser) }
        }
        Divider()
        Button("Copy Link") { controller.copy(clean: false) }
        Button("Copy Link Without Trackers") { controller.copy(clean: true) }
        if let url = model.primary?.url {
            ShareLink(item: url) { Text("Share…") }
        }
    }
}

/// Inline section under the grid with private-window, profile, copy and share actions.
struct BrowserOptionsSection: View {
    let browser: Browser
    let model: ChooserModel
    let controller: ChooserController

    private var index: Int { model.browsers.firstIndex(of: browser) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(nsImage: browser.icon).resizable().interpolation(.high).frame(width: 18, height: 18)
                Text(browser.displayName).font(.headline)
                Spacer()
                Button {
                    controller.toggleOptions(for: browser.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(.primary.opacity(0.07)))
                        .hitPadding(6)
                }
                .buttonStyle(PressScaleStyle())
                .padding(-6)
                .help("Close options (esc)")
                .accessibilityLabel("Close options")
            }
            FlowButtons(browser: browser, index: index, model: model, controller: controller)
            let profiles = AppModel.shared.profiles.profiles(for: browser.id)
            if !profiles.isEmpty {
                Text("Profiles").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(profiles) { profile in
                            Button {
                                controller.choose(index, profile: profile)
                            } label: {
                                HStack(spacing: 6) {
                                    Circle().fill(Color(hex: profile.colorHex) ?? .accentColor).frame(width: 9, height: 9)
                                    Text(profile.name).lineLimit(1)
                                }
                            }
                            .buttonStyle(ChipButtonStyle())
                            .help("Open in the “\(profile.name)” profile")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, ChooserMetrics.horizontalPadding)
        .padding(.vertical, 12)
    }
}

private struct FlowButtons: View {
    let browser: Browser
    let index: Int
    let model: ChooserModel
    let controller: ChooserController

    var body: some View {
        HStack(spacing: 6) {
            if browser.supportsPrivate {
                Button {
                    controller.choose(index, privateWindow: true)
                } label: {
                    Label("\(browser.privateLabel) Window", systemImage: "eye.slash")
                }
                .buttonStyle(ChipButtonStyle(prominent: true))
                .help("Open in a new \(browser.privateLabel) window (⇧⏎)")
            }
            if browser.supportsProfiles, AppModel.shared.profiles.profiles(for: browser.id).isEmpty {
                Button {
                    controller.requestProfiles(for: browser)
                } label: {
                    Label("Profiles…", systemImage: "person.2")
                }
                .buttonStyle(ChipButtonStyle())
                .help("Let BrowserPick read \(browser.displayName)'s profile names")
            }
            Button {
                controller.copy(clean: false)
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .buttonStyle(ChipButtonStyle())
            .help("Copy link (⌘C)")
            if let url = model.primary?.url {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(ChipButtonStyle())
                .help("Share with the system share sheet")
            }
        }
    }
}

/// Capsule button used inside the glass panel (glass-on-glass buttons are avoided on purpose).
struct ChipButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration, prominent: prominent)
    }

    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.callout.weight(.medium))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Capsule().fill(fill))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.spring(response: 0.15, dampingFraction: 0.8), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }

        private var fill: AnyShapeStyle {
            if prominent {
                return AnyShapeStyle(Color.accentColor.opacity(hovering || configuration.isPressed ? 0.85 : 1))
            }
            return AnyShapeStyle(.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.11 : 0.07))
        }
    }
}

extension Color {
    init?(hex: String?) {
        guard var text = hex?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
