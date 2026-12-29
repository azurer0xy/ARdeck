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

    func testValidatePrefersContentContainerOverTopBar() {
        let screen = [
            FocusCandidate(id: "action:quickAccess", rect: FocusRect(x: 0, y: 5, width: 40, height: 30), container: "topbar"),
            FocusCandidate(id: "tab:home", rect: FocusRect(x: 0, y: 40, width: 80, height: 30), container: "tab-strip"),
            FocusCandidate(id: "game:1", rect: FocusRect(x: 0, y: 120, width: 150, height: 200), container: "home-recent"),
            FocusCandidate(id: "game:2", rect: FocusRect(x: 180, y: 120, width: 150, height: 200), container: "home-recent"),
        ]
        var focus = FocusEngine()
        focus.validate(candidates: screen, preferring: "home-recent")
        XCTAssertEqual(focus.currentID, "game:1", "content container must win over top bar")
        XCTAssertFalse(focus.isRingVisible)

        focus.showRing()
        focus.validate(candidates: screen, preferring: "home-recent")
        XCTAssertTrue(focus.isRingVisible)
        XCTAssertEqual(focus.currentID, "game:1")
    }

    func testValidateFallsBackWhenPreferredContainerEmpty() {
        let screen = [
            FocusCandidate(id: "action:quickAccess", rect: FocusRect(x: 0, y: 5, width: 40, height: 30), container: "topbar"),
            FocusCandidate(id: "tab:home", rect: FocusRect(x: 0, y: 40, width: 80, height: 30), container: "tab-strip"),
        ]
        var focus = FocusEngine()
        focus.validate(candidates: screen, preferring: "downloads-list")
        XCTAssertEqual(focus.currentID, "action:quickAccess")
    }

    func testFocusFirstShowsRing() {
        var focus = FocusEngine()
        let id = focus.focusFirst(in: grid, container: "grid", showRing: true)
        XCTAssertEqual(id, "a")
        XCTAssertTrue(focus.isRingVisible)
    }

    func testMovePageJumpsByscreenHeight() {
        let rows: [FocusCandidate] = (0..<12).map { index in
            let row = index / 3
            let col = index % 3
            return FocusCandidate(
                id: "cell-\(index)",
                rect: FocusRect(x: Double(col) * 160, y: Double(row) * 210, width: 150, height: 200),
                container: "library-grid"
            )
        }
        var focus = FocusEngine(currentID: "cell-0")
        let afterPageDown = focus.movePage(.down, in: rows, pageHeight: 420)
        XCTAssertEqual(afterPageDown, "cell-6", "one page down should land two rows lower in the same column")
        let afterPageUp = focus.movePage(.up, in: rows, pageHeight: 420)
        XCTAssertEqual(afterPageUp, "cell-0")
        XCTAssertTrue(focus.isRingVisible)
    }

    func testMovePageStopsAtEndWithoutJumpingToChrome() {
        let candidates = [
            FocusCandidate(id: "topbar-button", rect: FocusRect(x: 0, y: 0, width: 40, height: 30), container: "topbar"),
            FocusCandidate(id: "game:1", rect: FocusRect(x: 0, y: 100, width: 150, height: 200), container: "home-all"),
        ]
        var focus = FocusEngine(currentID: "game:1")
        let result = focus.movePage(.down, in: candidates, pageHeight: 420)
        XCTAssertEqual(result, "game:1", "must not jump out to top bar at the end of the list")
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
        XCTAssertEqual(arbiter.handle(.button(.guideDouble, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.shellAction(.openQuickAccess)])
        XCTAssertEqual(arbiter.handle(.button(.guideLong, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.shellAction(.openPowerMenu)])
    }

    func testInGameOverlayIgnoresLongGuidePress() {
        var focus = FocusEngine()
        var arbiter = InputArbitrator(context: .inGame(overlayOpen: true))
        XCTAssertEqual(arbiter.handle(.button(.guideLong, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.swallow])
        XCTAssertEqual(arbiter.handle(.button(.lb, source: .gamepad(id: "p1", kind: .xbox)), focus: &focus), [.swallow])
    }

    func testVirtualControlsRouteOnlyWhileGameRunningWithoutOverlay() {
        var focus = FocusEngine()

        var running = InputArbitrator(context: .inGame(overlayOpen: false))
        XCTAssertEqual(
            running.handle(.virtualControl(controlID: "pad-a", isPressed: true), focus: &focus),
            [.routeTouchControlToGame(controlID: "pad-a", isPressed: true)]
        )
        XCTAssertEqual(
            running.handle(.virtualControl(controlID: "pad-a", isPressed: false), focus: &focus),
            [.routeTouchControlToGame(controlID: "pad-a", isPressed: false)]
        )

        var overlay = InputArbitrator(context: .inGame(overlayOpen: true))
        XCTAssertEqual(overlay.handle(.virtualControl(controlID: "pad-a", isPressed: true), focus: &focus), [.swallow])

        var shell = InputArbitrator(context: .shell(.library))
        XCTAssertEqual(shell.handle(.virtualControl(controlID: "pad-a", isPressed: true), focus: &focus), [.swallow])
        XCTAssertEqual(shell.lastSource, .touch)
    }
}
