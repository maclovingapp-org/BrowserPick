import BrowserPickCore
import SwiftUI

/// Layout constants for the chooser panel.
enum ChooserMetrics {
    static let tileWidth: CGFloat = 88
    static let tileSpacing: CGFloat = 4
    static let icon: CGFloat = 52
    static let horizontalPadding: CGFloat = 18
    static let minWidth: CGFloat = 380
}

/// Root of the chooser panel. The panel itself is one glass surface (see `ChooserPanel`); this view
/// stacks the sections inside it, separated by hairlines, and reports its size so the panel follows.
struct ChooserRootView: View {
    let model: ChooserModel
    unowned let controller: ChooserController

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                ChooserHeader(model: model, controller: controller)
                switch model.page {
                case .browsers:
                    BrowserGrid(model: model, controller: controller)
                case .shortcuts:
                    ShortcutsLegend()
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, ChooserMetrics.horizontalPadding)
            .padding(.top, 16)
            .padding(.bottom, 14)

            if model.page == .browsers, let browser = model.optionsBrowser {
                Hairline()
                BrowserOptionsSection(browser: browser, model: model, controller: controller)
                    .transition(.opacity)
            }
            if model.page == .browsers, model.rememberExpanded {
                Hairline()
                RememberSection(model: model)
                    .transition(.opacity)
            }
            Hairline()
            ChooserFooter(model: model)
        }
        .frame(width: panelWidth)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) { CopiedToast(message: model.copiedMessage) }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { controller.contentSizeChanged($0) }
        .motionAware(Tokens.Motion.morph, value: model.optionsFor)
        .motionAware(Tokens.Motion.morph, value: model.rememberExpanded)
        .motionAware(Tokens.Motion.morph, value: model.page)
        .motionAware(Tokens.Motion.hover, value: model.copiedMessage)
        .onHover { controller.setHovering($0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chooser.panel")
        .onDrop(of: [.url, .fileURL, .plainText], isTargeted: nil) { providers in
            DropSupport.loadURLs(from: providers) { urls in AppModel.shared.router.handleDropped(urls) }
            return true
        }
    }

    private var panelWidth: CGFloat {
        let columns = CGFloat(max(model.columns, 3))
        let grid = columns * ChooserMetrics.tileWidth + (columns - 1) * ChooserMetrics.tileSpacing
        return max(ChooserMetrics.minWidth, grid + ChooserMetrics.horizontalPadding * 2)
    }
}

/// A one-pixel separator that reads on glass in light and dark mode.
struct Hairline: View {
    @Environment(\.displayScale) private var scale

    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.09))
            .frame(height: 1 / max(scale, 1))
            .accessibilityHidden(true)
    }
}

// MARK: - Header

private struct ChooserHeader: View {
    let model: ChooserModel
    let controller: ChooserController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                // Close sits on the leading edge, where macOS puts window controls (HIG › Windows).
                HeaderIconButton(symbol: "xmark", help: "Close without opening (esc)", label: "Close") {
                    controller.dismiss()
                }
                .accessibilityIdentifier("chooser.close")
                .debugFrame("chooser.close")
                .padding(.leading, -4)
                SourceBadge(source: model.source)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(model.primary?.host ?? "")
                            .font(.title3.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if model.links.count > 1 {
                            Text("\(model.links.count) links")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.tint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(.tint.opacity(0.15), in: Capsule())
                                .accessibilityLabel("\(model.links.count) links will open")
                        }
                    }
                    Text(model.primary?.url.absoluteString ?? "")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(model.links.map(\.url.absoluteString).joined(separator: "\n"))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    if let seconds = model.countdownSeconds {
                        CountdownRing(progress: model.countdownProgress, seconds: seconds, paused: model.isHovering)
                    }
                    HeaderIconButton(
                        symbol: "questionmark",
                        isOn: model.page == .shortcuts,
                        help: model.page == .shortcuts ? "Back to browsers (?)" : "Keyboard shortcuts (?)",
                        label: model.page == .shortcuts ? "Show browsers" : "Show keyboard shortcuts"
                    ) {
                        model.page = model.page == .shortcuts ? .browsers : .shortcuts
                    }
                    .accessibilityIdentifier("chooser.shortcuts")
                    .debugFrame("chooser.shortcuts")
                }
            }

            if hasDetails {
                VStack(alignment: .leading, spacing: 6) {
                    if let cleaning = model.primary?.cleaning, cleaning.changed {
                        CleaningBadge(cleaning: cleaning) { controller.undoCleaning() }
                    }
                    if let notice = model.notice {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var hasDetails: Bool {
        (model.primary?.cleaning?.changed ?? false) || model.notice != nil
    }
}

/// The app the link came from (its icon, with a small link glyph), or a plain link glyph.
private struct SourceBadge: View {
    let source: SourceApp?

    var body: some View {
        Group {
            if let icon = source?.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 36, height: 36)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "link")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 17, height: 17)
                            .background(Circle().fill(Color.accentColor))
                            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                            .offset(x: 3, y: 3)
                    }
                    .help("From \(source?.name ?? "")")
            } else {
                Image(systemName: "link")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 36, height: 36)
                    .background(.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(source.map { "From \($0.name)" } ?? String(localized: "Link"))
    }
}

/// Small circular icon button for the header (shortcuts, close).
private struct HeaderIconButton: View {
    let symbol: String
    var isOn = false
    let help: LocalizedStringKey
    let label: LocalizedStringKey
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(width: 24, height: 24)
                .background {
                    Circle().fill(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(hovering ? 0.14 : 0.07)))
                }
                .hitPadding(4)
        }
        .buttonStyle(PressScaleStyle())
        .padding(-4)
        .onHover { hovering = $0 }
        .motionAware(Tokens.Motion.hover, value: hovering)
        .help(help)
        .accessibilityLabel(label)
    }
}

private struct CleaningBadge: View {
    let cleaning: CleaningResult
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "wand.and.sparkles")
                .foregroundStyle(Tokens.brandGradient)
            Text(summary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help("Before: \(cleaning.original.absoluteString)\nAfter: \(cleaning.cleaned.absoluteString)")
            Button(action: undo) { Text("Undo").hitPadding(6) }
                .buttonStyle(.link)
                .padding(-6)
                .accessibilityIdentifier("chooser.undoCleaning")
                .debugFrame("chooser.undoCleaning")
                .keyboardShortcut("z", modifiers: .command)
                .help("Open the original link instead (⌘Z)")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(.primary.opacity(0.05), in: Capsule())
    }

    private var summary: String {
        var parts: [String] = []
        if let host = cleaning.unwrappedHosts.first { parts.append(String(localized: "Unwrapped \(host)")) }
        let count = cleaning.removedParameters.count
        if count == 1 {
            parts.append(String(localized: "removed 1 tracker"))
        } else if count > 1 {
            parts.append(String(localized: "removed \(count) trackers"))
        }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

private struct CountdownRing: View {
    let progress: Double
    let seconds: Int
    let paused: Bool

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Tokens.brandGradient, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: paused ? "pause.fill" : "arrow.turn.down.left")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 22, height: 22)
        .help(paused ? "Auto-open paused while the pointer is over the panel" : "Opens in the fallback browser after \(seconds) s")
        .accessibilityLabel("Auto-open countdown")
        .accessibilityValue(paused ? "Paused" : "Running")
    }
}

private struct CopiedToast: View {
    let message: String?

    var body: some View {
        if let message {
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .offset(y: 4)))
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

// MARK: - Footer

private struct ChooserFooter: View {
    let model: ChooserModel
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.rememberExpanded.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: model.remember == .once ? "pin" : "pin.fill")
                        .font(.caption.weight(.medium))
                    Text(rememberTitle)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(model.rememberExpanded ? 180 : 0))
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(model.remember == .once ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.primary.opacity(hovering || model.rememberExpanded ? 0.07 : 0), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .padding(.leading, -8)
            .help("Remember this choice (R)")
            .accessibilityLabel("Remember this choice")
            .accessibilityValue(rememberTitle)

            Spacer(minLength: 8)

            HStack(spacing: 5) {
                Keycap(text: "⏎")
                Text(returnHint).lineLimit(1)
                Keycap(text: "esc").padding(.leading, 6)
                Text("Close")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, ChooserMetrics.horizontalPadding)
        .padding(.vertical, 10)
    }

    private var rememberTitle: String {
        switch model.remember {
        case .once: String(localized: "Just this once")
        case .domain: String(localized: "Always for \(model.primary?.host ?? "")")
        case .source: String(localized: "Always from \(model.source?.name ?? "")")
        }
    }

    private var returnHint: String {
        model.selectedBrowser?.displayName ?? String(localized: "Open")
    }
}

// MARK: - Remember

struct RememberSection: View {
    @Bindable var model: ChooserModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Remember this choice")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            RememberRow(title: "Just this once", symbol: "hand.point.up.left", choice: .once, model: model)
            if let host = model.primary?.ruleHost {
                RememberRow(title: "Always for \(host)", symbol: "globe", choice: .domain, model: model)
            }
            if let source = model.source {
                RememberRow(title: "Always for links from \(source.name)", symbol: "app", icon: source.icon, choice: .source, model: model)
            }
            Text("Creates a rule you can edit in Settings › Rules.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 8)
                .padding(.top, 4)
        }
        .padding(.horizontal, ChooserMetrics.horizontalPadding - 8)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Remember this choice")
    }
}

private struct RememberRow: View {
    let title: LocalizedStringKey
    let symbol: String
    var icon: NSImage?
    let choice: RememberChoice
    let model: ChooserModel

    @State private var hovering = false
    private var isSelected: Bool { model.remember == choice }

    var body: some View {
        Button {
            model.remember = choice
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let icon {
                        Image(nsImage: icon).resizable().interpolation(.high)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                }
                .frame(width: 18, height: 18)
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.tint)
                }
            }
            .font(.body)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(.primary.opacity(hovering ? 0.06 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

// MARK: - Shortcuts legend

struct ShortcutsLegend: View {
    static let rows: [([String], LocalizedStringKey)] = [
        (["1", "–", "9"], "Open in that browser"),
        (["⏎"], "Open in the selected browser (starts on the fallback)"),
        (["⇧", "⏎"], "Open in a private window, when supported"),
        (["⌥", "1", "–", "9"], "Private window, profiles, copy and share"),
        (["←", "→", "↑", "↓"], "Move selection"),
        (["R"], "Remember this choice"),
        (["⌘", "C"], "Copy link"),
        (["⌘", "⇧", "C"], "Copy link without trackers"),
        (["⌘", "Z"], "Undo link cleaning"),
        (["esc"], "Close without opening"),
        (["?"], "Show or hide this list")
    ]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            ForEach(Self.rows.indices, id: \.self) { index in
                let row = Self.rows[index]
                GridRow {
                    HStack(spacing: 3) {
                        ForEach(row.0.indices, id: \.self) { keyIndex in
                            let key = row.0[keyIndex]
                            if key == "–" {
                                Text(key).font(.caption).foregroundStyle(.tertiary)
                            } else {
                                Keycap(text: key)
                            }
                        }
                    }
                    .gridColumnAlignment(.trailing)
                    Text(row.1)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("\(row.0.joined(separator: " ")): \(Text(row.1))"))
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
/// Frames of a few small controls, recorded for the off-screen hit-area probe (Debug builds only).
enum DebugFrames {
    static var frames: [String: CGRect] = [:]
}
#endif

extension View {
    /// Records this view's frame for the Debug hit-area probe; does nothing in Release builds.
    @ViewBuilder
    func debugFrame(_ id: String) -> some View {
        #if DEBUG
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { DebugFrames.frames[id] = $0 }
        #else
        self
        #endif
    }

    /// Grows a small button's clickable area without changing its look: apply `hitPadding` to the button's
    /// label (the button's own frame grows, which is what SwiftUI hit-tests), then `.padding(-inset)` on the
    /// button so the surrounding layout doesn't move.
    func hitPadding(_ inset: CGFloat) -> some View {
        padding(inset).contentShape(Rectangle())
    }
}

/// Subtle press feedback shared by the chooser's custom buttons.
struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.15, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
