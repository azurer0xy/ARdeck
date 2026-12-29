// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct DownloadsView: View {
    @EnvironmentObject var model: DeckShellModel

    private var entries: [DownloadEntry] { model.downloads.entries }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("下载与存储（仅前台下载；iOS 切后台将暂停）")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
            if entries.isEmpty {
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
                        ForEach(entries) { entry in
                            downloadRow(entry)
                        }
                    }
                    .padding(.horizontal, 24)
                }
            }
        }
        .padding(.top, 16)
    }

    @ViewBuilder
    private func downloadRow(_ entry: DownloadEntry) -> some View {
        let rowID = "game:\(entry.appID)"
        VStack(alignment: .leading, spacing: 8) {
            Button {
                model.noteTouch()
                if let game = model.game(for: entry.appID) { model.openGame(game) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(entry.title).font(.headline).foregroundStyle(.white)
                        Spacer()
                        Text(entry.phase.label)
                            .font(.caption.bold())
                            .foregroundStyle(phaseColor(entry.phase))
                    }
                    if entry.totalBytes > 0 {
                        ProgressView(value: entry.progress)
                            .tint(phaseColor(entry.phase))
                    }
                    HStack {
                        if let summary = entry.bytesSummary {
                            Text(summary)
                        } else {
                            Text(phaseDetail(entry.phase))
                        }
                        Spacer()
                        if entry.totalBytes > 0 {
                            Text("\(Int(entry.progress * 100))%")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(ShellTheme.textSecondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(ShellTheme.navy))
            }
            .buttonStyle(.plain)
            .focusRing(model.isFocused(rowID))
            .focusTarget(id: rowID, container: "downloads-list")

            if entry.phase == .waitingForRuntime || isFailed(entry.phase) {
                HStack(spacing: 10) {
                    let retryID = "action:retryDownload:\(entry.appID)"
                    Button {
                        model.noteTouch()
                        model.retryDownload(appID: entry.appID)
                    } label: {
                        Text("重试")
                            .font(.caption.bold())
                            .foregroundStyle(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(ShellTheme.accent))
                    }
                    .buttonStyle(.plain)
                    .focusRing(model.isFocused(retryID))
                    .focusTarget(id: retryID, container: "downloads-list")

                    let cancelID = "action:cancelDownload:\(entry.appID)"
                    Button {
                        model.noteTouch()
                        model.cancelDownload(appID: entry.appID)
                    } label: {
                        Text("移除")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .focusRing(model.isFocused(cancelID))
                    .focusTarget(id: cancelID, container: "downloads-list")
                }
            }
        }
    }

    private func phaseColor(_ phase: DownloadPhase) -> Color {
        switch phase {
        case .completed: ShellTheme.green
        case .failed: ShellTheme.amber
        case .waitingForRuntime, .paused: ShellTheme.textSecondary
        default: ShellTheme.accent
        }
    }

    private func phaseDetail(_ phase: DownloadPhase) -> String {
        switch phase {
        case .queued: "即将开始下载 depot 内容"
        case .downloading: "正在从 Steam CDN 拉取游戏文件…"
        case .installing: "正在安装到 Wine 前缀…"
        case .paused: "下载已暂停"
        case .waitingForRuntime: "等待 Steam CM 下载会话"
        case .completed: "已安装，可开始游戏"
        case .failed(let reason): reason
        }
    }

    private func isFailed(_ phase: DownloadPhase) -> Bool {
        if case .failed = phase { return true }
        return false
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: DeckShellModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                settingsSection("Steam 账号与云存档") {
                    settingsRow(steamStatusText)
                    if model.isSignedIn {
                        let syncID = "action:steamSync"
                        Button {
                            model.noteTouch()
                            model.runAction("steamSync")
                        } label: {
                            Text(model.isSigningIn ? "正在同步 Steam 库存…" : "重新同步 Steam 库存")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isSigningIn)
                        .focusRing(model.isFocused(syncID))
                        .focusTarget(id: syncID, container: "settings-list")

                        let signOutID = "action:steamSignOut"
                        Button {
                            model.noteTouch()
                            model.runAction("steamSignOut")
                        } label: {
                            Text("退出 Steam 账号")
                                .font(.subheadline.bold())
                                .foregroundStyle(ShellTheme.amber)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .focusRing(model.isFocused(signOutID))
                        .focusTarget(id: signOutID, container: "settings-list")
                    } else {
                        settingsRow("尚未登录 Steam。前往下方「维护 → 重新运行开机自检」进入登录页，推荐用「Steam 账号名 + 密码 + Steam Guard」登录，可同时获得库存同步与真实游戏下载权限。")
                    }
                    if let error = model.steamError {
                        settingsRow("Steam 错误：\(error)")
                    }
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
                settingsSection("JIT 回环连接（SideStore + WireGuard / LocalDevVPN）") {
                    LoopbackStatusRows()   // LoopbackStatus.swift
                    settingsRow("只在启用 JIT 的几秒内需要隧道；JIT 开启后即可关闭。Madeira 重启后需要重新启用 JIT。")
                }
                settingsSection("维护") {
                    let resetID = "action:resetOnboarding"
                    Button {
                        model.noteTouch()
                        model.runAction("resetOnboarding")
                    } label: {
                        Text("重新运行开机自检（JIT / 内存权限 / Steam 登录）")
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

    private var steamStatusText: String {
        if model.isSignedIn {
            let name = model.accountName ?? "Steam 账号"
            return "已登录：\(name) · 库存 \(model.games.count) 款游戏"
        }
        return "未登录 Steam（演示模式）"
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