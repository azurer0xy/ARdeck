// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct OnboardingView: View {
    @EnvironmentObject var model: DeckShellModel
    @State private var snapshot: EnvironmentSnapshot?
    @State private var steamID = ""
    @State private var apiKey = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    Text("ARdeck")
                        .font(.system(size: 44, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text("iOS 上的 Windows / Steam Deck 模拟器 · 登录 Steam 下载并运行库存游戏")
                        .foregroundStyle(ShellTheme.textSecondary)
                }
                .padding(.top, 18)

                HStack(alignment: .top, spacing: 20) {
                    environmentCard
                    signInCard
                }
                .padding(.horizontal, 32)

                Button {
                    model.noteTouch()
                    model.finishOnboarding()
                } label: {
                    Text(model.accountName == nil ? "进入掌机模式（演示模式）" : "进入掌机模式")
                        .font(.headline)
                        .frame(maxWidth: 360)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(ShellTheme.accent))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .focusRing(model.isFocused("action:finishOnboarding"))
                .focusTarget(id: "action:finishOnboarding", container: "onboarding")
                .padding(.bottom, 20)
            }
        }
        .task {
            snapshot = await IOSEnvironmentProbe().snapshot()
        }
    }

    private var environmentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("1. 运行环境自检").font(.headline).foregroundStyle(.white)
            statusRow(title: "JIT 执行权限", ok: snapshot?.jitAllowed ?? false, detail: "未开启时请用 StikDebug / LiveContainer 附加调试器")
            statusRow(title: "Increased Memory Limit", ok: snapshot?.increasedMemoryLimit ?? false, detail: "免费 SideStore 账号可用 GetMoreRam 一次性修复")
            statusRow(title: "横屏锁定与全屏", ok: true, detail: "已自动隐藏 Home 横条与状态栏")
            Text("外部手柄通过系统蓝牙配对后自动识别（Xbox / DualSense / Switch Pro / MFi）。")
                .font(.caption)
                .foregroundStyle(ShellTheme.textSecondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(ShellTheme.navy))
    }

    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("2. Steam 登录与库存同步")
                    .font(.headline)
                    .foregroundStyle(.white)
                if model.isSignedIn, let name = model.accountName {
                    Text("已登录：\(name)")
                        .font(.caption.bold())
                        .foregroundStyle(ShellTheme.green)
                }
            }
            TextField("SteamID64（17 位数字，例如 7656119…）", text: $steamID)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.numberPad)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Steam Web API Key（32 位十六进制）", text: $apiKey)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            let signInID = "action:steamSignIn"
            Button {
                model.noteTouch()
                Task { await model.signInToSteam(steamID64: steamID, key: apiKey) }
            } label: {
                HStack(spacing: 8) {
                    if model.isSigningIn { ProgressView().tint(.black) }
                    Text(model.isSigningIn ? "正在连接 Steam…" : "登录并同步库存")
                        .font(.subheadline.bold())
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(ShellTheme.accent))
            }
            .buttonStyle(.plain)
            .disabled(model.isSigningIn)
            .focusRing(model.isFocused(signInID))
            .focusTarget(id: signInID, container: "onboarding")
            if let error = model.steamError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(ShellTheme.amber)
            } else if model.isSignedIn {
                Text("已从 Steam 拉取 \(model.games.count) 款库存游戏；进入掌机模式后可在库中安装并运行。")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.green)
            } else {
                Text("Web API Key 获取：https://steamcommunity.com/dev/apikey （Key 只保存在本机，不会上传）。账号密码 + Steam Guard 登录由 Madeira SwiftSteam 在集成构建中提供；纯手柄输入请使用手柄网格键盘。")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.textSecondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(ShellTheme.navy))
    }

    private func statusRow(title: String, ok: Bool, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? ShellTheme.green : ShellTheme.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(.white)
                Text(detail).font(.caption).foregroundStyle(ShellTheme.textSecondary)
            }
        }
    }
}
