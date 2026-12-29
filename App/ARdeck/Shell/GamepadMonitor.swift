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
    private var previousMenuDown: [ObjectIdentifier: Bool] = [:]
    private var guideRecognizers: [ObjectIdentifier: GuideGestureRecognizer] = [:]
    private var longPressTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var repeatDirections: [ObjectIdentifier: ShellButton] = [:]
    private var repeatTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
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
        longPressTasks.values.forEach { $0.cancel() }
        longPressTasks.removeAll()
        repeatTasks.values.forEach { $0.cancel() }
        repeatTasks.removeAll()
        repeatDirections.removeAll()
        guideRecognizers.removeAll()
        previousMenuDown.removeAll()
        previousButtons.removeAll()
    }

    private func attach(_ controller: GCController) {
        guard let gamepad = controller.extendedGamepad else { return }
        let kind = ControllerKind.infer(vendorName: controller.vendorName)
        model?.controllerKind = kind
        model?.connectedControllerName = controller.vendorName
        let key = ObjectIdentifier(controller)
        let vendorID = controller.vendorName ?? "pad"
        previousButtons[key] = []
        previousMenuDown[key] = false
        guideRecognizers[key] = GuideGestureRecognizer()

        gamepad.valueChangedHandler = { [weak self] pad, _ in
            let snapshot = Self.snapshot(from: pad)
            let menuDown = pad.buttonMenu.isPressed
            let now = Date().timeIntervalSinceReferenceDate
            Task { @MainActor in
                guard let self else { return }
                self.handleMenuState(menuDown: menuDown, key: key, vendorID: vendorID, now: now)
                let old = self.previousButtons[key] ?? []
                let newlyPressed = snapshot.subtracting(old)
                self.previousButtons[key] = snapshot
                for button in newlyPressed.sorted(by: { $0.rawValue < $1.rawValue }) {
                    self.model?.handleGamepadButton(button, vendorID: vendorID)
                }
                self.updateDirectionRepeat(snapshot: snapshot, key: key, vendorID: vendorID)
            }
        }
    }

    private func detach(_ controller: GCController) {
        let key = ObjectIdentifier(controller)
        previousButtons.removeValue(forKey: key)
        previousMenuDown.removeValue(forKey: key)
        guideRecognizers.removeValue(forKey: key)
        longPressTasks[key]?.cancel()
        longPressTasks.removeValue(forKey: key)
        repeatTasks[key]?.cancel()
        repeatTasks.removeValue(forKey: key)
        repeatDirections.removeValue(forKey: key)
        if GCController.controllers().isEmpty {
            model?.connectedControllerName = nil
        }
    }

    /// Forwards raw Guide press/release/hold into the pure `GuideGestureRecognizer`
    /// and maps its gestures onto Shell buttons: tap = Steam menu, double tap =
    /// Quick Access, long hold = Power menu. A short press only fires on release,
    /// so a single tap can never chain into a long-press Power menu.
    private func handleMenuState(menuDown: Bool, key: ObjectIdentifier, vendorID: String, now: Double) {
        let wasDown = previousMenuDown[key] ?? false
        guard menuDown != wasDown else { return }
        previousMenuDown[key] = menuDown
        var recognizer = guideRecognizers[key] ?? GuideGestureRecognizer()

        if menuDown {
            let gestures = recognizer.press(at: now)
            guideRecognizers[key] = recognizer
            emit(gestures, vendorID: vendorID)
            longPressTasks[key]?.cancel()
            let threshold = recognizer.longPressThreshold
            longPressTasks[key] = Task { [weak self] in
                let nanos = UInt64(max(0, threshold) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled, let self else { return }
                guard var current = self.guideRecognizers[key], current.isPressed else { return }
                let fired = current.tick(at: Date().timeIntervalSinceReferenceDate)
                self.guideRecognizers[key] = current
                self.emit(fired, vendorID: vendorID)
            }
        } else {
            let gestures = recognizer.release(at: now)
            guideRecognizers[key] = recognizer
            longPressTasks[key]?.cancel()
            longPressTasks[key] = nil
            emit(gestures, vendorID: vendorID)
        }
    }

    /// Holding a direction on the d-pad or left stick repeats focus moves:
    /// first repeat after 420 ms, then every 130 ms (Steam Deck style).
    /// Gameplay input (a running game without an overlay) is left alone.
    private func updateDirectionRepeat(snapshot: Set<ShellButton>, key: ObjectIdentifier, vendorID: String) {
        let held = [ShellButton.up, .down, .left, .right].first { snapshot.contains($0) }
        if repeatDirections[key] == held { return }
        repeatTasks[key]?.cancel()
        repeatTasks[key] = nil
        repeatDirections[key] = held
        guard let held else { return }
        repeatTasks[key] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 420_000_000)
            while !Task.isCancelled {
                guard let self, let model = self.model else { return }
                if case .inGame = model.arbitrator.context {
                    // Gameplay input belongs to the runtime; nothing to repeat here.
                } else {
                    model.handleGamepadButton(held, vendorID: vendorID)
                }
                try? await Task.sleep(nanoseconds: 130_000_000)
            }
        }
    }

    private func emit(_ gestures: [GuideGesture], vendorID: String) {
        for gesture in gestures {
            switch gesture {
            case .tap:
                model?.handleGamepadButton(.guide, vendorID: vendorID)
            case .doubleTap:
                model?.handleGamepadButton(.guideDouble, vendorID: vendorID)
            case .longPress:
                model?.handleGamepadButton(.guideLong, vendorID: vendorID)
            }
        }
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
        if pad.buttonOptions?.isPressed == true { set.insert(.start) }
        if pad.dpad.up.isPressed || pad.leftThumbstick.yAxis.value > 0.65 { set.insert(.up) }
        if pad.dpad.down.isPressed || pad.leftThumbstick.yAxis.value < -0.65 { set.insert(.down) }
        if pad.dpad.left.isPressed || pad.leftThumbstick.xAxis.value < -0.65 { set.insert(.left) }
        if pad.dpad.right.isPressed || pad.leftThumbstick.xAxis.value > 0.65 { set.insert(.right) }
        // buttonMenu (Guide) is intentionally excluded here: it is driven by the
        // Guide recognizer above so press/release/hold timing is handled once.
        return set
    }
}