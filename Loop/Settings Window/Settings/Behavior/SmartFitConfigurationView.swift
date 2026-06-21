//
//  SmartFitConfigurationView.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-10.
//

import Defaults
import Luminare
import SwiftUI

struct SmartFitConfigurationView: View {
    @Environment(\.luminareAnimation) private var luminareAnimation

    @Default(.smartFitEnabled) var smartFitEnabled
    @Default(.smartFitMinimumPercentage) var smartFitMinimumPercentage

    @Binding var isPresented: Bool

    var body: some View {
        VStack(spacing: 12) {
            LuminareSection("Smart Fit") {
                LuminareToggle("Enable Smart Fit", isOn: $smartFitEnabled)
            }

            if smartFitEnabled {
                LuminareSection("Minimum Window Size") {
                    LuminareSlider(
                        "Minimum percentage",
                        value: $smartFitMinimumPercentage.doubleBinding,
                        in: 10...50,
                        format: .number.precision(.fractionLength(0...0)),
                        clampsUpper: true,
                        clampsLower: true,
                        suffix: Text("%")
                    )
                }
            }

            Button {
                isPresented = false
            } label: {
                Text("Close", comment: "Label for a button that closes a modal window")
            }
        }
        .animation(luminareAnimation, value: smartFitEnabled)
        .padding()
    }
}
