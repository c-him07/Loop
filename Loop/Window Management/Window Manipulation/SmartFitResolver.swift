//
//  SmartFitResolver.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-10.
//

import Defaults
import Scribe
import SwiftUI

@Loggable(style: .static)
enum SmartFitResolver {

    private static let supportedHalves: [WindowDirection] = [
        .leftHalf, .rightHalf, .topHalf, .bottomHalf
    ]

    /// After a window has been resized to a half zone, check for overlap with
    /// the neighbor on the opposite half and adjust either window to fit.
    ///
    /// Handles two cases:
    /// 1. The thrown window exceeded its zone (e.g. Discord's min width > 50%) → shrink the neighbor
    /// 2. The neighbor already exceeds its half (e.g. Discord is already wider) → shrink the thrown window
    static func adjustNeighborIfNeeded(
        for window: Window,
        direction: WindowDirection,
        targetFrame: CGRect,
        bounds: CGRect
    ) {
        guard Defaults[.smartFitEnabled] else { return }
        guard supportedHalves.contains(direction) else { return }

        guard let neighbor = findNeighbor(
            excludingWindow: window,
            direction: direction,
            bounds: bounds
        ) else {
            log.info("Smart Fit: no neighbor found on opposite half")
            return
        }

        let thrownActualFrame = window.frame
        let neighborFrame = neighbor.frame
        let isHorizontal = direction == .leftHalf || direction == .rightHalf

        // Case 1: The thrown window exceeded its zone → shrink the neighbor
        let thrownExceeded: Bool
        if isHorizontal {
            thrownExceeded = thrownActualFrame.width > targetFrame.width + 1
        } else {
            thrownExceeded = thrownActualFrame.height > targetFrame.height + 1
        }

        if thrownExceeded {
            log.info("Smart Fit: thrown window exceeded zone, adjusting neighbor")

            let adjustedFrame = calculateRemainingFrame(
                fixedFrame: thrownActualFrame,
                direction: direction,
                bounds: bounds
            )

            guard let adjustedFrame else {
                log.info("Smart Fit: neighbor can't fit within minimum percentage, skipping")
                return
            }

            log.info("Smart Fit: adjusting neighbor \(neighbor) to \(adjustedFrame)")
            neighbor.setFrameSynchronously(adjustedFrame)
            return
        }

        // Case 2: The neighbor already spills into the thrown window's zone → shrink the thrown window
        let overlap: Bool
        if isHorizontal {
            switch direction {
            case .leftHalf:
                overlap = neighborFrame.minX < thrownActualFrame.maxX
            case .rightHalf:
                overlap = neighborFrame.maxX > thrownActualFrame.minX
            default:
                overlap = false
            }
        } else {
            switch direction {
            case .topHalf:
                overlap = neighborFrame.minY < thrownActualFrame.maxY
            case .bottomHalf:
                overlap = neighborFrame.maxY > thrownActualFrame.minY
            default:
                overlap = false
            }
        }

        guard overlap else {
            log.info("Smart Fit: no overlap detected, no adjustment needed")
            return
        }

        log.info("Smart Fit: neighbor overlaps thrown window's zone, adjusting thrown window")

        // Calculate the opposite direction for the neighbor's perspective
        let neighborDirection = oppositeDirection(direction)

        let adjustedFrame = calculateRemainingFrame(
            fixedFrame: neighborFrame,
            direction: neighborDirection,
            bounds: bounds
        )

        guard let adjustedFrame else {
            log.info("Smart Fit: thrown window can't fit within minimum percentage, skipping")
            return
        }

        log.info("Smart Fit: adjusting thrown window to \(adjustedFrame)")
        window.setFrameSynchronously(adjustedFrame)
    }

    /// Returns the opposite half direction.
    private static func oppositeDirection(_ direction: WindowDirection) -> WindowDirection {
        switch direction {
        case .leftHalf: .rightHalf
        case .rightHalf: .leftHalf
        case .topHalf: .bottomHalf
        case .bottomHalf: .topHalf
        default: direction
        }
    }

    // MARK: - Neighbor Detection

    /// Find the closest window on the opposite half of the screen.
    /// Only considers windows that are actually arranged on the same axis.
    /// For left/right throws: neighbor must span most of the screen height (arranged as a column).
    /// For top/bottom throws: neighbor must span most of the screen width (arranged as a row).
    private static func findNeighbor(
        excludingWindow window: Window,
        direction: WindowDirection,
        bounds: CGRect
    ) -> Window? {
        let allWindows = WindowUtility.windowList().filter {
            $0.cgWindowID != window.cgWindowID
        }

        let isHorizontal = direction == .leftHalf || direction == .rightHalf

        // Threshold: neighbor must cover at least 50% of the screen on the perpendicular axis
        // to be considered a valid half-pair partner.
        let axisThreshold: CGFloat = 0.5

        // Threshold: if a window covers more than 85% of the screen on BOTH axes,
        // it's effectively full-screen/maximized and should not be a Smart Fit neighbor.
        let fullScreenThreshold: CGFloat = 0.85

        // Tolerance for edge-docking check (in points). A window must have its outer edge
        // within this distance of the screen edge to be considered "docked" to that side.
        let edgeTolerance: CGFloat = 20

        if isHorizontal {
            let screenMidX = bounds.midX

            let neighborsOnOppositeSide = allWindows.filter { neighbor in
                let frame = neighbor.frame
                guard frame.intersects(bounds) else { return false }

                // Skip full-screen/maximized windows — they aren't half-pair partners
                let widthCoverage = frame.width / bounds.width
                let heightCoverage = frame.height / bounds.height
                if widthCoverage >= fullScreenThreshold && heightCoverage >= fullScreenThreshold {
                    return false
                }

                // Neighbor must span a significant portion of the screen height
                // (i.e. it's arranged as a column, not a row)
                guard heightCoverage >= axisThreshold else { return false }

                // Neighbor must be docked to the opposite screen edge (not floating/centered).
                // For left half throw → neighbor on right must have right edge near screen right.
                // For right half throw → neighbor on left must have left edge near screen left.
                switch direction {
                case .leftHalf:
                    return frame.midX >= screenMidX
                        && abs(frame.maxX - bounds.maxX) <= edgeTolerance
                case .rightHalf:
                    return frame.midX < screenMidX
                        && abs(frame.minX - bounds.minX) <= edgeTolerance
                default:
                    return false
                }
            }

            return neighborsOnOppositeSide.min(by: { a, b in
                abs(a.frame.midX - screenMidX) < abs(b.frame.midX - screenMidX)
            })
        } else {
            let screenMidY = bounds.midY

            let neighborsOnOppositeSide = allWindows.filter { neighbor in
                let frame = neighbor.frame
                guard frame.intersects(bounds) else { return false }

                // Skip full-screen/maximized windows — they aren't half-pair partners
                let widthCoverage = frame.width / bounds.width
                let heightCoverage = frame.height / bounds.height
                if widthCoverage >= fullScreenThreshold && heightCoverage >= fullScreenThreshold {
                    return false
                }

                // Neighbor must span a significant portion of the screen width
                // (i.e. it's arranged as a row, not a column)
                guard widthCoverage >= axisThreshold else { return false }

                // Neighbor must be docked to the opposite screen edge.
                // For top half throw → neighbor on bottom must have bottom edge near screen bottom.
                // For bottom half throw → neighbor on top must have top edge near screen top.
                switch direction {
                case .topHalf:
                    return frame.midY >= screenMidY
                        && abs(frame.maxY - bounds.maxY) <= edgeTolerance
                case .bottomHalf:
                    return frame.midY < screenMidY
                        && abs(frame.minY - bounds.minY) <= edgeTolerance
                default:
                    return false
                }
            }

            return neighborsOnOppositeSide.min(by: { a, b in
                abs(a.frame.midY - screenMidY) < abs(b.frame.midY - screenMidY)
            })
        }
    }

    // MARK: - Frame Calculation

    /// Calculate the frame for the window on the opposite side of the fixed window.
    /// The `direction` parameter indicates which half the *fixed* window occupies.
    /// Returns nil if the remaining space is below the user's minimum percentage.
    private static func calculateRemainingFrame(
        fixedFrame: CGRect,
        direction: WindowDirection,
        bounds: CGRect
    ) -> CGRect? {
        let minPercentage = Defaults[.smartFitMinimumPercentage] / 100.0
        let isHorizontal = direction == .leftHalf || direction == .rightHalf

        if isHorizontal {
            let minWidth = bounds.width * minPercentage

            switch direction {
            case .leftHalf:
                // Fixed window is on left → remaining space is to the right
                let remainingWidth = bounds.maxX - fixedFrame.maxX
                if remainingWidth < minWidth { return nil }
                return CGRect(
                    x: fixedFrame.maxX,
                    y: bounds.origin.y,
                    width: remainingWidth,
                    height: bounds.height
                )
            case .rightHalf:
                // Fixed window is on right → remaining space is to the left
                let remainingWidth = fixedFrame.minX - bounds.minX
                if remainingWidth < minWidth { return nil }
                return CGRect(
                    x: bounds.origin.x,
                    y: bounds.origin.y,
                    width: remainingWidth,
                    height: bounds.height
                )
            default:
                return nil
            }
        } else {
            let minHeight = bounds.height * minPercentage

            switch direction {
            case .topHalf:
                // Fixed window is on top → remaining space is below
                let remainingHeight = bounds.maxY - fixedFrame.maxY
                if remainingHeight < minHeight { return nil }
                return CGRect(
                    x: bounds.origin.x,
                    y: fixedFrame.maxY,
                    width: bounds.width,
                    height: remainingHeight
                )
            case .bottomHalf:
                // Fixed window is on bottom → remaining space is above
                let remainingHeight = fixedFrame.minY - bounds.minY
                if remainingHeight < minHeight { return nil }
                return CGRect(
                    x: bounds.origin.x,
                    y: bounds.origin.y,
                    width: bounds.width,
                    height: remainingHeight
                )
            default:
                return nil
            }
        }
    }
}
