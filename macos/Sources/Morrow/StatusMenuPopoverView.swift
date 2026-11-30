import AppKit
import MorrowCore
import SwiftUI

struct StatusMenuPopoverView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var screenMonitor = ScreenMonitor.shared
    @ObservedObject private var updater = UpdateChecker.shared

    @AppStorage(SettingsKey.islandEnabled) private var islandEnabled = SettingsDefaults.islandEnabled
    @AppStorage(SettingsKey.displayConfigurations) private var displayConfigurationsRaw = ""
    @AppStorage(SettingsKey.islandUITheme) private var islandUIThemeRaw = SettingsDefaults.islandUITheme
    @AppStorage(SettingsKey.soundEnabled) private var soundEnabled = SettingsDefaults.soundEnabled

    var appState: AppState?
    var displaysOverride: [DisplayDescriptor]? = nil

    var onToggleIsland: () -> Void
    var onToggleDisplay: (String) -> Void
    var onOpenSettings: (SettingsPage?) -> Void
    var onCheckForUpdates: () -> Void
    var onQuit: () -> Void
    var onContentHeightChange: ((CGFloat) -> Void)? = nil

    @State private var hoveredTile: String?

    private var displays: [DisplayDescriptor] {
        displaysOverride ?? screenMonitor.displays
    }

    private var configs: [String: DisplayConfiguration] {
        DisplayConfigurationPlanner.resolvedConfigurations(
            stored: DisplayConfigurationCodec.decode(displayConfigurationsRaw),
            displays: displays,
            displayChoice: SettingsManager.shared.displayChoice,
            legacyMode: SettingsManager.shared.islandDisplayMode,
            legacyTopOffset: SettingsManager.shared.dynamicIslandTopOffset
        ).configs
    }

    private var isIslandActive: Bool {
        islandEnabled && StatusItemController.activeDisplayCount(displays: displays, configs: configs) > 0
    }

    private var summaryText: String {
        DisplaySettingsSummaryFormatter.summary(
            islandEnabled: islandEnabled,
            displays: displays,
            configs: configs,
            l10n: l10n
        )
    }

    private var activeSessionCount: Int {
        appState?.sessions.count ?? 0
    }

    private var currentTheme: IslandUITheme {
        IslandUITheme(rawValue: islandUIThemeRaw) ?? .pixel
    }

    private var updateAvailableVersion: String? {
        if case let .available(version) = updater.state {
            return version
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 10) {
            headerSection
                .animation(.easeInOut(duration: 0.16), value: isIslandActive)
            islandToggleCard
                .animation(.easeInOut(duration: 0.16), value: isIslandActive)
            quickControlsGrid
            actionListSection
        }
        .padding(12)
        .frame(width: StatusItemController.popoverWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        let h = ceil(proxy.size.height)
                        if h > 0 { onContentHeightChange?(h) }
                    }
                    .onChange(of: proxy.size.height) { _, newHeight in
                        let h = ceil(newHeight)
                        if h > 0 { onContentHeightChange?(h) }
                    }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
    }

    private var headerSection: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 28, height: 28)
                Image(nsImage: StatusItemController.menuBarIcon())
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(.primary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("Morrow")
                        .font(.system(size: 13, weight: .semibold))
                    Text("v\(AppVersion.current)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }

                HStack(spacing: 5) {
                    Circle()
                        .fill(isIslandActive ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 6, height: 6)
                    Text(summaryText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if activeSessionCount > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "cpu")
                        .font(.system(size: 9, weight: .semibold))
                    Text("\(activeSessionCount)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(.blue)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.blue.opacity(0.14)))
            }
        }
    }

    private var islandToggleCard: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: isIslandActive ? "macwindow" : "eye.slash")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isIslandActive ? Color.accentColor : Color.secondary)
                    .frame(width: 18)

                Text(l10n["island_enabled"])
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)

                Spacer(minLength: 8)

                Toggle("", isOn: Binding(
                    get: { isIslandActive },
                    set: { _ in onToggleIsland() }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }

            if displays.count > 1 {
                Divider().opacity(0.5)

                VStack(spacing: 4) {
                    ForEach(displays) { display in
                        let config = configs[display.id]
                            ?? DisplayDescriptor.defaultConfiguration(hasNotch: display.hasNotch, enabled: false)
                        let rowActive = isIslandActive && config.enabled
                        let modeLabel = config.displayMode == .notch
                            ? l10n["display_mode_notch"]
                            : l10n["display_mode_dynamic_island"]

                        Button {
                            onToggleDisplay(display.id)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: rowActive ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(rowActive ? Color.accentColor : Color.secondary)

                                Text(display.name)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(rowActive ? .primary : .secondary)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                Text(modeLabel)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .opacity(isIslandActive ? 1.0 : 0.48)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
        )
    }

    private var quickControlsGrid: some View {
        HStack(spacing: 8) {
            quickControlTile(
                id: "appearance",
                title: l10n["appearance"],
                value: currentTheme == .modern ? "Modern" : "Pixel",
                action: {
                    islandUIThemeRaw = currentTheme == .modern
                        ? IslandUITheme.pixel.rawValue
                        : IslandUITheme.modern.rawValue
                }
            ) {
                AppearanceThemeBadge(theme: currentTheme)
            }

            quickControlTile(
                id: "sound",
                icon: soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                iconActive: soundEnabled,
                activeColor: .green,
                title: l10n["sound"],
                value: soundEnabled ? "ON" : l10n["mute"]
            ) {
                soundEnabled.toggle()
            }
        }
    }

    private func quickControlTile(
        id: String,
        icon: String,
        iconActive: Bool,
        activeColor: Color = .accentColor,
        title: String,
        value: String,
        action: @escaping () -> Void
    ) -> some View {
        quickControlTile(id: id, title: title, value: value, action: action) {
            ZStack {
                Circle()
                    .fill(iconActive ? activeColor : Color.primary.opacity(0.1))
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(iconActive ? Color.white : Color.secondary)
            }
        }
    }

    private func quickControlTile<Badge: View>(
        id: String,
        title: String,
        value: String,
        action: @escaping () -> Void,
        @ViewBuilder badge: () -> Badge
    ) -> some View {
        let isHovered = hoveredTile == id
        return Button(action: action) {
            HStack(spacing: 8) {
                badge()

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(value)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.09 : 0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredTile = hovering ? id : (hoveredTile == id ? nil : hoveredTile)
        }
    }

    private var actionListSection: some View {
        VStack(spacing: 2) {
            StatusPopoverActionRow(
                title: l10n["settings_ellipsis"],
                icon: "gearshape",
                shortcut: "⌘,",
                action: { onOpenSettings(nil) }
            )

            StatusPopoverActionRow(
                title: l10n["check_for_updates"],
                icon: "arrow.triangle.2.circlepath",
                badge: updateAvailableVersion.map { "v\($0)" },
                action: onCheckForUpdates
            )

            Divider()
                .padding(.vertical, 3)

            StatusPopoverActionRow(
                title: l10n["quit"],
                icon: "power",
                shortcut: "⌘Q",
                isDestructive: true,
                action: onQuit
            )
        }
    }
}

private struct StatusPopoverActionRow: View {
    let title: String
    let icon: String
    var shortcut: String? = nil
    var badge: String? = nil
    var isDestructive: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isDestructive ? Color.red : Color.secondary)
                    .frame(width: 16)

                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(isDestructive ? Color.red : Color.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.blue))
                } else if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isHovered
                            ? (isDestructive ? Color.red.opacity(0.12) : Color.primary.opacity(0.08))
                            : Color.clear
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct AppearanceThemeBadge: View {
    let theme: IslandUITheme

    private var gradientColors: [Color] {
        switch theme {
        case .pixel:
            return [
                Color(red: 0.37, green: 0.38, blue: 0.96),
                Color(red: 0.27, green: 0.24, blue: 0.83),
            ]
        case .modern:
            return [
                Color(red: 0.13, green: 0.55, blue: 1.00),
                Color(red: 0.04, green: 0.40, blue: 0.93),
            ]
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: gradientColors,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            Circle()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            AppearanceThemeGlyph(theme: theme)
                .frame(width: 14, height: 14)
        }
        .frame(width: 26, height: 26)
        .animation(.easeInOut(duration: 0.16), value: theme)
    }
}

struct AppearanceThemeGlyph: View {
    let theme: IslandUITheme

    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 14
            switch theme {
            case .pixel:
                let c = 2.0 * s
                let ox = 1.4 * s
                let oy = 0.6 * s

                // Solid 4x4 bottom-left core with top-right 1x1 corner notched out
                var core = Path()
                core.move(to: CGPoint(x: ox + 0 * c, y: oy + 2 * c))
                core.addLine(to: CGPoint(x: ox + 3 * c, y: oy + 2 * c))
                core.addLine(to: CGPoint(x: ox + 3 * c, y: oy + 3 * c))
                core.addLine(to: CGPoint(x: ox + 4 * c, y: oy + 3 * c))
                core.addLine(to: CGPoint(x: ox + 4 * c, y: oy + 6 * c))
                core.addLine(to: CGPoint(x: ox + 0 * c, y: oy + 6 * c))
                core.closeSubpath()
                context.fill(core, with: .color(.white))

                // Two symmetric detached 2x2 pixels stepping diagonally out of the notch
                context.fill(
                    Path(CGRect(x: ox + 3 * c, y: oy + 1 * c, width: c, height: c)),
                    with: .color(.white.opacity(0.82))
                )
                context.fill(
                    Path(CGRect(x: ox + 4 * c, y: oy + 2 * c, width: c, height: c)),
                    with: .color(.white.opacity(0.82))
                )

                // Leading corner 2x2 pixel
                context.fill(
                    Path(CGRect(x: ox + 5 * c, y: oy + 0 * c, width: c, height: c)),
                    with: .color(.white.opacity(0.50))
                )

            case .modern:
                let backRect = CGRect(x: 4.5 * s, y: 1.0 * s, width: 8.5 * s, height: 8.5 * s)
                context.fill(
                    Path(roundedRect: backRect, cornerRadius: 2.6 * s, style: .continuous),
                    with: .color(.white.opacity(0.46))
                )

                let frontRect = CGRect(x: 1.0 * s, y: 4.5 * s, width: 8.5 * s, height: 8.5 * s)
                context.fill(
                    Path(roundedRect: frontRect, cornerRadius: 2.6 * s, style: .continuous),
                    with: .color(.white)
                )
            }
        }
        .frame(width: 14, height: 14)
        .allowsHitTesting(false)
    }
}
