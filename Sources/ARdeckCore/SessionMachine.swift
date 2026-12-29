// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

public enum SessionPhase: Equatable, Sendable {
    case idle
    case checkingEnvironment
    case pullingCloud
    case launching
    case running
    case savingExit
    case syncingCloud
    case conflict
    case cooldownRestart
    case failed(String)

    public var statusText: String {
        switch self {
        case .idle: "就绪"
        case .checkingEnvironment: "检查运行环境…"
        case .pullingCloud: "正在拉取云存档…"
        case .launching: "正在启动游戏…"
        case .running: "游戏中"
        case .savingExit: "正在保存游戏…"
        case .syncingCloud: "正在同步云存档…"
        case .conflict: "云存档冲突待处理"
        case .cooldownRestart: "正在重启运行时…"
        case .failed(let reason): "启动失败：\(reason)"
        }
    }
}

public struct GameSessionState: Equatable, Sendable {
    public var phase: SessionPhase
    public var activeGame: GameItem?
    public var lastGameID: Int?
    public var pendingQueue: PendingSyncQueue

    public init(phase: SessionPhase = .idle, activeGame: GameItem? = nil, lastGameID: Int? = nil, pendingQueue: PendingSyncQueue = PendingSyncQueue()) {
        self.phase = phase
        self.activeGame = activeGame
        self.lastGameID = lastGameID
        self.pendingQueue = pendingQueue
    }
}

public enum SessionEvent: Equatable, Sendable {
    case startRequested(GameItem)
    case environmentChecked(jitAllowed: Bool, increasedMemoryLimit: Bool)
    case cloudPullCompleted(hasConflict: Bool)
    /// Cold-start recovery: previously pending uploads for this app were
    /// acknowledged by the cloud layer before pulling remote changes.
    case pendingSyncFlushed(appID: Int, paths: [String])
    case conflictResolved(ConflictResolutionChoice)
    case runtimeReady
    /// The runtime host failed to launch the game. Must unlock the machine
    /// instead of leaving it stuck in `.launching`.
    case launchFailed(reason: String)
    case saveAndExitRequested
    case runtimeExited(changedPaths: [String], cleanly: Bool)
    case cloudSyncCompleted(uploadedPaths: [String])
    case cloudSyncFailed(reason: String)
    case relaunchFinished
}

public enum SessionEffect: Equatable, Sendable {
    case probeEnvironment
    /// Flushes pending uploads for this app first, then pulls/downloads remote changes.
    case pullCloud(appID: Int)
    case applyConflictResolution(ConflictResolutionChoice)
    case launchRuntime(GameItem)
    case requestGracefulExit(timeoutSeconds: Double)
    case collectChangedFilesAndUpload(appID: Int)
    case persistPendingQueue
    /// Restarts the app/runtime to clear Wine state (single-process iOS constraint).
    case relaunchApp
    case showCloudConflict
    case showError(String)
    case openShell
}

public struct SessionMachine: Equatable, Sendable {
    public private(set) var state: GameSessionState

    public init(state: GameSessionState = GameSessionState()) {
        self.state = state
    }

    /// Apps that still have unacknowledged cloud uploads (call at cold start before showing Library badges).
    public var pendingSyncAppIDs: [Int] { state.pendingQueue.pendingAppIDs }

    public mutating func handle(_ event: SessionEvent) -> [SessionEffect] {
        switch event {
        case .startRequested(let game):
            guard canStartNewSession else { return [] }
            state.activeGame = game
            state.lastGameID = game.appID
            state.phase = .checkingEnvironment
            return [.probeEnvironment]

        case .environmentChecked(let jitAllowed, let memoryLimit):
            guard state.phase == .checkingEnvironment, let game = state.activeGame else { return [] }
            guard jitAllowed else {
                let reason = "JIT 未启用，请按引导附加调试器后再试"
                state.phase = .failed(reason)
                return [.showError(reason)]
            }
            guard memoryLimit else {
                let reason = "未获得 Increased Memory Limit 权限（大游戏易 OOM）"
                state.phase = .failed(reason)
                return [.showError(reason)]
            }
            state.phase = .pullingCloud
            return [.pullCloud(appID: game.appID)]

        case .pendingSyncFlushed(let appID, let paths):
            guard state.phase == .pullingCloud, !paths.isEmpty else { return [] }
            state.pendingQueue.markSynced(appID: appID, paths: Set(paths))
            return [.persistPendingQueue]

        case .cloudPullCompleted(let hasConflict):
            guard state.phase == .pullingCloud, let game = state.activeGame else { return [] }
            if hasConflict {
                state.phase = .conflict
                return [.showCloudConflict]
            }
            state.phase = .launching
            return [.launchRuntime(game)]

        case .conflictResolved(let choice):
            guard state.phase == .conflict, let game = state.activeGame else { return [] }
            state.phase = .launching
            return [.applyConflictResolution(choice), .launchRuntime(game)]

        case .runtimeReady:
            guard state.phase == .launching else { return [] }
            state.phase = .running
            return []

        case .launchFailed(let reason):
            guard state.phase == .launching else { return [] }
            state.phase = .failed(reason)
            return [.showError(reason)]

        case .saveAndExitRequested:
            guard state.phase == .running else { return [] }
            state.phase = .savingExit
            return [.requestGracefulExit(timeoutSeconds: 8)]

        case .runtimeExited(let changedPaths, _):
            // Runs both after "保存并退出" and on an unexpected game exit/crash from .running.
            guard state.phase == .savingExit || state.phase == .running, let game = state.activeGame else { return [] }
            state.pendingQueue.markPending(appID: game.appID, paths: Set(changedPaths))
            guard !changedPaths.isEmpty || state.pendingQueue.record(for: game.appID) != nil else {
                state.phase = .cooldownRestart
                return [.persistPendingQueue, .relaunchApp]
            }
            state.phase = .syncingCloud
            return [.persistPendingQueue, .collectChangedFilesAndUpload(appID: game.appID)]

        case .cloudSyncCompleted(let uploadedPaths):
            guard state.phase == .syncingCloud, let game = state.activeGame else { return [] }
            state.pendingQueue.markSynced(appID: game.appID, paths: Set(uploadedPaths))
            state.phase = .cooldownRestart
            return [.persistPendingQueue, .relaunchApp]

        case .cloudSyncFailed:
            guard state.phase == .syncingCloud, let game = state.activeGame else { return [] }
            // Upload stays in pendingQueue (attempts+1); retried on next launch via pullCloud.
            state.pendingQueue.noteAttempt(appID: game.appID)
            state.phase = .cooldownRestart
            return [.persistPendingQueue, .relaunchApp]

        case .relaunchFinished:
            guard state.phase == .cooldownRestart else { return [] }
            state.phase = .idle
            return [.openShell]
        }
    }

    private var canStartNewSession: Bool {
        switch state.phase {
        case .idle: true
        case .failed: true
        default: false
        }
    }
}
