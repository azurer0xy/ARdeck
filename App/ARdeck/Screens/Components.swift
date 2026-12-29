// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct CoverImage: View {
    let url: URL?
    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            case .failure:
                placeholder
            default:
                ZStack {
                    Rectangle().fill(ShellTheme.navy)
                    ProgressView().tint(ShellTheme.accent)
                }
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [ShellTheme.panel, ShellTheme.navy], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 32))
                .foregroundStyle(ShellTheme.textSecondary)
        }
    }
}

struct BadgePill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.85)))
    }
}

struct CompatibilityBadge: View {
    let tier: CompatibilityTier
    var body: some View {
        BadgePill(text: tier.displayName, color: ShellTheme.compatibilityColor(tier))
    }
}

struct GameCardView: View {
    @EnvironmentObject var model: DeckShellModel
    let game: GameItem
    let container: String
    var compact: Bool = false
    /// Distinguishes the same game shown in two places (e.g. Home "recent" row
    /// vs. full grid) so focus ids stay unique.
    var idSuffix: String = ""

    var body: some View {
        let id = "game:\(game.appID)\(idSuffix)"
        Button {
            model.noteTouch()
            model.openGame(game)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverImage(url: game.coverURL ?? GameItem.steamCoverURL(appID: game.appID))
                    .aspectRatio(compact ? 16 / 9 : 2 / 3, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .cornerRadius(10)
                    .overlay(alignment: .bottomLeading) {
                        CompatibilityBadge(tier: game.compatibility)
                            .padding(6)
                    }
                    .overlay(alignment: .topTrailing) {
                        if game.cloudState != .unknown {
                            Circle()
                                .fill(ShellTheme.cloudColor(game.cloudState))
                                .frame(width: 9, height: 9)
                                .padding(6)
                                .accessibilityLabel(game.cloudState.badgeText)
                        }
                    }
                Text(game.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(game.isInstalled ? "已安装" : "未安装")
                    .font(.system(size: 10))
                    .foregroundStyle(ShellTheme.textSecondary)
            }
        }
        .buttonStyle(.plain)
        .focusRing(model.isFocused(id), scale: 1.06)
        .focusTarget(id: id, container: container)
        .id(id)
    }
}
