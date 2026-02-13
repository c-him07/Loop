//
//  SizePreservationResolver.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-10.
//

import Defaults
import Scribe
import SwiftUI

@Loggable(style: .static)
enum SizePreservationResolver {

    /// Returns a modified frame if size preservation applies to this window/action, or nil if normal behavior should proceed.
    /// - Parameters:
    ///   - originalZoneFrame: The zone frame calculated by `applyFrameMultiplyValues`.
    ///   - direction: The window direction being applied.
    ///   - window: The target window.
    ///   - bounds: The screen bounds.
    ///   - overrideActive: Whether the user is holding the override modifier key.
    /// - Returns: A frame with preserved size positioned at the correct edge/corner, or nil if preservation doesn't apply.
    static func resolvedFrame(
        originalZoneFrame: CGRect,
        direction: WindowDirection,
        window: Window?,
        bounds: CGRect,
        overrideActive: Bool
    ) -> CGRect? {
        guard Defaults[.defaultWindowSizeEnabled], Defaults[.preserveWindowSize], !overrideActive else { return nil }

        guard let bundleID = window?.nsRunningApplication?.bundleIdentifier,
              let config = Defaults[.defaultWindowSizeConfigs].first(where: {
                  $0.bundleIdentifier == bundleID && $0.preserveSizeOnThrow && $0.isEnabled
              })
        else { return nil }

        let savedSize = CGSize(width: config.width, height: config.height)

        if let multipliers = direction.frameMultiplyValues {
            return positionInZone(savedSize: savedSize, zoneFrame: originalZoneFrame, multipliers: multipliers)
        }

        return nil
    }

    /// Returns a preserved-size frame for center-type actions, or nil if preservation doesn't apply.
    static func resolvedCenterFrame(
        window: Window?,
        bounds: CGRect,
        overrideActive: Bool
    ) -> CGSize? {
        guard Defaults[.defaultWindowSizeEnabled], Defaults[.preserveWindowSize], !overrideActive else { return nil }

        guard let bundleID = window?.nsRunningApplication?.bundleIdentifier,
              let config = Defaults[.defaultWindowSizeConfigs].first(where: {
                  $0.bundleIdentifier == bundleID && $0.preserveSizeOnThrow && $0.isEnabled
              })
        else { return nil }

        return CGSize(width: config.width, height: config.height)
    }

    /// Positions a window of `savedSize` within `zoneFrame` based on the zone's multiplier values.
    ///
    /// The positioning algorithm:
    /// - **X-axis**: Left-flush if zone starts at left edge, right-flush if zone ends at right edge, centered otherwise.
    /// - **Y-axis**: Top-flush if zone starts at top edge, bottom-flush if zone ends at bottom edge, centered otherwise.
    ///
    /// Examples:
    /// - Left half (0, 0, 0.5, 1.0): left-flush, vertically centered
    /// - Right half (0.5, 0, 0.5, 1.0): right-flush, vertically centered
    /// - Top half (0, 0, 1.0, 0.5): horizontally centered, top-flush
    /// - Top-right quarter (0.5, 0, 0.5, 0.5): right-flush, top-flush
    /// - Maximize (0, 0, 1.0, 1.0): centered both axes
    private static func positionInZone(savedSize: CGSize, zoneFrame: CGRect, multipliers: CGRect) -> CGRect {
        var origin = CGPoint.zero

        // X-axis positioning
        if multipliers.minX == 0, multipliers.width < 1.0 {
            // Left-aligned zone: flush left
            origin.x = zoneFrame.minX
        } else if multipliers.minX + multipliers.width >= 1.0, multipliers.minX > 0 {
            // Right-aligned zone: flush right
            origin.x = zoneFrame.maxX - savedSize.width
        } else {
            // Center zone or full-width: center horizontally
            origin.x = zoneFrame.midX - savedSize.width / 2
        }

        // Y-axis positioning
        if multipliers.minY == 0, multipliers.height < 1.0 {
            // Top-aligned zone: flush top
            origin.y = zoneFrame.minY
        } else if multipliers.minY + multipliers.height >= 1.0, multipliers.minY > 0 {
            // Bottom-aligned zone: flush bottom
            origin.y = zoneFrame.maxY - savedSize.height
        } else {
            // Center zone or full-height: center vertically
            origin.y = zoneFrame.midY - savedSize.height / 2
        }

        return CGRect(origin: origin, size: savedSize)
    }
}
