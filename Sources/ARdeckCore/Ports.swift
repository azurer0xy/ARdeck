// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

public struct EnvironmentSnapshot: Equatable, Sendable {
    public var jitAllowed: Bool
    public var increasedMemoryLimit: Bool
    public var debuggerAttached: Bool
    public var thermalStateLabel: String
    public var lowPowerMode: Bool
    public var freeStorageBytes: UInt64

    public init(jitAllowed: Bool, increasedMemoryLimit: Bool, debuggerAttached: Bool, thermalStateLabel: String = "nominal", lowPowerMode: Bool = false, freeStorageBytes: UInt64 = 0) {
        self.jitAllowed = jitAllowed
        self.increasedMemoryLimit = increasedMemoryLimit
        self.debuggerAttached = debuggerAttached
        self.thermalStateLabel = thermalStateLabel
        self.lowPowerMode = lowPowerMode
        self.freeStorageBytes = freeStorageBytes
    }
}

public protocol EnvironmentProbing: Sendable {
    func snapshot() async -> EnvironmentSnapshot
}

public protocol LibraryProviding: Sendable {
    func fetchLibrary() async throws -> [GameItem]
}

public protocol RuntimeHosting: Sendable {
    func launch(appID: Int, profile: GameLaunchProfile) async throws
    func requestGracefulExit(timeoutSeconds: Double) async -> (cleanly: Bool, changedPaths: [String])
}

public enum DepotDownloadError: Error, LocalizedError, Equatable, Sendable {
    case runtimeUnavailable
    case contentUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .runtimeUnavailable:
            "当前独立 Shell 未内嵌 Steam 下载引擎（depot 下载需要 Madeira 运行时的 Steam CM 会话）"
        case .contentUnavailable(let reason):
            "游戏内容不可用：\(reason)"
        }
    }
}

/// Downloads and installs the depot content for a Steam app into the active
/// Wine prefix. Integrated builds back this with Madeira's `SteamInstall`
/// (authenticated CM session); the standalone shell has no engine, so tasks
/// stay in `DownloadPhase.waitingForRuntime`.
public protocol DepotDownloading: Sendable {
    /// Reports `(receivedBytes, totalBytes)` on the main actor as data arrives.
    func download(
        appID: Int,
        onProgress: @escaping @Sendable (_ receivedBytes: Int64, _ totalBytes: Int64) async -> Void
    ) async throws
}

public struct GameLaunchProfile: Equatable, Codable, Sendable {
    public var graphicsBackend: GraphicsBackend
    public var fpsCap: Int
    public var resolutionScale: Double
    public var touchControlsEnabled: Bool

    public init(graphicsBackend: GraphicsBackend = .dxmt, fpsCap: Int = 60, resolutionScale: Double = 1.0, touchControlsEnabled: Bool = true) {
        self.graphicsBackend = graphicsBackend
        self.fpsCap = fpsCap
        self.resolutionScale = resolutionScale
        self.touchControlsEnabled = touchControlsEnabled
    }
}

public enum GraphicsBackend: String, Codable, CaseIterable, Sendable {
    case dxmt
    case kosmicKrisp
    case dxvk

    public var label: String {
        switch self {
        case .dxmt: "DXMT (默认)"
        case .kosmicKrisp: "KosmicKrisp (Vulkan-on-Metal)"
        case .dxvk: "DXVK + Vulkan 驱动"
        }
    }
}

/// Deterministic mock used by unit tests and SwiftUI Previews before Madeira is linked.
public struct MockEnvironmentProbe: EnvironmentProbing {
    public var value: EnvironmentSnapshot
    public init(value: EnvironmentSnapshot = EnvironmentSnapshot(jitAllowed: true, increasedMemoryLimit: true, debuggerAttached: true)) {
        self.value = value
    }
    public func snapshot() async -> EnvironmentSnapshot { value }
}

public struct MockLibraryProvider: LibraryProviding {
    public var games: [GameItem]
    public init(games: [GameItem] = GameItem.sampleLibrary) { self.games = games }
    public func fetchLibrary() async throws -> [GameItem] { games }
}

public extension GameItem {
    static let sampleLibrary: [GameItem] = [
        GameItem(appID: 413150, title: "Stardew Valley", isInstalled: true, playtimeMinutes: 6420, compatibility: .verified, cloudState: .synced),
        GameItem(appID: 1145360, title: "Hades", isInstalled: true, playtimeMinutes: 1830, compatibility: .playableWithIssues, cloudState: .pendingUpload),
        GameItem(appID: 367520, title: "Hollow Knight", isInstalled: false, playtimeMinutes: 910, compatibility: .verified, cloudState: .unknown),
        GameItem(appID: 620, title: "Portal 2", isInstalled: true, isDownloading: true, downloadProgress: 0.42, compatibility: .playableWithIssues, cloudState: .unknown),
    ]
}
