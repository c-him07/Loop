//
//  AppDefaultsDetailView.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-11.
//

import Defaults
import Luminare
import SwiftUI

struct AppDefaultsDetailView: View {
    @Environment(\.luminareAnimation) private var luminareAnimation

    @Default(.defaultWindowSizeConfigs) private var configs
    @Default(.preserveWindowSize) private var preserveWindowSizeMaster

    @Binding var isPresented: Bool
    let config: DefaultWindowSizeConfig

    private var configIndex: Int? {
        configs.firstIndex(where: { $0.bundleIdentifier == config.bundleIdentifier })
    }

    var body: some View {
        VStack(spacing: 12) {
            if let index = configIndex {
                appHeader(index: index)

                sizeSection(index: index)
                positionSection(index: index)
                preserveSizeSection(index: index)

                // Shortcut settings (only when trigger mode is Shortcut)
                if configs[index].triggerMode == .shortcut {
                    shortcutSection(index: index)
                }

                // Apply mode (only when trigger mode is Auto)
                if configs[index].triggerMode == .auto {
                    autoModeSection(index: index)
                }

                HStack(spacing: 8) {
                    Button("Re-Capture") {
                        recapture()
                    }

                    Button("Close") {
                        isPresented = false
                    }
                }
            } else {
                Text("Configuration not found")
                Button("Close") {
                    isPresented = false
                }
            }
        }
        .luminareCornerRadius(6)
        .animation(luminareAnimation, value: configIndex.flatMap { configs[safe: $0]?.triggerMode })
        .padding()
    }

    // MARK: - Sections

    @ViewBuilder
    private func appHeader(index: Int) -> some View {
        LuminareSection(configs[index].appName) {
            LuminareToggle("Enabled", isOn: $configs[index].isEnabled)

            LuminarePicker(
                elements: DefaultWindowSizeTriggerMode.allCases,
                selection: $configs[index].triggerMode,
                columns: 2
            ) { mode in
                Text(mode.displayName)
                    .font(.caption)
            }
        }
    }

    private func sizeSection(index: Int) -> some View {
        LuminareSection("Window Size") {
            LuminareSlider(
                "Width",
                value: $configs[index].width.doubleBinding,
                in: 100...3000,
                format: .number.precision(.fractionLength(0...0)),
                clampsUpper: false,
                clampsLower: true,
                suffix: Text("px")
            )

            LuminareSlider(
                "Height",
                value: $configs[index].height.doubleBinding,
                in: 100...3000,
                format: .number.precision(.fractionLength(0...0)),
                clampsUpper: false,
                clampsLower: true,
                suffix: Text("px")
            )
        }
    }

    private func positionSection(index: Int) -> some View {
        LuminareSection("Position") {
            LuminareSlider(
                "X",
                value: $configs[index].x.doubleBinding,
                in: -5000...5000,
                format: .number.precision(.fractionLength(0...0)),
                clampsUpper: false,
                clampsLower: false,
                suffix: Text("px")
            )

            LuminareSlider(
                "Y",
                value: $configs[index].y.doubleBinding,
                in: -5000...5000,
                format: .number.precision(.fractionLength(0...0)),
                clampsUpper: false,
                clampsLower: false,
                suffix: Text("px")
            )

            LuminarePicker(
                elements: DefaultWindowSizePositionMode.allCases,
                selection: $configs[index].positionMode,
                columns: 2
            ) { mode in
                Text(mode.displayName)
                    .font(.caption)
            }
        }
    }

    private func preserveSizeSection(index: Int) -> some View {
        LuminareSection("Size Preservation") {
            if preserveWindowSizeMaster {
                LuminareToggle("Preserve size on throw", isOn: $configs[index].preserveSizeOnThrow)

                Text("When enabled, throwing this app's window preserves its saved size instead of filling the zone")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
            } else {
                Text("Feature disabled")
                    .font(.headline)
                    .foregroundStyle(.secondary)

                Text("Enable \"Preserve size on throw\" in the Size Preservation settings to configure this option")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func shortcutSection(index: Int) -> some View {
        LuminareSection("Keyboard Shortcut") {
            HStack {
                Text("Shortcut")
                Spacer()
                DefaultSizeKeycorder(
                    keybind: $configs[index].keybind,
                    currentBundleID: configs[index].bundleIdentifier
                )
            }
            .padding(.horizontal, 8)

            LuminarePicker(
                elements: DefaultWindowSizeShortcutFocusBehavior.allCases,
                selection: $configs[index].shortcutFocusBehavior,
                columns: 2
            ) { behavior in
                Text(behavior.displayName)
                    .font(.caption)
            }
        }
    }

    private func autoModeSection(index: Int) -> some View {
        LuminareSection("Auto Mode Options") {
            LuminarePicker(
                elements: DefaultWindowSizeApplyMode.allCases,
                selection: $configs[index].applyMode,
                columns: 2
            ) { mode in
                Text(mode.displayName)
                    .font(.caption)
            }
        }
    }

    // MARK: - Actions

    private func recapture() {
        guard let index = configIndex else { return }
        let bundleID = configs[index].bundleIdentifier

        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
            return
        }

        let pid = app.processIdentifier
        guard let window = try? Window(pid: pid) else { return }

        let frame = window.frame
        let screen = NSScreen.screens.first { $0.displayBounds.contains(CGPoint(x: frame.midX, y: frame.midY)) }
            ?? NSScreen.main ?? NSScreen.screens[0]
        let screenFrame = screen.cgSafeScreenFrame

        configs[index].width = frame.width
        configs[index].height = frame.height
        configs[index].x = frame.origin.x
        configs[index].y = frame.origin.y
        configs[index].capturedScreenWidth = screenFrame.width
        configs[index].capturedScreenHeight = screenFrame.height
        configs[index].capturedScreenOriginX = screenFrame.origin.x
        configs[index].capturedScreenOriginY = screenFrame.origin.y
    }
}

// Safe array subscript
private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
