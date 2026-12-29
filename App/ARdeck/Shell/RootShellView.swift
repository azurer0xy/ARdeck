// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

struct RootShellView: View {
    @EnvironmentObject var model: DeckShellModel
    @StateObject private var gamepad = GamepadMonitor()

    var body: some View {
        ZStack {
            ShellTheme.background.ignoresSafeArea()
            if !model.isOnboarded {
                OnboardingView()
            } else {
                shellScaffold
            }
            overlayLayer
            toastLayer
        }
        .coordinateSpace(name: "ARdeckShell")
        .onPreferenceChange(FocusBoundsKey.self) { list in
            model.updateCandidates(list)
        }
        .simultaneousGesture(TapGesture().onEnded { model.noteTouch() })
        .onAppear {
            gamepad.model = model
            gamepad.start()
            Task { await model.refreshLibrary() }
        }
    }

    private var shellScaffold: some View {
        VStack(spacing: 0) {
            topBar
            if !isSessionBusy {
                tabStrip
            }
            ZStack {
                if model.sessionPhase == .running || model.sessionPhase == .savingExit || model.sessionPhase == .syncingCloud {
                    RunningGameView()
                } else if isSessionBusy {
                    SessionProgressView()
                } else if let last = model.path.last {
                    switch last {
                    case .gameDetail(let appID):
                        GamePageView(appID: appID)
                    }
                } else {
                    switch model.selectedTab {
                    case .home: HomeView()
                    case .library: LibraryView()
                    case .downloads: DownloadsView()
                    case .settings: SettingsView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footerHints
        }
        .background(
            LinearGradient(colors: [ShellTheme.navy.opacity(0.75), ShellTheme.background], startPoint: .top, endPoint: .bottom)
        )
    }

    private var isSessionBusy: Bool {
        switch model.sessionPhase {
        case .checkingEnvironment, .pullingCloud, .launching: true
        default: false
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Text("ARdeck")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            if let last = model.path.last, case .gameDetail = last {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.textSecondary)
                Text("游戏详情")
                    .font(.subheadline)
                    .foregroundStyle(ShellTheme.textSecondary)
            }
            Spacer()
            if model.sessionPhase != .idle {
                Label(model.sessionPhase.statusText, systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.accent)
            }
            if let name = model.connectedControllerName {
                Label(String(name.prefix(16)), systemImage: "gamecontroller.fill")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.textSecondary)
            }
            Image(systemName: "wifi")
                .foregroundStyle(ShellTheme.textSecondary)
            Image(systemName: "battery.75")
                .foregroundStyle(ShellTheme.textSecondary)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
            }
            Button {
                model.noteTouch()
                model.openOverlay(.quickAccess)
            } label: {
                Text("…")
                    .font(.title2.bold())
                    .frame(width: 36, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(ShellTheme.panel))
            }
            .buttonStyle(.plain)
            .focusRing(model.isFocused("action:openQuickAccess"))
            .focusTarget(id: "action:openQuickAccess", container: "topbar")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(ShellTheme.background.opacity(0.7))
    }

    private var tabStrip: some View {
        HStack(spacing: 12) {
            ForEach(TopTab.allCases, id: \.self) { tab in
                let id = "tab:\(tab.rawValue)"
                Button {
                    model.noteTouch()
                    model.selectTab(tab)
                } label: {
                    Text(tab.title)
                        .font(.system(size: 15, weight: model.selectedTab == tab ? .bold : .medium))
                        .foregroundStyle(model.selectedTab == tab ? .white : ShellTheme.textSecondary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(model.selectedTab == tab ? ShellTheme.panel : Color.white.opacity(0.04))
                        )
                }
                .buttonStyle(.plain)
                .focusRing(model.isFocused(id), scale: 1.03)
                .focusTarget(id: id, container: "tab-strip")
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 6)
    }

    private var footerHints: some View {
        HStack(spacing: 22) {
            Text("\(model.controllerKind.confirmGlyph) 确认")
            Text("\(model.controllerKind.backGlyph) 返回")
            Text("LB/RB 切换页面")
            Text("长按 Guide 电源")
            Spacer()
            Text("触屏可直接点击任意卡片")
                .foregroundStyle(ShellTheme.textSecondary.opacity(0.8))
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(ShellTheme.textSecondary)
        .padding(.horizontal, 26)
        .padding(.vertical, 7)
        .background(ShellTheme.background.opacity(0.85))
    }

    @ViewBuilder
    private var overlayLayer: some View {
        if let overlay = model.overlay {
            ZStack {
                Color.black.opacity(0.55).ignoresSafeArea()
                    .onTapGesture {
                        model.openOverlay(nil)
                    }
                switch overlay {
                case .steamMenu:
                    HStack { SteamMenuOverlay(); Spacer() }
                case .quickAccess:
                    HStack { Spacer(); QuickAccessOverlay() }
                case .power:
                    PowerOverlay()
                case .inGame:
                    InGameOverlay()
                case .cloudConflict:
                    CloudConflictOverlay()
                }
            }
        }
    }

    @ViewBuilder
    private var toastLayer: some View {
        if let banner = model.banner {
            VStack {
                Spacer()
                HStack(spacing: 12) {
                    Text(banner)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                    Button("好") { model.banner = nil }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ShellTheme.accent)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Capsule().fill(ShellTheme.panel).shadow(radius: 12))
                .padding(.bottom, 42)
            }
            .transition(.opacity)
        }
    }
}

struct SessionProgressView: View {
    @EnvironmentObject var model: DeckShellModel
    var body: some View {
        VStack(spacing: 20) {
            if let game = model.sessionMachine.state.activeGame {
                CoverImage(url: game.coverURL ?? GameItem.steamCoverURL(appID: game.appID))
                    .frame(width: 160, height: 220)
                    .cornerRadius(14)
                Text(game.title)
                    .font(.title2.bold())
                    .foregroundStyle(.white)
            }
            ProgressView()
                .tint(ShellTheme.accent)
            Text(model.sessionPhase.statusText)
                .font(.body)
                .foregroundStyle(ShellTheme.textSecondary)
        }
    }
}
