//
//  AppDefaultsConfigurationView.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-11.
//

import Defaults
import Luminare
import SwiftUI

private class EditingConfigHolder: ObservableObject {
    @Published var config: DefaultWindowSizeConfig?
}

struct AppDefaultsConfigurationView: View {
    @Environment(\.luminareAnimation) private var luminareAnimation

    @Default(.defaultWindowSizeEnabled) private var isEnabled
    @Default(.defaultWindowSizeConfigs) private var configs
    @Default(.defaultWindowSizeShowMenuBarCapture) private var showMenuBarCapture
    @Default(.defaultWindowSizeGlobalShortcut) private var globalShortcut
    @State private var selectedApps = Set<DefaultWindowSizeConfig>()
    @StateObject private var editingHolder = EditingConfigHolder()
    @State private var isDetailPresented = false
    @State private var showDuplicateAlert = false
    @State private var showLimitAlert = false
    @State private var isPreserveSizeConfigPresented = false

    var body: some View {
        Group {
            enableSection
            if isEnabled {
                preserveSizeSection
                appListSection
                appCountFooter
                optionsSection
            }
        }
        .animation(luminareAnimation, value: isEnabled)
    }

    // MARK: - Sections

    private var enableSection: some View {
        LuminareSection(String(localized: "Default Window Size", comment: "Section header shown in settings")) {
            LuminareToggle("Enable default window size", isOn: $isEnabled)
        }
    }

    private var preserveSizeSection: some View {
        LuminareSection(String(localized: "Size Preservation", comment: "Section header shown in settings")) {
            LuminareButton("Size Preservation", "Configure…") {
                isPreserveSizeConfigPresented = true
            }
            .luminareModalWithPredefinedSheetStyle(
                isPresented: $isPreserveSizeConfigPresented,
                isCompact: false
            ) {
                PreserveSizeConfigureView(isPresented: $isPreserveSizeConfigPresented)
                    .frame(width: 400)
            }
            .luminareSheetClosesOnDefocus()
        }
    }

    private var appListSection: some View {
        LuminareSection {
            HStack(spacing: 4) {
                Button("Add") {
                    showAppChooser()
                }
                .luminareRoundingBehavior(topLeading: true)

                Button("Capture") {
                    handleCapture()
                }

                Button("Remove", role: .destructive) {
                    let selectedBundleIDs = selectedApps.map(\.bundleIdentifier)
                    configs.removeAll { selectedBundleIDs.contains($0.bundleIdentifier) }
                    selectedApps.removeAll()
                }
                .luminareRoundingBehavior(topTrailing: true)
                .disabled(selectedApps.isEmpty)
                .keyboardShortcut(.delete)
            }

            LuminareList(
                items: $configs,
                selection: $selectedApps,
                id: \.self
            ) { item in
                AppDefaultsListRow(config: item, onEdit: { config in
                    editingHolder.config = config
                    isDetailPresented = true
                })
            } emptyView: {
                HStack {
                    Spacer()
                    VStack {
                        Text("No apps configured")
                            .font(.title3)
                        Text("Press \"Capture\" to capture the frontmost window, or \"Add\" to add an app")
                            .font(.caption)
                    }
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding()
            }
            .luminareRoundingBehavior(bottom: true)
            .luminareListItemHeight(54)
        }
        .luminareModalWithPredefinedSheetStyle(
            isPresented: $isDetailPresented,
            isCompact: false
        ) {
            AppDefaultsDetailViewWrapper(
                isPresented: $isDetailPresented,
                editingHolder: editingHolder
            )
            .frame(width: 400)
        }
        .luminareSheetClosesOnDefocus()
        .alert("App Already Configured", isPresented: $showDuplicateAlert) {
            Button("Replace") {
                DefaultWindowSizeManager.shared.captureAndSaveFrontmostWindow()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let info = DefaultWindowSizeManager.shared.frontmostAppHasConfig()
            Text("\(info.appName ?? "This app") already has a default window size configured. Replace it?")
        }
        .alert("Limit Reached", isPresented: $showLimitAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("You can configure up to 25 apps. Remove an app to add a new one.")
        }
    }

    private var optionsSection: some View {
        LuminareSection(String(localized: "Options", comment: "Section header shown in settings")) {
            HStack {
                Text("Apply defaults to frontmost app")
                Spacer()
                DefaultSizeKeycorder(keybind: $globalShortcut)
            }
            .padding(.horizontal, 8)

            LuminareToggle("Show \"Capture Window\" in menu bar", isOn: $showMenuBarCapture)
        }
    }

    private var appCountFooter: some View {
        HStack {
            Spacer()
            Text("\(configs.count) / 25")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: - Actions

    private func handleCapture() {
        let info = DefaultWindowSizeManager.shared.frontmostAppHasConfig()
        if !info.hasConfig && configs.count >= 25 {
            showLimitAlert = true
            return
        }

        if info.hasConfig {
            showDuplicateAlert = true
            return
        }

        DefaultWindowSizeManager.shared.captureAndSaveFrontmostWindow()
    }

    private func showAppChooser() {
        Task { @MainActor in
            guard let window = SettingsWindowManager.shared.window else { return }

            if configs.count >= 25 {
                showLimitAlert = true
                return
            }

            let panel = NSOpenPanel()
            panel.worksWhenModal = true
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowedContentTypes = [.application]
            panel.allowsOtherFileTypes = false
            panel.resolvesAliases = true
            panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first

            let result = await panel.beginSheetModal(for: window)

            if result == .OK, let url = panel.urls.first {
                guard let meta = NSMetadataItem(url: url),
                      let bundleID = meta.value(forAttribute: NSMetadataItemCFBundleIdentifierKey) as? String,
                      let displayName = meta.value(forAttribute: NSMetadataItemDisplayNameKey) as? String
                else { return }

                if configs.contains(where: { $0.bundleIdentifier == bundleID }) {
                    showDuplicateAlert = true
                    return
                }

                let screen = NSScreen.main ?? NSScreen.screens[0]
                let screenFrame = screen.cgSafeScreenFrame

                let config = DefaultWindowSizeConfig(
                    bundleIdentifier: bundleID,
                    appName: displayName,
                    isEnabled: true,
                    width: 800,
                    height: 600,
                    x: screenFrame.origin.x + (screenFrame.width - 800) / 2,
                    y: screenFrame.origin.y + (screenFrame.height - 600) / 2,
                    applyMode: .appLaunchOnly,
                    positionMode: .absolute,
                    triggerMode: .auto,
                    keybind: [],
                    shortcutFocusBehavior: .bringToFront,
                    capturedScreenWidth: screenFrame.width,
                    capturedScreenHeight: screenFrame.height,
                    capturedScreenOriginX: screenFrame.origin.x,
                    capturedScreenOriginY: screenFrame.origin.y
                )

                configs.append(config)
            }
        }
    }
}

// MARK: - List Row

struct AppDefaultsListRow: View {
    @Binding var config: DefaultWindowSizeConfig
    let onEdit: (DefaultWindowSizeConfig) -> Void

    @State private var appIcon: NSImage?

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let appIcon {
                    Image(nsImage: appIcon)
                } else {
                    ProgressView()
                }
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading) {
                Text(config.appName)

                Text("\(Int(config.width)) x \(Int(config.height)) px")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }

            Spacer()

            Button {
                onEdit(config)
            } label: {
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
                    .padding(4)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .opacity(config.isEnabled ? 1 : 0.5)
        .padding(.horizontal, 12)
        .task(id: config.bundleIdentifier) {
            await loadIcon()
        }
    }

    private func loadIcon() async {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: config.bundleIdentifier) else {
            return
        }
        appIcon = NSWorkspace.shared.icon(forFile: appURL.path)
    }
}

// MARK: - Detail View Wrapper

/// Wrapper that observes `EditingConfigHolder` so the modal content updates reactively
/// even across the NSHostingView boundary used by Luminare's modal system.
private struct AppDefaultsDetailViewWrapper: View {
    @Binding var isPresented: Bool
    @ObservedObject var editingHolder: EditingConfigHolder

    var body: some View {
        if let config = editingHolder.config {
            AppDefaultsDetailView(
                isPresented: $isPresented,
                config: config
            )
        }
    }
}

// MARK: - Size Preservation Configure Modal

struct PreserveSizeConfigureView: View {
    @Environment(\.luminareAnimation) private var luminareAnimation

    @Default(.preserveWindowSize) var preserveWindowSize
    @Default(.preserveWindowSizeOverrideModifier) var overrideModifier

    @Binding var isPresented: Bool

    var body: some View {
        VStack(spacing: 12) {
            LuminareSection("Size Preservation") {
                LuminareToggle("Preserve size on throw", isOn: $preserveWindowSize)
            }

            if preserveWindowSize {
                LuminareSection("Override Modifier") {
                    LuminarePicker(
                        elements: PreserveSizeOverrideModifier.allCases,
                        selection: $overrideModifier,
                        columns: 5
                    ) { modifier in
                        Text(modifier.displayName)
                            .font(.caption)
                    }
                }
            }

            Button {
                isPresented = false
            } label: {
                Text("Close", comment: "Label for a button that closes a modal window")
            }
        }
        .luminareCornerRadius(6)
        .animation(luminareAnimation, value: preserveWindowSize)
        .padding()
    }
}
