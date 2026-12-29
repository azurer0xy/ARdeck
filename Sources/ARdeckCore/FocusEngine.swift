// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

public enum Direction: String, Codable, Sendable {
    case up, down, left, right

    public var unitVector: (x: Double, y: Double) {
        switch self {
        case .up: (0, -1)
        case .down: (0, 1)
        case .left: (-1, 0)
        case .right: (1, 0)
        }
    }
}

public struct FocusRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
}

public struct FocusCandidate: Identifiable, Equatable, Sendable {
    public let id: String
    public var rect: FocusRect
    public var isEnabled: Bool
    /// Container identifier used for per-screen focus memory (e.g. "library-grid", "game-options").
    public var container: String

    public init(id: String, rect: FocusRect, isEnabled: Bool = true, container: String = "default") {
        self.id = id
        self.rect = rect
        self.isEnabled = isEnabled
        self.container = container
    }
}

public struct FocusEngine: Equatable, Sendable {
    public private(set) var currentID: String?
    /// Hidden after touch, restored on any gamepad/keyboard input (最后输入决定焦点显示).
    public private(set) var isRingVisible: Bool
    public private(set) var containerMemory: [String: String]

    public init(currentID: String? = nil, isRingVisible: Bool = false, containerMemory: [String: String] = [:]) {
        self.currentID = currentID
        self.isRingVisible = isRingVisible
        self.containerMemory = containerMemory
    }

    public mutating func noteTouch() {
        isRingVisible = false
    }

    public mutating func showRing() {
        isRingVisible = true
    }

    public mutating func noteGamepadInput(candidates: [FocusCandidate]) {
        isRingVisible = true
        validate(candidates: candidates)
    }

    public mutating func focus(_ id: String, in candidates: [FocusCandidate]) {
        guard candidates.contains(where: { $0.id == id && $0.isEnabled }) else { return }
        currentID = id
        isRingVisible = true
        if let c = candidates.first(where: { $0.id == id }) {
            containerMemory[c.container] = id
        }
    }

    public mutating func restore(container: String, candidates: [FocusCandidate]) {
        guard let remembered = containerMemory[container],
              candidates.contains(where: { $0.id == remembered && $0.isEnabled }) else { return }
        currentID = remembered
        isRingVisible = true
    }

    /// Ensures `currentID` points at an enabled candidate. When the current
    /// focus is missing (first entry, tab switch, filtered list change), focuses
    /// the top-left candidate of `preferring` container first so paging never
    /// lands on chrome such as the top bar before real content.
    public mutating func validate(candidates: [FocusCandidate], preferring container: String? = nil) {
        if let currentID, candidates.contains(where: { $0.id == currentID && $0.isEnabled }) {
            return
        }
        guard let first = firstCandidate(in: candidates, preferring: container) else {
            currentID = nil
            return
        }
        currentID = first.id
        containerMemory[first.container] = first.id
    }

    /// Explicitly focuses the first enabled candidate of `container` (or the
    /// whole list when nil) and optionally reveals the focus ring. Used after
    /// gamepad-driven navigation so the ring appears immediately.
    @discardableResult
    public mutating func focusFirst(in candidates: [FocusCandidate], container: String? = nil, showRing: Bool = true) -> String? {
        guard let first = firstCandidate(in: candidates, preferring: container) else { return currentID }
        currentID = first.id
        containerMemory[first.container] = first.id
        if showRing { isRingVisible = true }
        return currentID
    }

    private func firstCandidate(in candidates: [FocusCandidate], preferring container: String?) -> FocusCandidate? {
        let enabled = candidates.filter(\.isEnabled)
        let preferred = container.map { wanted in enabled.filter { $0.container == wanted } } ?? []
        let pool = preferred.isEmpty ? enabled : preferred
        return pool.sorted { ($0.rect.y, $0.rect.x) < ($1.rect.y, $1.rect.x) }.first
    }

    /// Moves focus roughly one page (about `pageHeight` points) up or down inside
    /// the focused candidate's container, used by LT/RT. Falls back to a normal
    /// directional move when there is no current focus.
    @discardableResult
    public mutating func movePage(_ direction: Direction, in candidates: [FocusCandidate], pageHeight: Double = 420) -> String? {
        guard let currentID, let origin = candidates.first(where: { $0.id == currentID && $0.isEnabled }) else {
            return move(direction, in: candidates)
        }
        let down = direction == .down
        let targetY = origin.rect.midY + (down ? pageHeight : -pageHeight)
        let pool = candidates.filter { candidate in
            guard candidate.isEnabled, candidate.id != origin.id, candidate.container == origin.container else { return false }
            return down ? candidate.rect.midY > origin.rect.midY + 1 : candidate.rect.midY < origin.rect.midY - 1
        }
        let best = pool.min { lhs, rhs in
            pageScore(lhs, targetY: targetY, originX: origin.rect.midX) < pageScore(rhs, targetY: targetY, originX: origin.rect.midX)
        }
        guard let best else {
            // Nothing further in this direction; keep the current focus so the
            // ring never jumps to unrelated chrome.
            isRingVisible = true
            return self.currentID
        }
        self.currentID = best.id
        isRingVisible = true
        containerMemory[best.container] = best.id
        return self.currentID
    }

    private func pageScore(_ candidate: FocusCandidate, targetY: Double, originX: Double) -> Double {
        abs(candidate.rect.midY - targetY) + abs(candidate.rect.midX - originX) * 0.05
    }

    /// Spatial navigation. Scores strictly-in-direction enabled candidates by
    /// primary axis distance + orthogonal offset penalty, preferring overlapping spans.
    @discardableResult
    public mutating func move(_ direction: Direction, in candidates: [FocusCandidate]) -> String? {
        let hadFocus = currentID != nil && candidates.contains(where: { $0.id == currentID && $0.isEnabled })
        noteGamepadInput(candidates: candidates)
        guard hadFocus, let origin = candidates.first(where: { $0.id == self.currentID }) else {
            return currentID
        }
        let enabled = candidates.filter(\.isEnabled)
        let dx = direction.unitVector.x
        let dy = direction.unitVector.y

        var best: (candidate: FocusCandidate, score: Double)?
        for candidate in enabled where candidate.id != origin.id {
            let primary: Double
            let ortho: Double
            switch direction {
            case .left:
                primary = origin.rect.minX - candidate.rect.maxX
                ortho = spanGap(aMin: origin.rect.minY, aMax: origin.rect.maxY, bMin: candidate.rect.minY, bMax: candidate.rect.maxY, centerA: origin.rect.midY, centerB: candidate.rect.midY)
            case .right:
                primary = candidate.rect.minX - origin.rect.maxX
                ortho = spanGap(aMin: origin.rect.minY, aMax: origin.rect.maxY, bMin: candidate.rect.minY, bMax: candidate.rect.maxY, centerA: origin.rect.midY, centerB: candidate.rect.midY)
            case .up:
                primary = origin.rect.minY - candidate.rect.maxY
                ortho = spanGap(aMin: origin.rect.minX, aMax: origin.rect.maxX, bMin: candidate.rect.minX, bMax: candidate.rect.maxX, centerA: origin.rect.midX, centerB: candidate.rect.midX)
            case .down:
                primary = candidate.rect.minY - origin.rect.maxY
                ortho = spanGap(aMin: origin.rect.minX, aMax: origin.rect.maxX, bMin: candidate.rect.minX, bMax: candidate.rect.maxX, centerA: origin.rect.midX, centerB: candidate.rect.midX)
            }
            // Use center-based gap when items overlap on primary axis (e.g. staggered grids).
            let effectivePrimary = primary >= 0 ? primary : centerPrimaryGap(origin: origin.rect, target: candidate.rect, dx: dx, dy: dy)
            guard effectivePrimary > 0 else { continue }
            let score = effectivePrimary + 3.0 * ortho
            if best == nil || score < best!.score || (score == best!.score && tieBreak(candidate, than: best!.candidate, direction: direction)) {
                best = (candidate, score)
            }
        }
        if let chosen = best?.candidate {
            currentID = chosen.id
            containerMemory[chosen.container] = chosen.id
        }
        return currentID
    }

    private func centerPrimaryGap(origin: FocusRect, target: FocusRect, dx: Double, dy: Double) -> Double {
        let deltaX = (target.midX - origin.midX) * dx
        let deltaY = (target.midY - origin.midY) * dy
        let value = dx != 0 ? deltaX : deltaY
        return value > 0 ? value * 0.5 : -1
    }

    private func spanGap(aMin: Double, aMax: Double, bMin: Double, bMax: Double, centerA: Double, centerB: Double) -> Double {
        if bMax <= aMin { return centerA - bMin }
        if bMin >= aMax { return bMin - centerA }
        return abs(centerB - centerA) * 0.25
    }

    private func tieBreak(_ a: FocusCandidate, than b: FocusCandidate, direction: Direction) -> Bool {
        switch direction {
        case .left, .right: a.rect.y < b.rect.y
        case .up, .down: a.rect.x < b.rect.x
        }
    }
}
