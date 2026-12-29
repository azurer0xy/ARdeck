// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct LibraryView: View {
    @EnvironmentObject var model: DeckShellModel
    @State private var filter = 0

    private let filters = ["全部", "已安装", "收藏", "已适配"]

    private var filtered: [GameItem] {
        let query = model.searchQuery.trimmingCharacters(in: .whitespaces)
        return model.games.filter { game in
            let passFilter: Bool = switch filter {
            case 1: game.isInstalled
            case 2: game.isFavorite
            case 3: game.compatibility == .verified
            default: true
            }
            let passQuery = query.isEmpty || game.title.localizedCaseInsensitiveContains(query)
            return passFilter && passQuery
        }
        .sorted { $0.compatibility.sortOrder < $1.compatibility.sortOrder }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ForEach(filters.indices, id: \.self) { index in
                    let id = "action:filter-\(index)"
                    Button {
                        model.noteTouch()
                        filter = index
                    } label: {
                        Text(filters[index])
                            .font(.subheadline.bold())
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(filter == index ? ShellTheme.accent : ShellTheme.navy))
                            .foregroundStyle(filter == index ? .black : .white)
                    }
                    .buttonStyle(.plain)
                    .focusRing(model.isFocused(id))
                    .focusTarget(id: id, container: "library-filters")
                }
                Spacer()
                if model.isSearching {
                    TextField("搜索游戏名…", text: $model.searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 240)
                } else {
                    Button {
                        model.noteTouch()
                        model.isSearching = true
                    } label: {
                        Label("搜索", systemImage: "magnifyingglass")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(.horizontal, 24)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 18)], spacing: 20) {
                        ForEach(filtered) { game in
                            GameCardView(game: game, container: "library-grid")
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                }
                .onChange(of: model.focusEngine.currentID) { _, newID in
                    guard model.isRingVisible, let newID, newID.hasPrefix("game:") else { return }
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ardeckLibraryFilter)) { note in
            if let value = note.object as? Int, filters.indices.contains(value) { filter = value }
        }
    }
}
