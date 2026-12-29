// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation
import ARdeckCore

/// Bridges the Shell to Madeira's vendored SwiftSteam module (GPL-3.0-or-later
/// with Madeira Converter Exception). Uses Steam's IAuthenticationService for
/// account/password + Steam Guard sign-in, then a persistent WebSocket CM
/// session (`SteamSession`) for the license-backed owned-games library and
/// authenticated CDN depot downloads into a standard `steamapps` tree.
@MainActor
final class SteamCMBridge: DepotDownloading {
    static let shared = SteamCMBridge()

    private var session: SteamSession?
    private var credentialAuth: SteamCredentialAuth?
    private var cachedApps: [Int: SteamAppInfo] = [:]

    private init() {}

    var hasSavedToken: Bool { SteamSignIn.isSignedIn }

    /// Root directory laid out like a PC Steam library: `<root>/steamapps/common/<game>`.
    nonisolated static func steamAppsURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SteamLibrary/steamapps", isDirectory: true)
    }

    /// Starts account/password sign-in. Returns a Steam Guard prompt when Steam
    /// requires a code or mobile confirmation; nil when tokens can be polled immediately.
    func beginCredentialSignIn(username: String, password: String) async throws -> SteamGuardPrompt? {
        let auth = SteamCredentialAuth()
        credentialAuth = auth
        return try await auth.begin(username: username, password: password)
    }

    func submitSteamGuard(code: String, type: SteamGuardType) async throws {
        guard let credentialAuth else { throw SteamError.authSessionExpired }
        try await credentialAuth.submitSteamGuardCode(code, type: type)
    }

    /// Polls auth status until Steam issues tokens, stores them in the Keychain
    /// via `SteamSignIn`, and opens the authenticated CM session + library.
    func finishCredentialSignIn() async throws -> (persona: String, games: [GameItem]) {
        guard let credentialAuth else { throw SteamError.authSessionExpired }
        let tokens = try await credentialAuth.pollForTokens()
        guard SteamSignIn.store(accountName: tokens.accountName, refreshToken: tokens.refreshToken, accessToken: tokens.accessToken) else {
            throw SteamError.authenticationFailed("无法将登录令牌写入系统 Keychain")
        }
        self.credentialAuth = nil
        let session = try await connectedSession()
        let items = try await fetchOwnedGames(session: session)
        return (tokens.accountName, items)
    }

    func restoreAndFetchLibrary() async throws -> [GameItem] {
        let session = try await connectedSession()
        return try await fetchOwnedGames(session: session)
    }

    private func connectedSession() async throws -> SteamSession {
        if let session {
            try await session.ensureConnected()
            return session
        }
        let created = SteamSession()
        session = created
        try await created.connectAndLogin()
        try await created.ensureConnected()
        return created
    }

    private func fetchOwnedGames(session: SteamSession) async throws -> [GameItem] {
        let apps = try await SteamLibraryFetcher(session: session).fetchOwnedApps()
        var items: [GameItem] = []
        let steamApps = Self.steamAppsURL()
        for app in apps where app.appID > 0 {
            guard !app.name.isEmpty else { continue }
            cachedApps[Int(app.appID)] = app
            let id = Int(app.appID)
            let installed = SteamInstallFiles.buildID(appID: id, steamApps: steamApps) != nil
            items.append(GameItem(
                appID: id,
                title: app.name,
                coverURL: GameItem.steamCoverURL(appID: id),
                isInstalled: installed
            ))
        }
        return items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    nonisolated func download(
        appID: Int,
        onProgress: @escaping @Sendable (Int64, Int64) async -> Void
    ) async throws {
        try await performDownload(appID: appID, onProgress: onProgress)
    }

    @MainActor
    private func performDownload(
        appID: Int,
        onProgress: @escaping @Sendable (Int64, Int64) async -> Void
    ) async throws {
        guard SteamSignIn.isSignedIn else {
            throw SteamError.authenticationFailed("请先使用 Steam 账号密码登录（该会话才有游戏下载权限）")
        }
        let session = try await connectedSession()
        let app: SteamAppInfo
        if let cached = cachedApps[appID] {
            app = cached
        } else if let fetched = try await SteamLibraryFetcher(session: session).fetchAppInfo(appID: UInt32(appID)) {
            app = fetched
            cachedApps[appID] = fetched
        } else {
            throw SteamError.depotNotFound(UInt32(appID))
        }
        let steamApps = Self.steamAppsURL()
        try FileManager.default.createDirectory(at: steamApps, withIntermediateDirectories: true)
        let downloader = DepotDownloader(session: session)
        _ = try await downloader.install(app, steamApps: steamApps) { progress in
            let done = Int64(progress.doneBytes)
            let total = Int64(progress.totalBytes)
            Task { await onProgress(done, total) }
        }
    }

    func signOut() {
        session?.disconnect()
        session = nil
        credentialAuth = nil
        cachedApps.removeAll()
        SteamSignIn.signOut()
    }
}
