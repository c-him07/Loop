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

    @Binding var isPresented: Bool
    let config: DefaultWindowSizeConfig

    @State private var currentTab: Tab = .position

    private enum Tab: String, CaseIterable, Identifiable {
        case position
        case size

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .position: "Position"
            case .size: "Size"
            }
        }

        var image: Image {
            switch self {
            case .position: Image(systemName: "viewfinder")
            case .size: Image(systemName: "rectangle.expand.diagonal")
            }
        }
    }

    private var configIndex: Int? {
        configs.firstIndex(where: { $0.bundleIdentifier == config.bundleIdentifier })
    }

    var body: some View {
        LuminareForm {
            if let index = configIndex {
                ScreenView {
                    WindowPreview(config: configs[index])
                }

                enabledSection(index: index)
                dimensionsSection(index: index)
                shortcutSection(index: index)
                actionButtons(index: index)
            } else {
                LuminareSection {
                    Text("Configuration not found")
                }
                actionButtons(index: nil)
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private func enabledSection(index: Int) -> some View {
        LuminareSection(configs[index].appName, outerPadding: 0) {
            LuminareToggle("Enabled", isOn: $configs[index].isEnabled)
        }
    }

    /// Position / Size segmented tab over the X·Y vs Width·Height sliders, with the
    /// whole-config Absolute/Proportional scaling mode pinned below (it affects both size
    /// and position, so it stays visible regardless of the selected tab).
    private func dimensionsSection(index: Int) -> some View {
        LuminareSection(outerPadding: 0) {
            tabPicker()

            Group {
                if currentTab == .size {
                    widthSlider(index: index)
                    heightSlider(index: index)
                } else {
                    xSlider(index: index)
                    ySlider(index: index)
                }
            }

            scalingPicker(index: index)
        }
        .animation(luminareAnimation, value: currentTab)
    }

    private func tabPicker() -> some View {
        LuminarePicker(
            elements: Tab.allCases,
            selection: $currentTab.animation(luminareAnimation),
            columns: 2
        ) { tab in
            HStack(spacing: 6) {
                tab.image
                Text(tab.displayName)
            }
            .fixedSize()
        }
        .luminareContentSize(hasFixedHeight: true)
        .luminareRoundingBehavior(top: true)
    }

    private func scalingPicker(index: Int) -> some View {
        LuminarePicker(
            elements: DefaultWindowSizePositionMode.allCases,
            selection: $configs[index].positionMode,
            columns: 2
        ) { mode in
            Text(mode.displayName)
                .font(.caption)
        }
        .luminareRoundingBehavior(bottom: true)
    }

    private func widthSlider(index: Int) -> some View {
        LuminareSlider(
            "Width",
            value: $configs[index].width.doubleBinding,
            in: 100...3000,
            format: .number.precision(.fractionLength(0...0)),
            clampsUpper: false,
            clampsLower: true,
            suffix: Text("px")
        )
    }

    private func heightSlider(index: Int) -> some View {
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

    private func xSlider(index: Int) -> some View {
        LuminareSlider(
            "X",
            value: $configs[index].x.doubleBinding,
            in: -5000...5000,
            format: .number.precision(.fractionLength(0...0)),
            clampsUpper: false,
            clampsLower: false,
            suffix: Text("px")
        )
    }

    private func ySlider(index: Int) -> some View {
        LuminareSlider(
            "Y",
            value: $configs[index].y.doubleBinding,
            in: -5000...5000,
            format: .number.precision(.fractionLength(0...0)),
            clampsUpper: false,
            clampsLower: false,
            suffix: Text("px")
        )
    }

    private func shortcutSection(index: Int) -> some View {
        LuminareSection("Keyboard Shortcut", outerPadding: 0) {
            // Two equal halves so "Shortcut" centers above "Bring to Front" and the
            // recorded keys / "Record Shortcut" center above "Background Resize".
            HStack(spacing: 4) {
                Text("Shortcut")
                    .frame(maxWidth: .infinity)

                DefaultSizeKeycorder(
                    keybind: $configs[index].keybind,
                    currentBundleID: configs[index].bundleIdentifier,
                    fillsWidth: true
                )
                .frame(maxWidth: .infinity)
            }
            .frame(minHeight: 32)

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

    @ViewBuilder
    private func actionButtons(index: Int?) -> some View {
        HStack(spacing: 8) {
            if index != nil {
                Button("Re-Capture") {
                    recapture()
                }
            }

            Button {
                isPresented = false
            } label: {
                Text("Close", comment: "Label for a button that closes a modal window")
            }
        }
        .buttonStyle(.luminare(overrideUseMainStyle: true))
        .luminareCornerRadius(8)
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

// MARK: - Window Preview

/// Draws a single window rectangle inside `ScreenView`, positioned proportionally within the
/// captured screen. Mirrors the proportional math in `DefaultWindowSizeManager.computeTargetFrame`.
/// Captured coordinates and `cgSafeScreenFrame` are both CG top-left origin, so no Y flip.
private struct WindowPreview: View {
    @Environment(\.luminareAnimation) private var luminareAnimation
    @ObservedObject private var accentColorController: AccentColorController = .shared

    let config: DefaultWindowSizeConfig

    var body: some View {
        GeometryReader { proxy in
            let rect = previewRect(in: proxy.size)

            VisualEffectView(material: .hudWindow, blendingMode: .withinWindow, state: .active)
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(accentColorController.color1, lineWidth: 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .animation(luminareAnimation, value: rect)
        }
    }

    private func previewRect(in size: CGSize) -> CGRect {
        guard config.capturedScreenWidth > 0, config.capturedScreenHeight > 0 else {
            return CGRect(origin: .zero, size: size)
        }

        let xRatio = (config.x - config.capturedScreenOriginX) / config.capturedScreenWidth
        let yRatio = (config.y - config.capturedScreenOriginY) / config.capturedScreenHeight
        let wRatio = config.width / config.capturedScreenWidth
        let hRatio = config.height / config.capturedScreenHeight

        return CGRect(
            x: xRatio * size.width,
            y: yRatio * size.height,
            width: max(0, wRatio) * size.width,
            height: max(0, hRatio) * size.height
        )
    }
}
