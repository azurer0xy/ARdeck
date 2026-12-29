// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct GamePageView: View {
    @EnvironmentObject var model: DeckShellModel
    let appID: Int

    var body: some View {
        if let game = model.game(for: appID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ZStack(alignment: .bottomLeading) {
                        CoverImage(url: game.heroURL ?? GameItem.steamHeroURL(appID: game.appID))
                            .frame(height: 180)
                            .clipped()
                            .overlay(LinearGradient(colors: [.clear, ShellTheme.background], startPoint: .top, endPoint: .bottom))
                        Text(game.title)
                            .font(.largeTitle.bold())
                            .foregroundStyle(.white)
                            .padding(20)
                    }
                    .cornerRadius(16)

                    HStack(spacing: 16) {
                        CompatibilityBadge(tier: game.compatibility)
                        BadgePill(text: game.cloudState.badgeText, color: ShellTheme.panel)
                        Text("手柄支持：完整控制器")
                            .font(.caption)
                            .foregroundStyle(ShellTheme.textSecondary)
                        Text("时长：\(game.playtimeMinutes / 60) 小时")
                            .font(.caption)
                            .foregroundStyle(ShellTheme.textSecondary)
                    }

                    HStack(spacing: 16) {
                        let playID = "action:play:\(game.appID)"
                        Button {
                            model.noteTouch()
                            model.beginPlay(game)
                        } label: {
                            Text(playLabel(for: game))
                                .font(.headline)
                                .foregroundStyle(.black)
                                .frame(width: 220, height: 54)
                                .background(RoundedRectangle(cornerRadius: 12).fill(ShellTheme.accent))
                        }
                        .buttonStyle(.plain)
                        .focusRing(model.isFocused(playID))
                        .focusTarget(id: playID, container: "game-actions")

                        let optionsID = "action:openSteamMenu"
                        Button {
                            model.noteTouch()
                            model.openOverlay(.steamMenu)
                        } label: {
                            Text("选项")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(width: 100, height: 54)
                                .background(RoundedRectangle(cornerRadius: 12).fill(ShellTheme.navy))
                        }
                        .buttonStyle(.plain)
                        .focusRing(model.isFocused(optionsID))
                        .focusTarget(id: optionsID, container: "game-actions")
                    }

                    graphicsPanel(for: game)
                }
                .padding(24)
            }
        } else {
            Text("未找到该游戏").foregroundStyle(.white)
        }
    }

    private func playLabel(for game: GameItem) -> String {
        if game.isInstalled { return "开始游戏" }
        guard let entry = model.downloads.entry(for: game.appID) else { return "安装并运行" }
        switch entry.phase {
        case .waitingForRuntime: return "已登记 · 等待运行时"
        case .failed: return "重试下载"
        case .queued, .downloading, .installing: return "下载中 \(Int(entry.progress * 100))%"
        case .paused: return "继续下载"
        case .completed: return "开始游戏"
        }
    }

    private func graphicsPanel(for game: GameItem) -> some View {
        let profile = model.profile(for: appID)
        return VStack(alignment: .leading, spacing: 12) {
            Text("每游戏图形与性能配置")
                .font(.headline)
                .foregroundStyle(.white)
            HStack(spacing: 14) {
                let backendID = "action:cycleBackend:\(appID)"
                Button {
                    model.noteTouch()
                    model.runAction("cycleBackend:\(appID)")
                } label: {
                    Text("图形后端：\(profile.graphicsBackend.label)")
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(ShellTheme.navy))
                }
                .buttonStyle(.plain)
                .focusRing(model.isFocused(backendID))
                .focusTarget(id: backendID, container: "game-graphics")

                let fpsID = "action:cycleFps:\(appID)"
                Button {
                    model.noteTouch()
                    model.runAction("cycleFps:\(appID)")
                } label: {
                    Text("FPS 上限：\(profile.fpsCap)")
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(ShellTheme.navy))
                }
                .buttonStyle(.plain)
                .focusRing(model.isFocused(fpsID))
                .focusTarget(id: fpsID, container: "game-graphics")
            }
            Text("触控虚拟手柄默认随触屏自动出现；与外接手柄同时使用时合并为玩家 1。")
                .font(.caption)
                .foregroundStyle(ShellTheme.textSecondary)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(ShellTheme.panel.opacity(0.35)))
    }
}
