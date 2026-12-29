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
                ContentUnavailableView("没有进行中的下载", systemImage: "arrow.down.circle", description: Text("在库中进入游戏详情页即可安装游戏"))
            } else {
                List(downloads) { game in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(game.title).font(.headline).foregroundStyle(.white)
                        ProgressView(value: game.downloadProgress)
                            .tint(ShellTheme.accent)
                        Text("\(Int(game.downloadProgress * 100))%").font(.caption).foregroundStyle(ShellTheme.textSecondary)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(ShellTheme.navy)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .padding(.top, 16)
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: DeckShellModel

    var body: some View {
        List {
            Section("账号与云存档") {
                Text("登录方式：密码 + Steam Guard（由 Madeira SwiftSteam 提供）")
                Text("退出游戏时自动上传云存档；未上传成功的变更保存在待同步队列，下次启动自动续传。")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.textSecondary)
            }
            Section("控制器与输入") {
                Text("当前手柄提示风格：\(model.controllerKind.familyLabel)")
                Text("外部手柄 + 触屏虚拟按键同时生效（合并玩家 1）；触摸时自动隐藏手柄焦点环。")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.textSecondary)
            }
            Section("显示与性能") {
                Toggle("显示性能 HUD", isOn: $model.showPerformanceHUD)
                Text("ProMotion 120Hz 已启用（Info.plist CADisableMinimumFrameDurationOnPhone）")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.textSecondary)
            }
            Section("系统适配") {
                Text(OSAdaptation.statusSummary)
            }
            Section("开源许可") {
                Text("ARdeck 采用 GPL-3.0-or-later 开源。")
                Text("运行时与 Steam 协议模块基于 Madeira（GPL-3.0-or-later + Madeira Converter Exception），兼容列表参考 Playport（GPL-3.0-or-later）。")
                    .font(.caption)
            }
        }
        .scrollContentBackground(.hidden)
        .foregroundStyle(.white)
        .tint(ShellTheme.accent)
    }
}
