//
//  PreserveSizeConfigurationView.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-10.
//

import Defaults
import Luminare
import SwiftUI

struct PreserveSizeConfigurationView: View {
    @Environment(\.luminareAnimation) private var luminareAnimation

    @Default(.preserveWindowSize) var preserveWindowSize
    @Default(.preserveWindowSizeOverrideModifier) var overrideModifier
    @Default(.preserveWindowSizeApps) var preserveSizeApps

    @Binding var isPresented: Bool

    var body: some View {
        VStack(spacing: 12) {
            LuminareSection("Size Preservation") {
                LuminareToggle("Enable size preservation", isOn: $preserveWindowSize)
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

                finderSection
            }
            Button {
                isPresented = false
            } label: {
                Text("Close", comment: "Label for a button that closes a modal window")
            }
        }
        .animation(luminareAnimation, value: preserveWindowSize)
        .padding()
    }

    private var finderSection: some View {
        LuminareSection("Finder") {
            if let index = finderConfigIndex {
                LuminareSlider(
                    "Width",
                    value: $preserveSizeApps[index].width.doubleBinding,
                    in: 100...3000,
                    format: .number.precision(.fractionLength(0...0)),
                    clampsUpper: false,
                    clampsLower: true,
                    suffix: Text("px")
                )

                LuminareSlider(
                    "Height",
                    value: $preserveSizeApps[index].height.doubleBinding,
                    in: 100...3000,
                    format: .number.precision(.fractionLength(0...0)),
                    clampsUpper: false,
                    clampsLower: true,
                    suffix: Text("px")
                )

                LuminareButton("Finder Window Size", "Capture Current") {
                    captureFinderWindowSize()
                }
            } else {
                LuminareButton("Finder", "Add") {
                    addFinderConfig()
                }
            }
        }
    }

    private var finderConfigIndex: Int? {
        preserveSizeApps.firstIndex(where: { $0.bundleIdentifier == "com.apple.finder" })
    }

    private func captureFinderWindowSize() {
        guard let finderApp = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.finder"
        }) else { return }

        let appElement = AXUIElementCreateApplication(finderApp.processIdentifier)
        guard let focusedWindow: AXUIElement = try? appElement.getValue(.focusedWindow),
              let size: CGSize = try? focusedWindow.getValue(.size)
        else { return }

        if let index = finderConfigIndex {
            preserveSizeApps[index].width = size.width
            preserveSizeApps[index].height = size.height
        } else {
            preserveSizeApps.append(PreserveSizeAppConfig(
                bundleIdentifier: "com.apple.finder",
                appName: "Finder",
                width: size.width,
                height: size.height
            ))
        }
    }

    private func addFinderConfig() {
        preserveSizeApps.append(PreserveSizeAppConfig(
            bundleIdentifier: "com.apple.finder",
            appName: "Finder",
            width: 800,
            height: 600
        ))
    }
}
