// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation
import ARdeckCore

enum MadeiraBridgeError: Error, LocalizedError {
    case notLinkedToRuntime

    var errorDescription: String? {
        switch self {
        case .notLinkedToRuntime: "尚未接入 Madeira 运行时（当前为独立 Shell 演示模式）"
        }
    }
}

/// Maps ARdeck's LibraryProviding to Madeira's Steam library modules.
/// Integration targets (see docs/INTEGRATION.md):
///   - app/Madeira/SwiftSteam/Library/SteamLibraryFetcher.swift  -> owned apps + PICS metadata
///   - app/Madeira/SwiftSteam/SteamGames.swift (`SteamGamesRules.items`) -> install/download state
///   - app/Madeira/SteamGames.swift (`SteamGamesRules.cover`)    -> cover artwork URL resolution
struct MadeiraBridgeLibraryProvider: LibraryProviding {
    var useMockData: Bool = true

    func fetchLibrary() async throws -> [GameItem] {
        guard !useMockData else { return GameItem.sampleLibrary }
        // TODO(M0): call SteamLibraryFetcher / SteamGamesRules.items and map to GameItem.
        return GameItem.sampleLibrary
    }
}

/// Maps ARdeck's RuntimeHosting to Madeira's single-process Wine/FEX launch pipeline.
/// Integration targets (see docs/INTEGRATION.md):
///   - LibraryEntry launch flow in app/Madeira/ContentView.swift (`launchLibraryEntry`)
///   - app/Madeira/GameProfiles.swift for per-game graphics & FPS overrides
///   - app/Madeira/GamepadInput.swift (`GamepadInput.shared`) for XInput + touch merge
final class MadeiraBridgeRuntimeHost: RuntimeHosting, @unchecked Sendable {
    private let lock = NSLock()
    private var activeAppID: Int?

    func launch(appID: Int, profile: GameLaunchProfile) async throws {
        // Standalone shell: enter a mock running state so overlay & session state machine can be exercised.
        // TODO(M0): replace with Madeira Dock / LibraryEntry launch and swap the root Metal view.
        lock.lock()
        activeAppID = appID
        lock.unlock()
    }

    func requestGracefulExit(timeoutSeconds: Double) async -> (cleanly: Bool, changedPaths: [String]) {
        // TODO(M0): request WM_CLOSE to the Wine game window, wait up to timeoutSeconds,
        // then diff the game prefix save paths. Return changedPaths (relative to prefix roots)
        // so SessionMachine can enqueue & upload them before relaunching.
        lock.lock()
        activeAppID = nil
        lock.unlock()
        try? await Task.sleep(nanoseconds: 300_000_000)
        return (true, [])
    }
}
