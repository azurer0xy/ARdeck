// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct HomeView: View {
    @EnvironmentObject var model: DeckShellModel

    private var recentGames: [GameItem] {
        model.games.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("最近游玩")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(recentGames) { game in
                                GameCardView(game: game, container: "home-recent")
                                    .frame(width: 190)
                            }
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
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
    }
}
