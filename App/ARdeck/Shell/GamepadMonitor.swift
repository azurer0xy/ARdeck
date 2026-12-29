// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
@preconcurrency import GameController
import Foundation
import Combine
import ARdeckCore

@MainActor
final class GamepadMonitor: ObservableObject {
    weak var model: DeckShellModel?

    private var previousButtons: [ObjectIdentifier: Set<ShellButton>] = [:]
    private var menuTasks: [Task<Void, Never>] = []
    private var lastMenuTap: Date?
    private var observers: [NSObjectProtocol] = []

    func start() {
        stop()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            guard let controller = note.object as? GCController else { return }
            Task { @MainActor in self?.attach(controller) }
        })
        observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
            guard let controller = note.object as? GCController else { return }
            Task { @MainActor in self?.detach(controller) }
        })
        GCController.controllers().forEach(attach)
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        menuTasks.forEach { $0.cancel() }
        menuTasks.removeAll()
    }

    private func attach(_ controller: GCController) {
        controller.controllerPausedHandler = { [weak self] _ in
            Task { @MainActor in self?.model?.openOverlay(.inGame) }
        }
        guard let gamepad = controller.extendedGamepad else { return }
        let kind = ControllerKind.infer(vendorName: controller.vendorName)
        model?.controllerKind = kind
        model?.connectedControllerName = controller.vendorName
        let key = ObjectIdentifier(controller)
        previousButtons[key] = []

        gamepad.valueChangedHandler = { [weak self] pad, _ in
            let snapshot = Self.snapshot(from: pad)
            Task { @MainActor in
                guard let self else { return }
                let old = self.previousButtons[key] ?? []
                let newlyPressed = snapshot.subtracting(old)
                self.previousButtons[key] = snapshot
                for button in newlyPressed.sorted(by: { $0.rawValue < $1.rawValue }) {
                    if button == .guide {
                        self.handleMenuPress(vendorID: controller.vendorName ?? "pad")
                    } else {
                        self.model?.handleGamepadButton(button, vendorID: controller.vendorName ?? "pad")
                    }
                }
            }
        }
    }

    private func detach(_ controller: GCController) {
        let key = ObjectIdentifier(controller)
        previousButtons.removeValue(forKey: key)
        if GCController.controllers().isEmpty {
            model?.connectedControllerName = nil
        }
    }

    /// buttonMenu is the platform's menu/guide-equivalent button; debounced into
    /// single tap (Steam menu), double tap (Quick Access) and long hold (Power).
    private func handleMenuPress(vendorID: String) {
        menuTasks.forEach { $0.cancel() }
        menuTasks.removeAll()
        let now = Date()
        if let last = lastMenuTap, now.timeIntervalSince(last) < 0.32 {
            lastMenuTap = nil
            model?.handleGamepadButton(.guideDouble, vendorID: vendorID)
            return
        }
        lastMenuTap = now
        menuTasks.append(Task { [weak self] in
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            self?.model?.handleGamepadButton(.guide, vendorID: vendorID)
        })
        menuTasks.append(Task { [weak self] in
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            self?.model?.handleGamepadButton(.guideLong, vendorID: vendorID)
        })
    }

    nonisolated private static func snapshot(from pad: GCExtendedGamepad) -> Set<ShellButton> {
        var set = Set<ShellButton>()
        if pad.buttonA.isPressed { set.insert(.a) }
        if pad.buttonB.isPressed { set.insert(.b) }
        if pad.buttonX.isPressed { set.insert(.x) }
        if pad.buttonY.isPressed { set.insert(.y) }
        if pad.leftShoulder.isPressed { set.insert(.lb) }
        if pad.rightShoulder.isPressed { set.insert(.rb) }
        if pad.leftTrigger.value > 0.5 { set.insert(.lt) }
        if pad.rightTrigger.value > 0.5 { set.insert(.rt) }
        if pad.buttonMenu.isPressed { set.insert(.guide) }
        if pad.buttonOptions?.isPressed == true { set.insert(.start) }
        if pad.dpad.up.isPressed || pad.leftThumbstick.yAxis.value > 0.65 { set.insert(.up) }
        if pad.dpad.down.isPressed || pad.leftThumbstick.yAxis.value < -0.65 { set.insert(.down) }
        if pad.dpad.left.isPressed || pad.leftThumbstick.xAxis.value < -0.65 { set.insert(.left) }
        if pad.dpad.right.isPressed || pad.leftThumbstick.xAxis.value > 0.65 { set.insert(.right) }
        return set
    }
}
