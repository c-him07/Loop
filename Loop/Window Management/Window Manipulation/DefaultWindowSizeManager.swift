//
//  DefaultWindowSizeManager.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-11.
//

import Carbon.HIToolbox
import Defaults
import Scribe
import SwiftUI

@Loggable
@MainActor
final class DefaultWindowSizeManager {
    static let shared = DefaultWindowSizeManager()
    private init() {}

    private var launchObserverTask: Task<Void, Never>?
    private var terminateObserverTask: Task<Void, Never>?
    private var settingsObservation: Defaults.Observation?
    private var configsObservation: Defaults.Observation?
    private var windowObservers: [pid_t: (observer: AXObserver, element: AXUIElement)] = [:]

    // Shortcut system
    private var shortcutMonitor: ActiveEventMonitor?
    private var pressedKeys: Set<CGKeyCode> = []
    // Cache: keybind → bundleIdentifier for O(1) lookup
    private var shortcutCache: [Set<CGKeyCode>: String] = [:]

    // Sticky size preservation override: tracks apps whose override has been "locked in"
    private var stickyOverriddenApps: Set<String> = []
    private var windowCheckTask: Task<Void, Never>?

    // MARK: - Sticky Size Preservation Override

    func addStickyOverride(for bundleID: String) {
        stickyOverriddenApps.insert(bundleID)
        log.info("Sticky override enabled for \(bundleID)")
        startWindowCheckIfNeeded()
    }

    func isStickyOverridden(bundleID: String) -> Bool {
        stickyOverriddenApps.contains(bundleID)
    }

    private func clearStickyOverride(for bundleID: String) {
        if stickyOverriddenApps.remove(bundleID) != nil {
            log.info("Sticky override cleared for \(bundleID)")
        }
    }

    private func startWindowCheckIfNeeded() {
        guard windowCheckTask == nil, !stickyOverriddenApps.isEmpty else { return }
        windowCheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                self.checkForClosedWindows()
                if self.stickyOverriddenApps.isEmpty {
                    self.windowCheckTask = nil
                    return
                }
            }
        }
    }

    private func checkForClosedWindows() {
        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return }

        var appsWithWindows: Set<String> = []
        for info in windowList {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0 else { continue }
            if let app = NSWorkspace.shared.runningApplications.first(where: { $0.processIdentifier == pid }),
               let bundleID = app.bundleIdentifier {
                appsWithWindows.insert(bundleID)
            }
        }

        for bundleID in stickyOverriddenApps where !appsWithWindows.contains(bundleID) {
            clearStickyOverride(for: bundleID)
        }
    }

    // MARK: - Lifecycle

    func start() {
        settingsObservation = Defaults.observe(.defaultWindowSizeEnabled) { [weak self] change in
            Task { @MainActor in
                if change.newValue {
                    self?.startObserving()
                } else {
                    self?.stopObserving()
                }
            }
        }

        if Defaults[.defaultWindowSizeEnabled] {
            startObserving()
        }
    }

    func stop() {
        settingsObservation?.invalidate()
        settingsObservation = nil
        configsObservation?.invalidate()
        configsObservation = nil
        stopObserving()
    }

    // MARK: - Observers

    private func startObserving() {
        guard launchObserverTask == nil else { return }

        // App launch observer (for auto mode)
        launchObserverTask = Task { [weak self] in
            let notifications = NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.didLaunchApplicationNotification
            )
            for await notification in notifications {
                guard !Task.isCancelled else { return }
                await self?.handleAppLaunch(notification)
            }
        }

        // App terminate observer (cleanup)
        terminateObserverTask = Task { [weak self] in
            let notifications = NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.didTerminateApplicationNotification
            )
            for await notification in notifications {
                guard !Task.isCancelled else { return }
                self?.handleAppTerminate(notification)
            }
        }

        // Register AXObservers for already-running apps that have "allNewWindows" mode
        registerExistingAppsForWindowCreation()

        // Start shortcut monitor
        rebuildShortcutCache()
        startShortcutMonitor()

        // Observe config changes to rebuild shortcut cache
        configsObservation = Defaults.observe(.defaultWindowSizeConfigs) { [weak self] _ in
            Task { @MainActor in
                self?.rebuildShortcutCache()
            }
        }
    }

    private func stopObserving() {
        launchObserverTask?.cancel()
        launchObserverTask = nil
        terminateObserverTask?.cancel()
        terminateObserverTask = nil
        configsObservation?.invalidate()
        configsObservation = nil
        windowCheckTask?.cancel()
        windowCheckTask = nil
        stickyOverriddenApps.removeAll()
        removeAllWindowObservers()
        stopShortcutMonitor()
    }

    // MARK: - Shortcut Monitor

    private func startShortcutMonitor() {
        guard shortcutMonitor == nil else { return }

        shortcutMonitor = ActiveEventMonitor(events: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self else { return .forward }

            let type = event.type

            if type == .flagsChanged {
                let flags = event.flags
                self.pressedKeys = self.pressedKeys.filter { !$0.isModifier }
                self.pressedKeys.formUnion(flags.keyCodes.map(\.baseModifier))
                return .forward
            }

            if type == .keyDown {
                let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
                self.pressedKeys.insert(keyCode)

                let allKeys = Set(self.pressedKeys.map(\.baseModifier))

                // Check per-app shortcuts
                if let bundleID = self.shortcutCache[allKeys] {
                    Task { @MainActor in
                        self.handleShortcutTriggered(bundleID: bundleID)
                    }
                    return .ignore
                }

                // Check global shortcut
                let globalShortcut = Defaults[.defaultWindowSizeGlobalShortcut]
                if !globalShortcut.isEmpty, allKeys == globalShortcut {
                    Task { @MainActor in
                        self.handleGlobalShortcutTriggered()
                    }
                    return .ignore
                }
            }

            if type == .keyUp {
                let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
                self.pressedKeys.remove(keyCode)
            }

            return .forward
        }

        shortcutMonitor?.start()
    }

    private func stopShortcutMonitor() {
        shortcutMonitor?.stop()
        shortcutMonitor = nil
        pressedKeys.removeAll()
    }

    private func rebuildShortcutCache() {
        shortcutCache.removeAll()
        for config in Defaults[.defaultWindowSizeConfigs] where config.isEnabled && !config.keybind.isEmpty {
            shortcutCache[config.keybind] = config.bundleIdentifier
        }
    }

    // MARK: - Shortcut Handling

    private func handleShortcutTriggered(bundleID: String) {
        guard let config = Defaults[.defaultWindowSizeConfigs].first(where: { $0.bundleIdentifier == bundleID }),
              config.isEnabled else {
            return
        }

        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
            return // App not running, do nothing
        }

        let pid = app.processIdentifier

        guard let window = try? Window(pid: pid) else {
            return // No window, do nothing
        }

        let currentFrame = window.frame
        let targetFrame = computeTargetFrame(config: config, windowFrame: currentFrame)

        // Shortcut mode: always apply immediately (no check-then-fix)
        log.info("Shortcut triggered: applying default size to \(config.appName)")
        window.setFrame(targetFrame)
        clearStickyOverride(for: bundleID)

        if config.shortcutFocusBehavior == .bringToFront {
            window.focus()
        }
    }

    private func handleGlobalShortcutTriggered() {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontApp.bundleIdentifier else {
            return
        }

        guard let config = Defaults[.defaultWindowSizeConfigs].first(where: { $0.bundleIdentifier == bundleID }),
              config.isEnabled else {
            return // Not configured or disabled, silently ignore
        }

        let pid = frontApp.processIdentifier
        guard let window = try? Window(pid: pid) else {
            return
        }

        let currentFrame = window.frame
        let targetFrame = computeTargetFrame(config: config, windowFrame: currentFrame)

        log.info("Global shortcut: applying default size to \(config.appName)")
        window.setFrame(targetFrame)
        clearStickyOverride(for: bundleID)
    }

    // MARK: - App Launch Handling

    private func handleAppLaunch(_ notification: Notification) async {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleID = app.bundleIdentifier else {
            return
        }

        // Skip Loop itself
        if bundleID == Bundle.main.bundleIdentifier { return }

        // Skip excluded apps
        let excludedBundleIDs = Defaults[.excludedApps].compactMap { url in
            NSMetadataItem(url: url)?.value(forAttribute: NSMetadataItemCFBundleIdentifierKey) as? String
        }
        if excludedBundleIDs.contains(bundleID) { return }

        guard let config = Defaults[.defaultWindowSizeConfigs].first(where: { $0.bundleIdentifier == bundleID }),
              config.isEnabled,
              config.triggerMode == .auto else {
            return
        }

        log.info("App launched with default window size config: \(config.appName)")

        // Wait for the window to appear (retry loop)
        await applyDefaultSizeAfterLaunch(app: app, config: config)

        // If allNewWindows mode, register AXObserver for future windows
        if config.applyMode == .allNewWindows {
            registerWindowCreationObserver(for: app, config: config)
        }
    }

    private func applyDefaultSizeAfterLaunch(app: NSRunningApplication, config: DefaultWindowSizeConfig) async {
        let pid = app.processIdentifier

        // Retry loop: check every 0.2s for up to 3 seconds
        for _ in 0..<15 {
            do {
                let window = try Window(pid: pid)
                let currentFrame = window.frame

                let targetFrame = computeTargetFrame(config: config, windowFrame: currentFrame)

                // Check-then-fix: only resize if not matching (within 2px tolerance)
                if !framesMatch(currentFrame, targetFrame) {
                    log.info("Applying default size to \(config.appName): \(targetFrame)")
                    window.setFrame(targetFrame)
                } else {
                    log.info("Window already matches default size for \(config.appName)")
                }
                clearStickyOverride(for: config.bundleIdentifier)
                return
            } catch {
                try? await Task.sleep(for: .milliseconds(200))
            }
        }

        log.warn("Could not find window for \(config.appName) after 3 seconds")
    }

    // MARK: - Frame Computation

    func computeTargetFrame(config: DefaultWindowSizeConfig, windowFrame: CGRect) -> CGRect {
        let screen = screenContaining(frame: windowFrame) ?? NSScreen.main ?? NSScreen.screens[0]
        let screenFrame = screen.cgSafeScreenFrame

        let sameScreen = abs(screenFrame.width - config.capturedScreenWidth) < 1.0
                      && abs(screenFrame.height - config.capturedScreenHeight) < 1.0
        let useProportional = config.positionMode == .proportional || !sameScreen

        var targetFrame: CGRect

        if useProportional {
            let xRatio = (config.x - config.capturedScreenOriginX) / config.capturedScreenWidth
            let yRatio = (config.y - config.capturedScreenOriginY) / config.capturedScreenHeight
            let wRatio = config.width / config.capturedScreenWidth
            let hRatio = config.height / config.capturedScreenHeight

            let newX = screenFrame.origin.x + (xRatio * screenFrame.width)
            let newY = screenFrame.origin.y + (yRatio * screenFrame.height)
            let newW = wRatio * screenFrame.width
            let newH = hRatio * screenFrame.height

            targetFrame = CGRect(x: newX, y: newY, width: newW, height: newH)
        } else {
            targetFrame = CGRect(x: config.x, y: config.y, width: config.width, height: config.height)
        }

        targetFrame = clampToScreen(targetFrame, screenFrame: screenFrame)

        return targetFrame
    }

    private func clampToScreen(_ frame: CGRect, screenFrame: CGRect) -> CGRect {
        var result = frame

        result.size.width = min(result.size.width, screenFrame.width)
        result.size.height = min(result.size.height, screenFrame.height)

        if result.maxX > screenFrame.maxX {
            result.origin.x = screenFrame.maxX - result.width
        }
        if result.minX < screenFrame.minX {
            result.origin.x = screenFrame.minX
        }
        if result.maxY > screenFrame.maxY {
            result.origin.y = screenFrame.maxY - result.height
        }
        if result.minY < screenFrame.minY {
            result.origin.y = screenFrame.minY
        }

        return result
    }

    private func framesMatch(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.origin.x - b.origin.x) <= 2
            && abs(a.origin.y - b.origin.y) <= 2
            && abs(a.width - b.width) <= 2
            && abs(a.height - b.height) <= 2
    }

    private func screenContaining(frame: CGRect) -> NSScreen? {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return NSScreen.screens.first { $0.displayBounds.contains(center) }
    }

    // MARK: - AXObserver for "All New Windows" Mode

    private func registerExistingAppsForWindowCreation() {
        let configs = Defaults[.defaultWindowSizeConfigs]
        for config in configs where config.isEnabled && config.triggerMode == .auto && config.applyMode == .allNewWindows {
            if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == config.bundleIdentifier }) {
                registerWindowCreationObserver(for: app, config: config)
            }
        }
    }

    private func registerWindowCreationObserver(for app: NSRunningApplication, config: DefaultWindowSizeConfig) {
        let pid = app.processIdentifier
        guard windowObservers[pid] == nil else { return }

        var observer: AXObserver?
        let result = AXObserverCreate(pid, { (_, element, _, refcon) in
            guard let refcon else { return }
            let manager = Unmanaged<DefaultWindowSizeManager>.fromOpaque(refcon).takeUnretainedValue()
            Task { @MainActor in
                manager.handleWindowCreated(element: element)
            }
        }, &observer)

        guard result == .success, let observer else {
            log.warn("Failed to create AXObserver for \(config.appName)")
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXObserverAddNotification(observer, appElement, kAXWindowCreatedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)

        windowObservers[pid] = (observer: observer, element: appElement)
        log.info("Registered window creation observer for \(config.appName)")
    }

    private func handleWindowCreated(element: AXUIElement) {
        guard let window = try? Window(element: element),
              let bundleID = window.nsRunningApplication?.bundleIdentifier,
              let config = Defaults[.defaultWindowSizeConfigs].first(where: { $0.bundleIdentifier == bundleID }),
              config.isEnabled else {
            return
        }

        let currentFrame = window.frame
        let targetFrame = computeTargetFrame(config: config, windowFrame: currentFrame)

        if !framesMatch(currentFrame, targetFrame) {
            log.info("Applying default size to new window of \(config.appName)")
            window.setFrame(targetFrame)
        }
    }

    // MARK: - App Termination

    private func handleAppTerminate(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        if let bundleID = app.bundleIdentifier {
            clearStickyOverride(for: bundleID)
        }
        removeWindowObserver(for: app.processIdentifier)
    }

    private func removeWindowObserver(for pid: pid_t) {
        guard let entry = windowObservers.removeValue(forKey: pid) else { return }
        AXObserverRemoveNotification(entry.observer, entry.element, kAXWindowCreatedNotification as CFString)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(entry.observer), .defaultMode)
    }

    private func removeAllWindowObservers() {
        for pid in windowObservers.keys {
            removeWindowObserver(for: pid)
        }
    }

    // MARK: - Capture

    @discardableResult
    func captureAndSaveFrontmostWindow() -> Bool {
        // Find the frontmost app that isn't Loop itself.
        // When called from settings, Loop is frontmost, so we need the app behind it.
        let targetApp = resolveTargetApp()

        guard let targetApp, let bundleID = targetApp.bundleIdentifier else {
            log.warn("Cannot capture: no valid frontmost app")
            return false
        }

        let pid = targetApp.processIdentifier
        guard let window = try? Window(pid: pid) else {
            log.warn("Cannot capture: no window found for \(targetApp.localizedName ?? "unknown")")
            return false
        }

        let frame = window.frame
        let appName = targetApp.localizedName ?? bundleID

        let screen = screenContaining(frame: frame) ?? NSScreen.main ?? NSScreen.screens[0]
        let screenFrame = screen.cgSafeScreenFrame

        let config = DefaultWindowSizeConfig(
            bundleIdentifier: bundleID,
            appName: appName,
            isEnabled: true,
            width: frame.width,
            height: frame.height,
            x: frame.origin.x,
            y: frame.origin.y,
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

        var configs = Defaults[.defaultWindowSizeConfigs]

        if let existingIndex = configs.firstIndex(where: { $0.bundleIdentifier == bundleID }) {
            var updatedConfig = config
            updatedConfig.preserveSizeOnThrow = configs[existingIndex].preserveSizeOnThrow
            configs[existingIndex] = updatedConfig
        } else {
            guard configs.count < 25 else {
                log.warn("Cannot add more apps: limit of 25 reached")
                return false
            }
            configs.append(config)
        }

        Defaults[.defaultWindowSizeConfigs] = configs
        log.info("Captured default window size for \(appName): \(frame)")
        return true
    }

    func frontmostAppHasConfig() -> (hasConfig: Bool, appName: String?) {
        let targetApp = resolveTargetApp()
        guard let targetApp, let bundleID = targetApp.bundleIdentifier else {
            return (false, nil)
        }
        let hasConfig = Defaults[.defaultWindowSizeConfigs].contains(where: { $0.bundleIdentifier == bundleID })
        return (hasConfig, targetApp.localizedName)
    }

    /// Returns the frontmost app, skipping Loop itself if its settings window is in front.
    private func resolveTargetApp() -> NSRunningApplication? {
        let frontApp = NSWorkspace.shared.frontmostApplication
        if let frontApp, frontApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            return frontApp
        }
        let loopPID = ProcessInfo.processInfo.processIdentifier
        if let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for windowInfo in windowList {
                guard let ownerPID = windowInfo[kCGWindowOwnerPID as String] as? pid_t,
                      ownerPID != loopPID,
                      let layer = windowInfo[kCGWindowLayer as String] as? Int,
                      layer == 0 else {
                    continue
                }
                return NSWorkspace.shared.runningApplications.first { $0.processIdentifier == ownerPID }
            }
        }
        return nil
    }
}
