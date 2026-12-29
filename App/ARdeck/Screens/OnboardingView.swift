// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct OnboardingView: View {
    @EnvironmentObject var model: DeckShellModel
    @State private var snapshot: EnvironmentSnapshot?
    @State private var account = ""
    @State private var steamGuardCode = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    Text("ARdeck")
                        .font(.system(size: 44, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text("掌机模式 · 手柄与触屏双模式")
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
            Text("2. Steam 登录（接入 Madeira SwiftSteam 后启用）")
                .font(.headline)
                .foregroundStyle(.white)
            TextField("Steam 账号名", text: $account)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
            SecureField("Steam Guard 验证码（首次）", text: $steamGuardCode)
                .textFieldStyle(.roundedBorder)
            Text("集成构建将调用 Madeira `SteamSignIn`（IAuthenticationService 协议，密码 + Steam Guard，token 存 Keychain）。纯手柄输入时请使用手柄网格键盘组件（GridKeyboard）。")
                .font(.caption)
                .foregroundStyle(ShellTheme.textSecondary)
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
