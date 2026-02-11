//
//  PreserveSizeAppConfig.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-10.
//

import Defaults
import SwiftUI

struct PreserveSizeAppConfig: Codable, Defaults.Serializable, Equatable, Identifiable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    let appName: String
    var width: CGFloat
    var height: CGFloat
}

enum PreserveSizeOverrideModifier: String, Codable, Defaults.Serializable, CaseIterable, Identifiable {
    case none
    case option
    case shift
    case control
    case command

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: "None"
        case .option: "Option (⌥)"
        case .shift: "Shift (⇧)"
        case .control: "Control (⌃)"
        case .command: "Command (⌘)"
        }
    }

    var eventFlag: CGEventFlags? {
        switch self {
        case .none: nil
        case .option: .maskAlternate
        case .shift: .maskShift
        case .control: .maskControl
        case .command: .maskCommand
        }
    }
}
