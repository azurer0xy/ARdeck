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

    public mutating func validate(candidates: [FocusCandidate]) {
        if let currentID, candidates.contains(where: { $0.id == currentID && $0.isEnabled }) {
            return
        }
        let first = candidates.filter(\.isEnabled).sorted {
            ($0.rect.y, $0.rect.x) < ($1.rect.y, $1.rect.x)
        }.first
        currentID = first?.id
        if let first { containerMemory[first.container] = first.id }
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
