// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

private struct OverlayMenuButton: View {
    @EnvironmentObject var model: DeckShellModel
    let title: String
    let subtitle: String?
    let actionKey: String
    let container: String

    var body: some View {
        let id = "action:\(actionKey)"
        Button {
            model.noteTouch()
            model.runAction(actionKey)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(ShellTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .focusRing(model.isFocused(id))
        .focusTarget(id: id, container: container)
    }
}

struct SteamMenuOverlay: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("主菜单")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .padding(.bottom, 6)
            OverlayMenuButton(title: "主页", subtitle: nil, actionKey: "steamTabHome", container: "steam-menu")
            OverlayMenuButton(title: "库", subtitle: nil, actionKey: "steamTabLibrary", container: "steam-menu")
            OverlayMenuButton(title: "下载", subtitle: nil, actionKey: "steamTabDownloads", container: "steam-menu")
            OverlayMenuButton(title: "设置", subtitle: nil, actionKey: "steamTabSettings", container: "steam-menu")
            Divider().background(ShellTheme.panel)
            OverlayMenuButton(title: "电源 / 退出游戏…", subtitle: "长按 Guide 可直接打开", actionKey: "openPowerMenuKey", container: "steam-menu")
        }
        .padding(20)
        .frame(width: 320)
        .frame(maxHeight: .infinity)
        .background(ShellTheme.navy)
        .contentShape(Rectangle())
        .onTapGesture {}
    }
}

struct QuickAccessOverlay: View {
    @EnvironmentObject var model: DeckShellModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("快捷设置（…）")
                .font(.title3.bold())
                .foregroundStyle(.white)
            Group {
                settingRow(label: "FPS 上限", value: "\(model.launchProfiles.values.first?.fpsCap ?? 60)（每游戏页修改）")
                settingRow(label: "默认图形后端", value: GraphicsBackend.dxmt.label)
                settingRow(label: "分辨率缩放", value: "1.0x（P0 接入运行时缩放）")
            }
            Divider().background(ShellTheme.panel)
            VStack(alignment: .leading, spacing: 6) {
                Text("性能 HUD").font(.subheadline.bold()).foregroundStyle(.white)
                OverlayMenuButton(title: model.showPerformanceHUD ? "性能 HUD：开启（点击关闭）" : "性能 HUD：关闭（点击开启）", subtitle: nil, actionKey: "toggleHUD", container: "quick-access")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("待同步云存档").font(.subheadline.bold()).foregroundStyle(.white)
                Text(model.pendingSyncAppIDs.isEmpty ? "无待上传存档" : "\(model.pendingSyncAppIDs.count) 个游戏有待同步文件")
                    .font(.caption)
                    .foregroundStyle(model.pendingSyncAppIDs.isEmpty ? ShellTheme.green : ShellTheme.amber)
            }
            Text("iOS 不提供 TDP / 功耗滑块；亮度与音量通过系统控制中心或运行时接口控制。")
                .font(.caption)
                .foregroundStyle(ShellTheme.textSecondary)
            Spacer()
        }
        .padding(20)
        .frame(width: 340)
        .frame(maxHeight: .infinity)
        .background(ShellTheme.navy)
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private func settingRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline.bold()).foregroundStyle(.white)
            Text(value).font(.caption).foregroundStyle(ShellTheme.textSecondary)
        }
    }
}

struct PowerOverlay: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("电源").font(.title2.bold()).foregroundStyle(.white)
            OverlayMenuButton(title: "保存并退出当前游戏", subtitle: "优雅退出 Wine → 上传云存档 → 返回主界面", actionKey: "saveAndExit", container: "power")
            OverlayMenuButton(title: "重启运行时", subtitle: "清理 Wine 状态并重新载入 Shell", actionKey: "relaunchRuntime", container: "power")
            OverlayMenuButton(title: "取消", subtitle: nil, actionKey: "closeOverlay", container: "power")
        }
        .padding(24)
        .frame(width: 420)
        .background(RoundedRectangle(cornerRadius: 18).fill(ShellTheme.navy))
    }
}

struct InGameOverlay: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("游戏内菜单").font(.title2.bold()).foregroundStyle(.white)
            OverlayMenuButton(title: "继续游戏", subtitle: nil, actionKey: "closeOverlay", container: "ingame-overlay")
            OverlayMenuButton(title: "保存并退出", subtitle: "保存本地进度并同步到 Steam 云", actionKey: "saveAndExit", container: "ingame-overlay")
            OverlayMenuButton(title: "切换性能 HUD", subtitle: nil, actionKey: "toggleHUD", container: "ingame-overlay")
        }
        .padding(24)
        .frame(width: 420)
        .background(RoundedRectangle(cornerRadius: 18).fill(ShellTheme.navy))
    }
}

struct CloudConflictOverlay: View {
    @EnvironmentObject var model: DeckShellModel

    var body: some View {
        VStack(spacing: 12) {
            Text("云存档冲突").font(.title2.bold()).foregroundStyle(.white)
            Text("本地与云端存档均发生了变化，请选择保留哪一份（云端原文件会先备份）。")
                .font(.caption)
                .foregroundStyle(ShellTheme.textSecondary)
                .multilineTextAlignment(.center)
            OverlayMenuButton(title: "保留本地存档并上传", subtitle: "以本机修改为准", actionKey: "conflict-local", container: "conflict")
            OverlayMenuButton(title: "使用云端存档并下载", subtitle: "以云端修改为准", actionKey: "conflict-cloud", container: "conflict")
            OverlayMenuButton(title: "两份都保留（本地副本另存）", subtitle: nil, actionKey: "conflict-both", container: "conflict")
        }
        .padding(24)
        .frame(width: 460)
        .background(RoundedRectangle(cornerRadius: 18).fill(ShellTheme.navy))
    }
}
