// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct DownloadsView: View {
    @EnvironmentObject var model: DeckShellModel

    private var downloads: [GameItem] { model.games.filter(\.isDownloading) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("下载与存储（仅前台下载；iOS 切后台将暂停）")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
            if downloads.isEmpty {
                ContentUnavailableView {
                    Label("没有进行中的下载", systemImage: "arrow.down.circle")
                } description: {
                    Text("在库中进入游戏详情页即可安装游戏")
                } actions: {
                    let goLibraryID = "action:steamTabLibrary"
                    Button("去库看看") {
                        model.noteTouch()
                        model.selectTab(.library)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ShellTheme.accent)
                    .focusRing(model.isFocused(goLibraryID))
                    .focusTarget(id: goLibraryID, container: "downloads-list")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(downloads) { game in
                            let id = "game:\(game.appID)"
                            Button {
                                model.noteTouch()
                                model.openGame(game)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(game.title).font(.headline).foregroundStyle(.white)
                                    ProgressView(value: game.downloadProgress)
                                        .tint(ShellTheme.accent)
                                    Text("\(Int(game.downloadProgress * 100))%")
                                        .font(.caption)
                                        .foregroundStyle(ShellTheme.textSecondary)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12).fill(ShellTheme.navy))
                            }
                            .buttonStyle(.plain)
                            .focusRing(model.isFocused(id))
                            .focusTarget(id: id, container: "downloads-list")
                        }
                    }
                    .padding(.horizontal, 24)
                }
            }
        }
        .padding(.top, 16)
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: DeckShellModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                settingsSection("账号与云存档") {
                    settingsRow("登录方式：密码 + Steam Guard（由 Madeira SwiftSteam 提供）")
                    settingsRow("退出游戏时自动上传云存档；未上传成功的变更保存在待同步队列，下次启动自动续传。")
                }
                settingsSection("控制器与输入") {
                    settingsRow("当前手柄提示风格：\(model.controllerKind.familyLabel)")
                    settingsRow("外部手柄 + 触屏虚拟按键同时生效（合并玩家 1）；触摸时自动隐藏手柄焦点环。")
                }
                settingsSection("显示与性能") {
                    let hudID = "action:toggleHUD"
                    Button {
                        model.noteTouch()
                        model.togglePerformanceHUD()
                    } label: {
                        HStack {
                            Text("显示性能 HUD")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                            Spacer()
                            Text(model.showPerformanceHUD ? "开" : "关")
                                .font(.subheadline.bold())
                                .foregroundStyle(ShellTheme.accent)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .focusRing(model.isFocused(hudID))
                    .focusTarget(id: hudID, container: "settings-list")
                    settingsRow("ProMotion 120Hz 已启用（Info.plist CADisableMinimumFrameDurationOnPhone）")
                }
                settingsSection("系统适配") {
                    settingsRow(OSAdaptation.statusSummary)
                }
                settingsSection("维护") {
                    let resetID = "action:resetOnboarding"
                    Button {
                        model.noteTouch()
                        model.runAction("resetOnboarding")
                    } label: {
                        Text("重新运行开机自检（JIT / 内存权限）")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .focusRing(model.isFocused(resetID))
                    .focusTarget(id: resetID, container: "settings-list")
                }
                settingsSection("开源许可") {
                    settingsRow("ARdeck 采用 GPL-3.0-or-later 开源。")
                    settingsRow("运行时与 Steam 协议模块基于 Madeira（GPL-3.0-or-later + Madeira Converter Exception），兼容列表参考 Playport（GPL-3.0-or-later）。")
                }
            }
            .padding(24)
        }
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(ShellTheme.accent)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(ShellTheme.navy))
    }

    private func settingsRow(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(ShellTheme.textSecondary)
    }
}