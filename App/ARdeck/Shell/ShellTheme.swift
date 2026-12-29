// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

enum ShellTheme {
    static let background = Color(red: 0.055, green: 0.078, blue: 0.106)
    static let navy = Color(red: 0.106, green: 0.157, blue: 0.220)
    static let panel = Color(red: 0.165, green: 0.278, blue: 0.369)
    static let accent = Color(red: 0.40, green: 0.753, blue: 0.957)
    static let accentSoft = Color(red: 0.40, green: 0.753, blue: 0.957).opacity(0.22)
    static let textSecondary = Color(red: 0.72, green: 0.75, blue: 0.78)
    static let green = Color(red: 0.643, green: 0.816, blue: 0.027)
    static let amber = Color(red: 0.906, green: 0.663, blue: 0.231)
    static let danger = Color(red: 0.85, green: 0.35, blue: 0.25)

    static func compatibilityColor(_ tier: CompatibilityTier) -> Color {
        switch tier {
        case .verified: green
        case .playableWithIssues: amber
        case .broken: danger
        case .unverified: textSecondary
        }
    }

    static func cloudColor(_ state: CloudSyncState) -> Color {
        switch state {
        case .synced: green
        case .pendingUpload, .syncing: accent
        case .conflict, .failed: amber
        case .unknown: textSecondary
        }
    }
}

struct FocusRingModifier: ViewModifier {
    let isFocused: Bool
    var scale: CGFloat = 1.04

    func body(content: Content) -> some View {
        content
            .scaleEffect(isFocused ? scale : 1.0)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isFocused ? ShellTheme.accent : Color.clear, lineWidth: OSAdaptation.focusRingInset + 1)
                    .shadow(color: isFocused ? ShellTheme.accent.opacity(0.5) : .clear, radius: 10)
            )
            .animation(.spring(response: 0.2, dampingFraction: 0.85), value: isFocused)
    }
}

extension View {
    func focusRing(_ isFocused: Bool, scale: CGFloat = 1.04) -> some View {
        modifier(FocusRingModifier(isFocused: isFocused, scale: scale))
    }
}

struct FocusBoundsKey: PreferenceKey {
    static var defaultValue: [FocusCandidate] { [] }
    static func reduce(value: inout [FocusCandidate], nextValue: () -> [FocusCandidate]) {
        value.append(contentsOf: nextValue())
    }
}

struct FocusTargetModifier: ViewModifier {
    let id: String
    let container: String
    let enabled: Bool

    func body(content: Content) -> some View {
        content.background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: FocusBoundsKey.self,
                    value: [FocusCandidate(
                        id: id,
                        rect: focusRect(from: proxy.frame(in: .named("ARdeckShell"))),
                        isEnabled: enabled,
                        container: container
                    )]
                )
            }
        )
    }

    private func focusRect(from frame: CGRect) -> FocusRect {
        FocusRect(x: Double(frame.minX), y: Double(frame.minY), width: Double(frame.width), height: Double(frame.height))
    }
}

extension View {
    func focusTarget(id: String, container: String, enabled: Bool = true) -> some View {
        modifier(FocusTargetModifier(id: id, container: container, enabled: enabled))
    }
}
