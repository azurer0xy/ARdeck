// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import ARdeckCore

/// Surface shown while a session is running. In an integrated Madeira build, the
/// Wine/FEX Metal game view is hosted behind this layer and virtual buttons feed
/// `GamepadInput.shared` (XInput + touch merge into player 1).
struct RunningGameView: View {
    @EnvironmentObject var model: DeckShellModel
    @State private var floatingOffset = CGSize.zero

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.05, blue: 0.08)
            if let appID = model.sessionMachine.state.activeGame?.appID {
                CoverImage(url: GameItem.steamHeroURL(appID: appID))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .opacity(0.28)
            }

            VStack(spacing: 8) {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(ShellTheme.accent.opacity(0.7))
                Text("游戏运行中（独立演示表面）")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text("接入 Madeira 后此处显示 Wine/FEX 游戏画面；手柄经 250Hz XInput，触屏按钮同时合并为玩家 1。")
                    .font(.caption)
                    .foregroundStyle(ShellTheme.textSecondary)
                    .padding(.horizontal, 40)
            }

            // Touch virtual controls: left D-pad cluster + right ABXY cluster.
            VStack {
                Spacer()
                HStack {
                    dpadCluster
                        .padding(.leading, 28)
                    Spacer()
                    abxyCluster
                        .padding(.trailing, 28)
                }
                .padding(.bottom, 16)
            }

            // Draggable floating overlay button.
            VStack {
                HStack {
                    Spacer()
                    Button {
                        model.noteTouch()
                        model.openOverlay(.inGame)
                    } label: {
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(Circle().fill(ShellTheme.panel.opacity(0.8)))
                    }
                    .buttonStyle(.plain)
                    .offset(floatingOffset)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                floatingOffset = value.translation
                            }
                    )
                    .padding(.trailing, 24)
                    .padding(.top, 10)
                }
                Spacer()
            }

            if model.showPerformanceHUD {
                VStack {
                    HStack {
                        Text("60 FPS · DXMT · 热状态 nominal")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.65)))
                            .foregroundStyle(ShellTheme.green)
                            .padding(12)
                        Spacer()
                    }
                    Spacer()
                }
            }

            if model.sessionPhase == .savingExit || model.sessionPhase == .syncingCloud {
                ZStack {
                    Color.black.opacity(0.6)
                    VStack(spacing: 12) {
                        ProgressView().tint(ShellTheme.accent)
                        Text(model.sessionPhase.statusText)
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    private var dpadCluster: some View {
        VStack(spacing: 6) {
            VirtualPadButton(controlID: "dpad-up", label: "▲", glyphColor: ShellTheme.textSecondary)
            HStack(spacing: 22) {
                VirtualPadButton(controlID: "dpad-left", label: "◀", glyphColor: ShellTheme.textSecondary)
                VirtualPadButton(controlID: "dpad-right", label: "▶", glyphColor: ShellTheme.textSecondary)
            }
            VirtualPadButton(controlID: "dpad-down", label: "▼", glyphColor: ShellTheme.textSecondary)
        }
    }

    private var abxyCluster: some View {
        VStack(spacing: 6) {
            VirtualPadButton(controlID: "pad-y", label: "Y", glyphColor: ShellTheme.accent)
            HStack(spacing: 22) {
                VirtualPadButton(controlID: "pad-x", label: "X", glyphColor: ShellTheme.accent)
                VirtualPadButton(controlID: "pad-b", label: "B", glyphColor: ShellTheme.accent)
            }
            VirtualPadButton(controlID: "pad-a", label: "A", glyphColor: ShellTheme.accent)
        }
    }
}

private struct VirtualPadButton: View {
    @EnvironmentObject var model: DeckShellModel
    let controlID: String
    let label: String
    let glyphColor: Color

    private var isModelPressed: Bool {
        model.pressedVirtualControls.contains(controlID)
    }

    var body: some View {
        Button {} label: {
            Text(label)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(glyphColor)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.black.opacity(0.45)))
        }
        .buttonStyle(PadButtonStyle(modelPressed: isModelPressed))
        .simultaneousGesture(
            // Press/release go through DeckShellModel.virtualControl → InputArbitrator,
            // which drops them while an overlay is open and otherwise routes them as
            // touch controls merged into player 1.
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !model.pressedVirtualControls.contains(controlID) {
                        model.virtualControl(controlID, pressed: true)
                    }
                }
                .onEnded { _ in
                    model.virtualControl(controlID, pressed: false)
                }
        )
        .accessibilityIdentifier("virtual-control-\(controlID)")
    }
}

private struct PadButtonStyle: ButtonStyle {
    var modelPressed: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let active = configuration.isPressed || modelPressed
        return configuration.label
            .scaleEffect(active ? 1.12 : 1.0)
            .overlay(
                Circle().stroke(active ? ShellTheme.accent : Color.white.opacity(0.35), lineWidth: 2)
            )
            .opacity(active ? 0.95 : 0.65)
    }
}
