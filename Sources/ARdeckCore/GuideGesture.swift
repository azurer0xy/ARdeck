// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

/// Discrete gestures produced by the Gamepad Guide / Menu button.
public enum GuideGesture: Equatable, Sendable {
    /// Short press and release: opens the left Steam menu.
    case tap
    /// Two short presses inside `doubleTapInterval`: opens Quick Access.
    case doubleTap
    /// Held for at least `longPressThreshold`: opens the Power menu.
    case longPress
}

/// Pure timing state machine for the Guide button.
///
/// The platform bridge (GamepadMonitor) only forwards raw press/release events
/// and a hold tick; all debounce logic lives here so it can be unit-tested on
/// any platform. A tap fires on release, so a press that turns into a long hold
/// never produces a stray tap first (the bug that used to send single presses
/// straight to the Power menu).
public struct GuideGestureRecognizer: Equatable, Sendable {
    public var longPressThreshold: Double
    public var doubleTapInterval: Double
    private var pressedAt: Double?
    private var longPressEmitted = false
    private var lastTapReleaseAt: Double?

    public init(longPressThreshold: Double = 0.65, doubleTapInterval: Double = 0.32) {
        self.longPressThreshold = longPressThreshold
        self.doubleTapInterval = doubleTapInterval
    }

    public var isPressed: Bool { pressedAt != nil }

    /// Call when the Guide button goes down.
    public mutating func press(at time: Double) -> [GuideGesture] {
        pressedAt = time
        longPressEmitted = false
        if let last = lastTapReleaseAt, time - last > doubleTapInterval {
            lastTapReleaseAt = nil
        }
        return []
    }

    /// Call periodically while the button is held to detect a long press.
    public mutating func tick(at time: Double) -> [GuideGesture] {
        guard let start = pressedAt, !longPressEmitted else { return [] }
        guard time - start >= longPressThreshold else { return [] }
        longPressEmitted = true
        lastTapReleaseAt = nil
        return [.longPress]
    }

    /// Call when the Guide button is released.
    public mutating func release(at time: Double) -> [GuideGesture] {
        guard let start = pressedAt else { return [] }
        pressedAt = nil
        if longPressEmitted {
            longPressEmitted = false
            return []
        }
        // Held past threshold but `tick` never ran: still a long press.
        if time - start >= longPressThreshold {
            lastTapReleaseAt = nil
            return [.longPress]
        }
        if let last = lastTapReleaseAt, time - last <= doubleTapInterval {
            lastTapReleaseAt = nil
            return [.doubleTap]
        }
        lastTapReleaseAt = time
        return [.tap]
    }

    /// Drops any in-flight press (e.g. controller disconnected mid-hold).
    public mutating func reset() {
        pressedAt = nil
        longPressEmitted = false
        lastTapReleaseAt = nil
    }
}