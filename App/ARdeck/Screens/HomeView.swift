// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct HomeView: View {
    @EnvironmentObject var model: DeckShellModel

    /// Only games that have actually been launched appear in "最近游玩" so the
    /// same card is never registered twice with the same focus id.
    private var recentGames: [GameItem] {
        model.games
            .filter { $0.lastPlayed != nil }
            .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if !recentGames.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("最近游玩")
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 18) {
                                    ForEach(recentGames) { game in
                                        GameCardView(game: game, container: "home-recent", idSuffix: "@recent")
                                            .frame(width: 190)
                                    }
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 4)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("全部游戏")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 16) {
                            ForEach(model.games) { game in
                                GameCardView(game: game, container: "home-all")
                            }
                        }
                    }
                }
                .padding(24)
            }
            .onChange(of: model.focusEngine.currentID) { _, newID in
                guard model.isRingVisible, let newID, newID.hasPrefix("game:") else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }
}