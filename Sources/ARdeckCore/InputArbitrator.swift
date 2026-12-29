// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

public enum ShellButton: String, Codable, CaseIterable, Sendable {
    case a, b, x, y, lb, rb, lt, rt, guide, guideLong, guideDouble, start
    case up, down, left, right
}

public enum InputSource: Equatable, Sendable {
    case touch
    case gamepad(id: String, kind: ControllerKind)
    case keyboard
}

public enum InputContext: Equatable, Sendable {
    /// Regular Game Mode pages.
    case shell(TopTab)
    /// A modal Shell overlay (Steam menu, Quick Access, Power, Conflict picker).
    case overlay
    /// Game is running and owns gameplay input unless the in-game overlay opens.
    case inGame(overlayOpen: Bool)
}

public enum InputEvent: Equatable, Sendable {
    case touchBegan(targetID: String?)
    case button(ShellButton, source: InputSource)
    case gamepadGameplayInput
    /// On-screen virtual pad press/release. Routed to the runtime only while a
    /// game is running without an overlay on top.
    case virtualControl(controlID: String, isPressed: Bool)
}

public enum ShellAction: Equatable, Sendable {
    case moveFocus(Direction)
    case confirm
    case back
    case contextAction
    case search
    case previousTab
    case nextTab
    case pageUp
    case pageDown
    case openSteamMenu
    case openQuickAccess
    case openPowerMenu
    case toggleInGameOverlay
}

public enum InputEffect: Equatable, Sendable {
    case shellAction(ShellAction)
    /// Touch acts directly on the tapped target in Shell; never moves the focus ring.
    case touchDirect(targetID: String?)
    /// Forward to the runtime's XInput pipeline (gamepad + touch controls merge as player 1).
    case routeGamepadToGame
    case routeTouchControlToGame(controlID: String, isPressed: Bool)
    case swallow
}

public struct InputArbitrator: Equatable, Sendable {
    public var context: InputContext
    public private(set) var lastSource: InputSource

    public init(context: InputContext = .shell(.home), lastSource: InputSource = .gamepad(id: "boot", kind: .xbox)) {
        self.context = context
        self.lastSource = lastSource
    }

    /// Handles a discrete Shell/routing event. FocusEngine pointer updates for pure
    /// spatial moves are applied by the caller (`FocusEngine.move`), since candidates
    /// come from on-screen layout geometry.
    public mutating func handle(
        _ event: InputEvent,
        focus: inout FocusEngine
    ) -> [InputEffect] {
        switch event {
        case .touchBegan(let targetID):
            lastSource = .touch
            focus.noteTouch()
            switch context {
            case .shell:
                return [.touchDirect(targetID: targetID)]
            case .overlay:
                return [.touchDirect(targetID: targetID)]
            case .inGame:
                // Virtual buttons handle their own press callbacks via routeTouchControlToGame.
                return [.swallow]
            }

        case .gamepadGameplayInput:
            if case .inGame(let overlayOpen) = context, !overlayOpen {
                lastSource = .gamepad(id: "gamepad", kind: .mfi)
                return [.routeGamepadToGame]
            }
            return [.swallow]

        case .virtualControl(let controlID, let isPressed):
            lastSource = .touch
            focus.noteTouch()
            if case .inGame(let overlayOpen) = context, !overlayOpen {
                return [.routeTouchControlToGame(controlID: controlID, isPressed: isPressed)]
            }
            return [.swallow]

        case .button(let button, let source):
            lastSource = source
            if case .inGame(let overlayOpen) = context {
                return handleInGame(button: button, overlayOpen: overlayOpen, focus: &focus)
            }
            if context == .overlay {
                return handleOverlay(button: button, focus: &focus)
            }
            return handleShell(button: button, focus: &focus)
        }
    }

    private func handleShell(button: ShellButton, focus: inout FocusEngine) -> [InputEffect] {
        switch button {
        case .up: focus.showRing(); return [.shellAction(.moveFocus(.up))]
        case .down: focus.showRing(); return [.shellAction(.moveFocus(.down))]
        case .left: focus.showRing(); return [.shellAction(.moveFocus(.left))]
        case .right: focus.showRing(); return [.shellAction(.moveFocus(.right))]
        case .a: focus.showRing(); return [.shellAction(.confirm)]
        case .b: focus.showRing(); return [.shellAction(.back)]
        case .x: focus.showRing(); return [.shellAction(.contextAction)]
        case .y: focus.showRing(); return [.shellAction(.search)]
        case .lb: focus.showRing(); return [.shellAction(.previousTab)]
        case .rb: focus.showRing(); return [.shellAction(.nextTab)]
        case .lt: focus.showRing(); return [.shellAction(.pageUp)]
        case .rt: focus.showRing(); return [.shellAction(.pageDown)]
        case .guide, .start: focus.showRing(); return [.shellAction(.openSteamMenu)]
        case .guideLong: focus.showRing(); return [.shellAction(.openPowerMenu)]
        case .guideDouble: focus.showRing(); return [.shellAction(.openQuickAccess)]
        }
    }

    private func handleOverlay(button: ShellButton, focus: inout FocusEngine) -> [InputEffect] {
        switch button {
        case .up: focus.showRing(); return [.shellAction(.moveFocus(.up))]
        case .down: focus.showRing(); return [.shellAction(.moveFocus(.down))]
        case .left: focus.showRing(); return [.shellAction(.moveFocus(.left))]
        case .right: focus.showRing(); return [.shellAction(.moveFocus(.right))]
        case .a: focus.showRing(); return [.shellAction(.confirm)]
        case .b: focus.showRing(); return [.shellAction(.back)]
        case .guide, .start: focus.showRing(); return [.shellAction(.back)]
        default:
            // Overlay input lock: gameplay / tab-switching buttons do not leak through.
            return [.swallow]
        }
    }

    private func handleInGame(button: ShellButton, overlayOpen: Bool, focus: inout FocusEngine) -> [InputEffect] {
        if !overlayOpen {
            switch button {
            case .guide:
                return [.shellAction(.toggleInGameOverlay)]
            case .guideDouble:
                return [.shellAction(.openQuickAccess)]
            case .guideLong:
                return [.shellAction(.openPowerMenu)]
            default:
                // Gameplay buttons stay in the game; touch buttons are merged via TouchLayoutController.
                return [.routeGamepadToGame]
            }
        }
        switch button {
        case .up: focus.showRing(); return [.shellAction(.moveFocus(.up))]
        case .down: focus.showRing(); return [.shellAction(.moveFocus(.down))]
        case .left: focus.showRing(); return [.shellAction(.moveFocus(.left))]
        case .right: focus.showRing(); return [.shellAction(.moveFocus(.right))]
        case .a: focus.showRing(); return [.shellAction(.confirm)]
        case .b, .guide, .start, .guideDouble: focus.showRing(); return [.shellAction(.toggleInGameOverlay)]
        default:
            // Includes guideLong: long-press is ignored while an in-game overlay
            // is already open so the power menu cannot be stacked on top of it.
            return [.swallow]
        }
    }
}
