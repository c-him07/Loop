//
//  DefaultWindowSizeConfig.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-11.
//

import Carbon.HIToolbox
import Defaults
import SwiftUI

struct DefaultWindowSizeConfig: Codable, Defaults.Serializable, Identifiable, Hashable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    let appName: String
    var isEnabled: Bool
    var width: CGFloat
    var height: CGFloat
    var x: CGFloat
    var y: CGFloat
    var applyMode: DefaultWindowSizeApplyMode
    var positionMode: DefaultWindowSizePositionMode
    var triggerMode: DefaultWindowSizeTriggerMode
    var keybind: Set<CGKeyCode>
    var shortcutFocusBehavior: DefaultWindowSizeShortcutFocusBehavior
    // Screen dimensions at capture time (for proportional conversion)
    var capturedScreenWidth: CGFloat
    var capturedScreenHeight: CGFloat
    var capturedScreenOriginX: CGFloat
    var capturedScreenOriginY: CGFloat

    // Identity is based solely on bundleIdentifier so that SwiftUI list
    // identity stays stable when other properties change (prevents row
    // recreation which causes icon flashing and layout glitches).
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.bundleIdentifier == rhs.bundleIdentifier
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(bundleIdentifier)
    }
}

enum DefaultWindowSizeApplyMode: String, Codable, Defaults.Serializable, CaseIterable, Identifiable {
    case appLaunchOnly
    case allNewWindows

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .appLaunchOnly: "App Launch Only"
        case .allNewWindows: "All New Windows"
        }
    }
}

enum DefaultWindowSizePositionMode: String, Codable, Defaults.Serializable, CaseIterable, Identifiable {
    case absolute
    case proportional

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .absolute: "Absolute"
        case .proportional: "Proportional"
        }
    }
}

enum DefaultWindowSizeTriggerMode: String, Codable, Defaults.Serializable, CaseIterable, Identifiable {
    case auto
    case shortcut

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: "Auto"
        case .shortcut: "Shortcut"
        }
    }
}

enum DefaultWindowSizeShortcutFocusBehavior: String, Codable, Defaults.Serializable, CaseIterable, Identifiable {
    case bringToFront
    case backgroundResize

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bringToFront: "Bring to Front"
        case .backgroundResize: "Background Resize"
        }
    }
}
