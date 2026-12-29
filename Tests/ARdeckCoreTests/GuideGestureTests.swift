// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import XCTest
@testable import ARdeckCore

final class GuideGestureTests: XCTestCase {
    func testTapFiresOnReleaseNotOnPress() {
        var recognizer = GuideGestureRecognizer()
        XCTAssertEqual(recognizer.press(at: 10.0), [])
        XCTAssertTrue(recognizer.isPressed)
        XCTAssertEqual(recognizer.release(at: 10.1), [.tap])
        XCTAssertFalse(recognizer.isPressed)
    }

    func testDoubleTapInsideWindow() {
        var recognizer = GuideGestureRecognizer()
        _ = recognizer.press(at: 10.0)
        XCTAssertEqual(recognizer.release(at: 10.1), [.tap])
        _ = recognizer.press(at: 10.3)
        XCTAssertEqual(recognizer.release(at: 10.35), [.doubleTap])
    }

    func testSlowSecondTapStaysSingleTap() {
        var recognizer = GuideGestureRecognizer()
        _ = recognizer.press(at: 10.0)
        XCTAssertEqual(recognizer.release(at: 10.1), [.tap])
        _ = recognizer.press(at: 11.0)
        XCTAssertEqual(recognizer.release(at: 11.05), [.tap])
    }

    func testLongPressTickSuppressesTapOnRelease() {
        var recognizer = GuideGestureRecognizer()
        _ = recognizer.press(at: 10.0)
        XCTAssertEqual(recognizer.tick(at: 10.3), [])
        XCTAssertEqual(recognizer.tick(at: 10.65), [.longPress])
        XCTAssertEqual(recognizer.tick(at: 10.9), [], "long press must fire only once")
        XCTAssertEqual(recognizer.release(at: 11.2), [], "release after a long press must not emit a tap")
    }

    func testHoldWithoutTickBecomesLongPressOnRelease() {
        var recognizer = GuideGestureRecognizer()
        _ = recognizer.press(at: 10.0)
        XCTAssertEqual(recognizer.release(at: 10.8), [.longPress])
    }

    func testLongPressClearsPendingTapSoNextTapIsSingle() {
        var recognizer = GuideGestureRecognizer()
        _ = recognizer.press(at: 10.0)
        XCTAssertEqual(recognizer.release(at: 10.1), [.tap])
        _ = recognizer.press(at: 10.2)
        XCTAssertEqual(recognizer.tick(at: 10.9), [.longPress])
        XCTAssertEqual(recognizer.release(at: 11.0), [])
        _ = recognizer.press(at: 11.1)
        XCTAssertEqual(recognizer.release(at: 11.15), [.tap])
    }

    func testResetDropsInFlightPress() {
        var recognizer = GuideGestureRecognizer()
        _ = recognizer.press(at: 10.0)
        recognizer.reset()
        XCTAssertFalse(recognizer.isPressed)
        XCTAssertEqual(recognizer.release(at: 10.2), [])
    }
}