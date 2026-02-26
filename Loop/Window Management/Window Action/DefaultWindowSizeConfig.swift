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
    var positionMode: DefaultWindowSizePositionMode
    var keybind: Set<CGKeyCode>
    var shortcutFocusBehavior: DefaultWindowSizeShortcutFocusBehavior
    // Screen dimensions at capture time (for proportional conversion)
    var capturedScreenWidth: CGFloat
    var capturedScreenHeight: CGFloat
    var capturedScreenOriginX: CGFloat
    var capturedScreenOriginY: CGFloat
    var preserveSizeOnThrow: Bool

    // Identity is based solely on bundleIdentifier so that SwiftUI list
    // identity stays stable when other properties change (prevents row
    // recreation which causes icon flashing and layout glitches).
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.bundleIdentifier == rhs.bundleIdentifier
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(bundleIdentifier)
    }

    init(
        bundleIdentifier: String,
        appName: String,
        isEnabled: Bool,
        width: CGFloat,
        height: CGFloat,
        x: CGFloat,
        y: CGFloat,
        positionMode: DefaultWindowSizePositionMode,
        keybind: Set<CGKeyCode>,
        shortcutFocusBehavior: DefaultWindowSizeShortcutFocusBehavior,
        capturedScreenWidth: CGFloat,
        capturedScreenHeight: CGFloat,
        capturedScreenOriginX: CGFloat,
        capturedScreenOriginY: CGFloat,
        preserveSizeOnThrow: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.isEnabled = isEnabled
        self.width = width
        self.height = height
        self.x = x
        self.y = y
        self.positionMode = positionMode
        self.keybind = keybind
        self.shortcutFocusBehavior = shortcutFocusBehavior
        self.capturedScreenWidth = capturedScreenWidth
        self.capturedScreenHeight = capturedScreenHeight
        self.capturedScreenOriginX = capturedScreenOriginX
        self.capturedScreenOriginY = capturedScreenOriginY
        self.preserveSizeOnThrow = preserveSizeOnThrow
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleIdentifier = try container.decode(String.self, forKey: .bundleIdentifier)
        appName = try container.decode(String.self, forKey: .appName)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
        width = try container.decode(CGFloat.self, forKey: .width)
        height = try container.decode(CGFloat.self, forKey: .height)
        x = try container.decode(CGFloat.self, forKey: .x)
        y = try container.decode(CGFloat.self, forKey: .y)
        positionMode = try container.decode(DefaultWindowSizePositionMode.self, forKey: .positionMode)
        keybind = try container.decode(Set<CGKeyCode>.self, forKey: .keybind)
        shortcutFocusBehavior = try container.decode(DefaultWindowSizeShortcutFocusBehavior.self, forKey: .shortcutFocusBehavior)
        capturedScreenWidth = try container.decode(CGFloat.self, forKey: .capturedScreenWidth)
        capturedScreenHeight = try container.decode(CGFloat.self, forKey: .capturedScreenHeight)
        capturedScreenOriginX = try container.decode(CGFloat.self, forKey: .capturedScreenOriginX)
        capturedScreenOriginY = try container.decode(CGFloat.self, forKey: .capturedScreenOriginY)
        preserveSizeOnThrow = try container.decodeIfPresent(Bool.self, forKey: .preserveSizeOnThrow) ?? false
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
