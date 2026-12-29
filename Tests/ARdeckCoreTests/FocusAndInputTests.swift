// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import XCTest
@testable import ARdeckCore

final class FocusEngineTests: XCTestCase {
    private let grid = [
        FocusCandidate(id: "a", rect: FocusRect(x: 0, y: 0, width: 100, height: 80), container: "grid"),
        FocusCandidate(id: "b", rect: FocusRect(x: 120, y: 0, width: 100, height: 80), container: "grid"),
        FocusCandidate(id: "c", rect: FocusRect(x: 0, y: 100, width: 100, height: 80), container: "grid"),
        FocusCandidate(id: "d", rect: FocusRect(x: 120, y: 100, width: 100, height: 80), isEnabled: false, container: "grid"),
        FocusCandidate(id: "e", rect: FocusRect(x: 0, y: 200, width: 100, height: 80), container: "grid"),
    ]

    func testSpatialMoveAndDisabledSkip() {
        var focus = FocusEngine()
        XCTAssertEqual(focus.move(.down, in: grid), "a") // lands on first item, shows ring
        XCTAssertTrue(focus.isRingVisible)
        XCTAssertEqual(focus.move(.right, in: grid), "b")
        XCTAssertEqual(focus.move(.down, in: grid), "c", "Disabled card d must not be selected")
        // Aligned column: b above disabled d above f -> moving down from b skips d to aligned item
        var column = [
            FocusCandidate(id: "top", rect: FocusRect(x: 0, y: 0, width: 100, height: 50)),
            FocusCandidate(id: "disabled", rect: FocusRect(x: 0, y: 60, width: 100, height: 50), isEnabled: false),
            FocusCandidate(id: "bottom", rect: FocusRect(x: 0, y: 120, width: 100, height: 50)),
        ]
        var colFocus = FocusEngine(currentID: "top")
        XCTAssertEqual(colFocus.move(.down, in: column), "bottom")
        column.removeAll()
    }

    func testTouchHidesRingAndGamepadRestoresWithoutClearingFocus() {
        var focus = FocusEngine(currentID: "b")
        focus.noteTouch()
        XCTAssertFalse(focus.isRingVisible)
        XCTAssertEqual(focus.currentID, "b")
        focus.showRing()
        XCTAssertTrue(focus.isRingVisible)
        XCTAssertEqual(focus.currentID, "b")
    }

    func testContainerFocusMemoryRestoresAfterReturn() {
        var focus = FocusEngine()
        focus.focus("e", in: grid)
        let sidebar = [FocusCandidate(id: "menu-1", rect: FocusRect(x: 0, y: 300, width: 100, height: 50), container: "sidebar")]
        focus.focus("menu-1", in: sidebar)
        focus.restore(container: "grid", candidates: grid)
        XCTAssertEqual(focus.currentID, "e", "Leaving grid to sidebar must remember e inside grid")
    }
}

final class InputArbitratorTests: XCTestCase {
    func testTouchHidesRingAndTapsDirectly() {
        var focus = FocusEngine(currentID: "item-1")
        var arbiter = InputArbitrator(context: .shell(.library))
        let effects = arbiter.handle(.touchBegan(targetID: "item-2"), focus: &focus)
        XCTAssertEqual(effects, [.touchDirect(targetID: "item-2")])
        XCTAssertFalse(focus.isRingVisible)
        XCTAssertEqual(focus.currentID, "item-1", "Touch must not move the gamepad focus ring")
        XCTAssertEqual(arbiter.lastSource, .touch)
    }

    func testOverlayLocksGameplayAndBCloses() {
        var focus = FocusEngine()
        var arbiter = InputArbitrator(context: .inGame(overlayOpen: true))
        XCTAssertEqual(arbiter.handle(.button(.x, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.swallow])
        XCTAssertEqual(arbiter.handle(.button(.a, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.shellAction(.confirm)])
        XCTAssertEqual(arbiter.handle(.button(.b, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.shellAction(.toggleInGameOverlay)])
    }

    func testInGameInputRoutingAndGuideOverlay() {
        var focus = FocusEngine()
        var arbiter = InputArbitrator(context: .inGame(overlayOpen: false))
        XCTAssertEqual(arbiter.handle(.button(.a, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.routeGamepadToGame])
        XCTAssertEqual(arbiter.handle(.button(.guide, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.shellAction(.toggleInGameOverlay)])
    }
}
