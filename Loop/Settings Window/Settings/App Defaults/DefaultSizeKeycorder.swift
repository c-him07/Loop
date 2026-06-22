//
//  DefaultSizeKeycorder.swift
//  Loop
//
//  Created by Anson Chu on 2026-02-11.
//

import Carbon.HIToolbox
import Defaults
import Luminare
import SwiftUI

struct DefaultSizeKeycorder: View {
    let keyLimit: Int = 6

    @Binding private var validCurrentKeybind: Set<CGKeyCode>
    @State private var selectionKeybind: Set<CGKeyCode>

    @State private var eventMonitor: LocalEventMonitor?
    @State private var isActive: Bool = false
    @State private var shouldShake: Bool = false
    @State private var shouldError: Bool = false
    @State private var errorMessage: LocalizedStringKey = .init(String(""))

    @State private var isHovering: Bool = false

    /// The bundle ID of the app this keycorder is recording for (to exclude from conflict checks)
    let currentBundleID: String?

    /// When true, the keycorder fills its container: the recorded keys / "Record Shortcut"
    /// label are centered (so they line up over the control below), and the clear button is
    /// pinned to the trailing edge — excluded from that centering.
    let fillsWidth: Bool

    init(keybind: Binding<Set<CGKeyCode>>, currentBundleID: String? = nil, fillsWidth: Bool = false) {
        self._validCurrentKeybind = keybind
        self._selectionKeybind = State(initialValue: keybind.wrappedValue)
        self.currentBundleID = currentBundleID
        self.fillsWidth = fillsWidth
    }

    var body: some View {
        Group {
            if fillsWidth {
                ZStack(alignment: .trailing) {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        recordButton
                        Spacer(minLength: 0)
                    }

                    if !validCurrentKeybind.isEmpty {
                        clearButton
                            // Small inset so the clear button isn't crammed against the
                            // trailing edge (doesn't affect the centered keys).
                            .padding(.trailing, 6)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    recordButton

                    if !validCurrentKeybind.isEmpty {
                        clearButton
                    }
                }
            }
        }
        .luminareCornerRadius(8)
        .onChange(of: validCurrentKeybind) { _ in
            if selectionKeybind != validCurrentKeybind {
                selectionKeybind = validCurrentKeybind
            }
        }
    }

    @ViewBuilder
    private var recordButton: some View {
        Button {
            guard !isActive else { return }
            startObservingKeys()
        } label: {
            if selectionKeybind.isEmpty {
                Text(isActive ? "\(Image(systemName: "ellipsis"))" : "Record Shortcut")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .font(.callout)
            } else {
                HStack(spacing: 4) {
                    let sortedKeys = selectionKeybind.sorted { (a: CGKeyCode, b: CGKeyCode) in
                        if a.isModifier, !b.isModifier { return true }
                        if !a.isModifier, b.isModifier { return false }
                        return a < b
                    }

                    ForEach(sortedKeys, id: \.self) { key in
                        if let systemImage = key.modifierSystemImage {
                            Text("\(Image(systemName: systemImage))")
                        } else if let humanReadable = key.humanReadable {
                            // Always display letters capitalized (symbols/F-keys are unaffected).
                            Text(humanReadable.uppercased())
                        }
                    }
                    .frame(width: 27, height: 27)
                    .font(.callout)
                    .luminareSurface(isHovering: isHovering)
                }
                .contentShape(.rect)
            }
        }
        .modifier(ShakeEffect(shakes: shouldShake ? 2 : 0))
        .animation(Animation.default, value: shouldShake)
        .popover(isPresented: $shouldError, arrowEdge: .bottom) {
            Text(errorMessage)
                .multilineTextAlignment(.center)
                .padding(8)
        }
        .onHover { hovering in
            isHovering = hovering
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var clearButton: some View {
        Button {
            validCurrentKeybind = []
            selectionKeybind = []
        } label: {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }

    func startObservingKeys() {
        selectionKeybind = []
        isActive = true

        LoopManager.shared.keybindTrigger.stop()

        eventMonitor = LocalEventMonitor(events: [.keyDown, .keyUp]) { event in
            if event.type == .keyDown, !event.isARepeat {
                if event.keyCode == .kVK_Escape {
                    finishedObservingKeys(wasForced: true)
                    return nil
                }

                handleKeyDown(with: event)
            }

            if event.type == .keyUp {
                finishedObservingKeys()
                return nil
            }

            return nil
        }

        eventMonitor!.start()
    }

    func handleKeyDown(with event: NSEvent) {
        let currentKeys = selectionKeybind + [event.keyCode]
            .map { $0.baseKey(flags: event.modifierFlags) }

        var flags = CGEventFlags(
            cocoaFlags: event.modifierFlags
                .intersection(.deviceIndependentFlagsMask)
        )

        if event.keyCode.isFnSpecialKey {
            flags.remove(.maskSecondaryFn)
        }

        let validModifiers = flags.keyCodes

        let finalKeys = Set(currentKeys + validModifiers)

        shouldError = false

        guard finalKeys.count <= keyLimit else {
            errorMessage = "You can only use up to \(keyLimit) keys in a keybind."
            shake()
            shouldError = true
            return
        }

        selectionKeybind = finalKeys
    }

    func finishedObservingKeys(wasForced: Bool = false) {
        isActive = false
        let willSet = !wasForced && checkValidKeybindConditions()

        if willSet {
            validCurrentKeybind = selectionKeybind
        } else {
            selectionKeybind = validCurrentKeybind
        }

        eventMonitor?.stop()
        eventMonitor = nil

        Task {
            await LoopManager.shared.keybindTrigger.start()
        }
    }

    private func checkValidKeybindConditions() -> Bool {
        if validCurrentKeybind == selectionKeybind {
            return false
        }

        // Require at least one modifier key
        if selectionKeybind.filter(\.isModifier).isEmpty {
            errorMessage = "Please include at least one modifier key."
            shake()
            shouldError = true
            return false
        }

        // Require at least one non-modifier key
        if selectionKeybind.filter({ !$0.isModifier }).isEmpty {
            errorMessage = "Please include at least one regular key."
            shake()
            shouldError = true
            return false
        }

        // Check conflicts with Loop's keybinds
        let triggerKey = Defaults[.triggerKey]
        for keybind in Defaults[.keybinds] {
            let effectiveExisting = keybind.bypassTriggerKey == true
                ? keybind.keybind
                : triggerKey.union(keybind.keybind)

            if selectionKeybind == effectiveExisting {
                if let name = keybind.name, !name.isEmpty {
                    errorMessage = "That shortcut is already used by \(name)."
                } else {
                    errorMessage = "That shortcut is already used by Loop."
                }
                shake()
                shouldError = true
                return false
            }
        }

        // Check conflicts with other default window size shortcuts
        for config in Defaults[.defaultWindowSizeConfigs] {
            // Skip the current app being edited
            if let currentBundleID, config.bundleIdentifier == currentBundleID {
                continue
            }
            if !config.keybind.isEmpty, config.keybind == selectionKeybind {
                errorMessage = "That shortcut is already used by \(config.appName)."
                shake()
                shouldError = true
                return false
            }
        }

        // Check conflict with global shortcut
        let globalShortcut = Defaults[.defaultWindowSizeGlobalShortcut]
        if !globalShortcut.isEmpty, globalShortcut == selectionKeybind {
            errorMessage = "That shortcut is already used as the global shortcut."
            shake()
            shouldError = true
            return false
        }

        return true
    }

    private func shake() {
        Task {
            shouldShake.toggle()
        }
    }
}
