// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation
import SwiftUI
import Combine
import ARdeckCore

enum ShellRoute: Equatable, Hashable {
    case gameDetail(appID: Int)
}

enum ShellOverlay: Equatable, Identifiable {
    case steamMenu
    case quickAccess
    case power
    case inGame
    case cloudConflict

    var id: String {
        switch self {
        case .steamMenu: "steamMenu"
        case .quickAccess: "quickAccess"
        case .power: "power"
        case .inGame: "inGame"
        case .cloudConflict: "cloudConflict"
        }
    }

    /// Containers that belong to an overlay. Focus candidates in these
    /// containers are only visible to the focus engine while that overlay is open.
    static let overlayContainerNames: Set<String> = ["steam-menu", "quick-access", "power", "ingame-overlay", "conflict"]

    var containerName: String {
        switch self {
        case .steamMenu: "steam-menu"
        case .quickAccess: "quick-access"
        case .power: "power"
        case .inGame: "ingame-overlay"
        case .cloudConflict: "conflict"
        }
    }
}

private struct PersistedPreferences: Codable {
    var profiles: [String: GameLaunchProfile]
    var showPerformanceHUD: Bool

    init(profiles: [String: GameLaunchProfile] = [:], showPerformanceHUD: Bool = true) {
        self.profiles = profiles
        self.showPerformanceHUD = showPerformanceHUD
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        profiles = try container.decodeIfPresent([String: GameLaunchProfile].self, forKey: .profiles) ?? [:]
        showPerformanceHUD = try container.decodeIfPresent(Bool.self, forKey: .showPerformanceHUD) ?? true
    }

    enum CodingKeys: String, CodingKey {
        case profiles
        case showPerformanceHUD
    }
}

@MainActor
final class DeckShellModel: ObservableObject {
    // Navigation & presentation
    @Published var isOnboarded: Bool
    @Published var selectedTab: TopTab = .home
    @Published var path: [ShellRoute] = []
    @Published var overlay: ShellOverlay?
    @Published var searchQuery: String = ""
    @Published var isSearching: Bool = false
    @Published var showPerformanceHUD: Bool = true
    @Published var banner: String?
    @Published var accountName: String?

    // Data
    @Published var games: [GameItem] = GameItem.sampleLibrary
    @Published var isSignedIn: Bool = false
    @Published var launchProfiles: [Int: GameLaunchProfile] = [:]

    // Focus & Input
    @Published var focusEngine = FocusEngine()
    @Published var arbitrator = InputArbitrator()
    @Published private(set) var candidates: [FocusCandidate] = []
    @Published var controllerKind: ControllerKind = .xbox
    @Published var connectedControllerName: String?
    @Published private(set) var pressedVirtualControls: Set<String> = []
    private var rawCandidates: [FocusCandidate] = []

    // Session
    @Published private(set) var sessionMachine: SessionMachine
    private let pendingFileURL: URL
    private var environmentProbe: any EnvironmentProbing
    private var libraryProvider: any LibraryProviding
    private var runtimeHost: any RuntimeHosting
    private static let preferencesKey = "ardeck.preferences.v1"
    private static let pageHeight: Double = 420

    init(
        environmentProbe: any EnvironmentProbing = IOSEnvironmentProbe(),
        libraryProvider: any LibraryProviding = MadeiraBridgeLibraryProvider(),
        runtimeHost: any RuntimeHosting = MadeiraBridgeRuntimeHost()
    ) {
        self.environmentProbe = environmentProbe
        self.libraryProvider = libraryProvider
        self.runtimeHost = runtimeHost
        self.isOnboarded = UserDefaults.standard.bool(forKey: "ardeck.onboarded")
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let fileURL = support.appendingPathComponent("ARdeck/pending-sync.json")
        self.pendingFileURL = fileURL
        let queue = PendingSyncQueue.load(from: fileURL)
        self.sessionMachine = SessionMachine(state: GameSessionState(pendingQueue: queue))
        loadPreferences()
        syncArbitratorContext()
    }

    var pendingSyncAppIDs: [Int] { sessionMachine.pendingSyncAppIDs }
    var isRingVisible: Bool { focusEngine.isRingVisible }
    var sessionPhase: SessionPhase { sessionMachine.state.phase }

    func finishOnboarding() {
        isOnboarded = true
        UserDefaults.standard.set(true, forKey: "ardeck.onboarded")
        Task { await refreshLibrary() }
    }

    func refreshLibrary() async {
        do {
            games = try await libraryProvider.fetchLibrary()
        } catch {
            banner = "库加载失败：\(error.localizedDescription)"
        }
    }

    func updateCandidates(_ new: [FocusCandidate]) {
        var unique: [String: FocusCandidate] = [:]
        for item in new { unique[item.id] = item }
        rawCandidates = Array(unique.values)
        rebuildCandidates()
    }

    // MARK: - Focus scoping

    /// Content container that should receive initial focus for the current screen.
    private var preferredContainer: String? {
        if overlay != nil { return nil }
        if !isOnboarded { return "onboarding" }
        if path.last != nil { return "game-actions" }
        switch selectedTab {
        case .home: return "home-all"
        case .library: return "library-grid"
        case .downloads: return "downloads-list"
        case .settings: return "settings-list"
        }
    }

    /// Modal isolation: while an overlay is open only its own candidates are
    /// reachable; while closed, overlay candidates are hidden from the shell.
    private func isCandidateInScope(_ container: String) -> Bool {
        if let overlay {
            return container == overlay.containerName
        }
        return !ShellOverlay.overlayContainerNames.contains(container)
    }

    private func rebuildCandidates() {
        candidates = rawCandidates.filter { isCandidateInScope($0.container) }
        focusEngine.validate(candidates: candidates, preferring: preferredContainer)
    }

    /// Called after programmatic navigation (tab switch, opening a game, going
    /// back, returning from a session). Restores the remembered focus of the
    /// screen's content container, and reveals the ring when the navigation was
    /// gamepad-driven so the first confirm never lands on an invisible top bar.
    private func resetFocusForNewScreen(showRing: Bool? = nil) {
        focusEngine = FocusEngine(containerMemory: focusEngine.containerMemory)
        rebuildCandidates()
        if let container = preferredContainer {
            focusEngine.restore(container: container, candidates: candidates)
        }
        let wantsRing = showRing ?? isGamepadDriven
        if wantsRing { focusEngine.showRing() }
    }

    private var isGamepadDriven: Bool {
        if case .touch = arbitrator.lastSource { return false }
        return true
    }

    // MARK: - Preferences persistence

    private func loadPreferences() {
        guard let data = UserDefaults.standard.data(forKey: Self.preferencesKey),
              let prefs = try? JSONDecoder().decode(PersistedPreferences.self, from: data) else { return }
        launchProfiles = Dictionary(uniqueKeysWithValues: prefs.profiles.compactMap { key, value in
            Int(key).map { ($0, value) }
        })
        showPerformanceHUD = prefs.showPerformanceHUD
    }

    private func savePreferences() {
        let profiles = Dictionary(uniqueKeysWithValues: launchProfiles.map { (String($0.key), $0.value) })
        let prefs = PersistedPreferences(profiles: profiles, showPerformanceHUD: showPerformanceHUD)
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: Self.preferencesKey)
        }
    }

    func togglePerformanceHUD() {
        showPerformanceHUD.toggle()
        savePreferences()
    }

    func isFocused(_ id: String) -> Bool {
        focusEngine.isRingVisible && focusEngine.currentID == id
    }

    // MARK: - Input entry points

    func noteTouch() {
        var focus = focusEngine
        _ = arbitrator.handle(.touchBegan(targetID: nil), focus: &focus)
        focusEngine = focus
    }

    func handleGamepadButton(_ button: ShellButton, vendorID: String) {
        var focus = focusEngine
        let effects = arbitrator.handle(.button(button, source: .gamepad(id: vendorID, kind: controllerKind)), focus: &focus)
        focusEngine = focus
        executeInputEffects(effects, candidates: candidates)
    }

    func handleAction(_ action: ShellAction) {
        executeInputEffects([.shellAction(action)], candidates: candidates)
    }

    /// Entry point for the on-screen virtual pad in `RunningGameView`.
    /// Press and release are routed through the same arbitrator as physical
    /// gamepad input so the overlay lock applies to touch controls too.
    func virtualControl(_ controlID: String, pressed: Bool) {
        var focus = focusEngine
        let effects = arbitrator.handle(.virtualControl(controlID: controlID, isPressed: pressed), focus: &focus)
        focusEngine = focus
        for effect in effects {
            guard case .routeTouchControlToGame(let id, let isPressed) = effect else { continue }
            if isPressed {
                pressedVirtualControls.insert(id)
            } else {
                pressedVirtualControls.remove(id)
            }
            // Integration hook: forward (id, isPressed) to
            // Madeira `GamepadInput.shared.configureTouch(controls:acceptingInput:)`
            // / `touch(owner:control:value:)` so touch merges into player 1.
        }
    }

    private func executeInputEffects(_ effects: [InputEffect], candidates: [FocusCandidate]) {
        for effect in effects {
            switch effect {
            case .shellAction(let action):
                switch action {
                case .moveFocus(let direction):
                    var focus = focusEngine
                    let next = focus.move(direction, in: candidates)
                    focusEngine = focus
                    if next != nil { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.4) }
                case .confirm:
                    activateFocused()
                case .back:
                    goBack()
                case .previousTab:
                    switchTab(by: -1)
                case .nextTab:
                    switchTab(by: 1)
                case .pageUp:
                    moveFocusPage(.up)
                case .pageDown:
                    moveFocusPage(.down)
                case .openSteamMenu:
                    openOverlay(overlay == .steamMenu ? nil : .steamMenu)
                case .openQuickAccess:
                    openOverlay(overlay == .quickAccess ? nil : .quickAccess)
                case .openPowerMenu:
                    openOverlay(.power)
                case .toggleInGameOverlay:
                    if case .inGame(let open) = arbitrator.context {
                        if open { overlay = nil } else { overlay = .inGame }
                    } else if sessionMachine.state.phase == .running {
                        overlay = overlay == .inGame ? nil : .inGame
                    }
                    syncArbitratorContext()
                case .contextAction:
                    toggleFavoriteForFocused()
                case .search:
                    isSearching = true
                }
            case .touchDirect, .routeGamepadToGame, .routeTouchControlToGame, .swallow:
                break // Routed by runtime host in integrated build (Madeira GamepadInput)
            }
        }
    }

    private func moveFocusPage(_ direction: Direction) {
        var focus = focusEngine
        let next = focus.movePage(direction, in: candidates, pageHeight: Self.pageHeight)
        focusEngine = focus
        if next != nil { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.4) }
    }

    private func toggleFavoriteForFocused() {
        guard let id = focusEngine.currentID, id.hasPrefix("game:"),
              let appID = Int(String(String(id.dropFirst(5)).prefix(while: { $0.isNumber }))),
              let index = games.firstIndex(where: { $0.appID == appID }) else { return }
        games[index].isFavorite.toggle()
        banner = games[index].isFavorite ? "已加入收藏：\(games[index].title)" : "已取消收藏：\(games[index].title)"
    }

    // MARK: - Navigation & focus activation

    func openOverlay(_ next: ShellOverlay?) {
        overlay = next
        if next != nil { pressedVirtualControls.removeAll() }
        syncArbitratorContext()
    }

    func syncArbitratorContext() {
        if sessionMachine.state.phase == .running || sessionMachine.state.phase == .launching || sessionMachine.state.phase == .savingExit {
            arbitrator.context = overlay == nil ? .inGame(overlayOpen: false) : (overlay == .inGame ? .inGame(overlayOpen: true) : .overlay)
        } else if overlay != nil {
            arbitrator.context = .overlay
        } else {
            arbitrator.context = .shell(selectedTab)
        }
        rebuildCandidates()
    }

    func selectTab(_ tab: TopTab) {
        selectedTab = tab
        path = []
        resetFocusForNewScreen()
        syncArbitratorContext()
    }

    private func switchTab(by offset: Int) {
        guard overlay == nil else { return }
        let all = TopTab.allCases
        let current = all.firstIndex(of: selectedTab) ?? 0
        let next = (current + offset + all.count) % all.count
        selectTab(all[next])
    }

    func goBack() {
        if isSearching { isSearching = false; return }
        if overlay != nil { overlay = nil; syncArbitratorContext(); return }
        if !path.isEmpty {
            path.removeLast()
            resetFocusForNewScreen()
            syncArbitratorContext()
            return
        }
    }

    func openGame(_ game: GameItem) {
        path.append(.gameDetail(appID: game.appID))
        resetFocusForNewScreen()
        syncArbitratorContext()
    }

    private func activateFocused() {
        guard let id = focusEngine.currentID else { return }
        if id.hasPrefix("tab:") {
            let raw = String(id.dropFirst(4))
            if let tab = TopTab(rawValue: raw) { selectTab(tab) }
            return
        }
        if id.hasPrefix("game:") {
            let raw = String(id.dropFirst(5))
            // Cards may carry a view suffix (e.g. "413150@recent"); the app id
            // is always the leading digits.
            let digits = raw.prefix { $0.isNumber }
            if let appID = Int(String(digits)), let game = games.first(where: { $0.appID == appID }) {
                openGame(game)
            }
            return
        }
        if id.hasPrefix("action:") {
            runAction(String(id.dropFirst(7)))
            return
        }
    }

    func runAction(_ action: String) {
        switch action {
        case "closeOverlay":
            overlay = nil
            syncArbitratorContext()
        case "openSteamMenu":
            openOverlay(.steamMenu)
        case "openQuickAccess":
            openOverlay(.quickAccess)
        case "openPowerMenuKey":
            openOverlay(.power)
        case "saveAndExit":
            overlay = .inGame
            sendSession(.saveAndExitRequested)
        case "exitToShell":
            sendSession(.saveAndExitRequested)
        case "relaunchRuntime":
            banner = "运行时已请求重载（集成构建将重启进程清理 Wine 状态）"
            overlay = nil
            resetFocusForNewScreen(showRing: false)
            syncArbitratorContext()
        case "steamTabHome":
            openOverlay(nil); selectTab(.home)
        case "steamTabLibrary":
            openOverlay(nil); selectTab(.library)
        case "steamTabDownloads":
            openOverlay(nil); selectTab(.downloads)
        case "steamTabSettings":
            openOverlay(nil); selectTab(.settings)
        case "dismissBanner":
            banner = nil
        case "toggleHUD":
            togglePerformanceHUD()
        case "finishOnboarding":
            finishOnboarding()
        case "resetOnboarding":
            isOnboarded = false
            UserDefaults.standard.set(false, forKey: "ardeck.onboarded")
            overlay = nil
            syncArbitratorContext()
        case "conflict-local":
            resolveConflict(.useLocal)
        case "conflict-cloud":
            resolveConflict(.useCloud)
        case "conflict-both":
            resolveConflict(.keepBoth)
        default:
            if action.hasPrefix("filter-"), let index = Int(String(action.dropFirst(7))) {
                NotificationCenter.default.post(name: .ardeckLibraryFilter, object: index)
            } else if action.hasPrefix("play:"), let appID = Int(String(action.dropFirst(5))),
               let game = games.first(where: { $0.appID == appID }) {
                startGame(game)
            } else if action.hasPrefix("cycleFps:"), let appID = Int(String(action.dropFirst(9))) {
                let caps = [30, 45, 60, 120]
                updateProfile(for: appID) { profile in
                    let nextIndex = ((caps.firstIndex(of: profile.fpsCap) ?? 0) + 1) % caps.count
                    profile.fpsCap = caps[nextIndex]
                }
            } else if action.hasPrefix("cycleBackend:"), let appID = Int(String(action.dropFirst(13))) {
                let backends = GraphicsBackend.allCases
                updateProfile(for: appID) { profile in
                    let idx = backends.firstIndex(of: profile.graphicsBackend) ?? 0
                    profile.graphicsBackend = backends[(idx + 1) % backends.count]
                }
            }
        }
    }

    // MARK: - Session orchestration

    func startGame(_ game: GameItem) {
        if let index = games.firstIndex(where: { $0.appID == game.appID }) {
            games[index].lastPlayed = Date()
        }
        sendSession(.startRequested(game))
    }

    func sendSession(_ event: SessionEvent) {
        let effects = sessionMachine.handle(event)
        syncArbitratorContext()
        if sessionMachine.state.phase == .running { overlay = nil }
        executeSessionEffects(effects)
    }

    private func executeSessionEffects(_ effects: [SessionEffect]) {
        for effect in effects {
            switch effect {
            case .persistPendingQueue:
                try? sessionMachine.state.pendingQueue.save(to: pendingFileURL)
            case .probeEnvironment:
                Task {
                    let snapshot = await environmentProbe.snapshot()
                    sendSession(.environmentChecked(jitAllowed: snapshot.jitAllowed, increasedMemoryLimit: snapshot.increasedMemoryLimit))
                }
            case .pullCloud(let appID):
                Task { [weak self] in
                    guard let self else { return }
                    // 1. Crash recovery: finish uploading anything left in the
                    //    pending queue for this app before touching remote state.
                    let pending = self.sessionMachine.state.pendingQueue.record(for: appID)?.paths.sorted() ?? []
                    if !pending.isEmpty {
                        self.sendSession(.pendingSyncFlushed(appID: appID, paths: pending))
                    }
                    // 2. MadeiraBridgeCloudSync: list remote files, build a
                    //    CloudPlan. The standalone demo has no remote, so it
                    //    always resolves without conflicts.
                    self.sendSession(.cloudPullCompleted(hasConflict: false))
                }
            case .launchRuntime(let game):
                Task { [weak self] in
                    guard let self else { return }
                    do {
                        let profile = self.launchProfiles[game.appID] ?? GameLaunchProfile()
                        try await self.runtimeHost.launch(appID: game.appID, profile: profile)
                        self.sendSession(.runtimeReady)
                    } catch {
                        self.sendSession(.launchFailed(reason: error.localizedDescription))
                    }
                }
            case .requestGracefulExit(let timeout):
                Task { [weak self] in
                    guard let self, let appID = self.sessionMachine.state.activeGame?.appID else { return }
                    let result = await self.runtimeHost.requestGracefulExit(timeoutSeconds: timeout)
                    self.sendSession(.runtimeExited(changedPaths: result.changedPaths, cleanly: result.cleanly))
                    _ = appID
                }
            case .collectChangedFilesAndUpload(let appID):
                Task { [weak self] in
                    guard let self else { return }
                    // MadeiraBridgeCloudSync.upload(changedApp: appID) (M0 hook)
                    self.sendSession(.cloudSyncCompleted(uploadedPaths: Array(self.sessionMachine.state.pendingQueue.record(for: appID)?.paths ?? [])))
                }
            case .applyConflictResolution:
                break // MadeiraBridgeCloudSync hook
            case .relaunchApp:
                Task { [weak self] in
                    guard let self else { return }
                    // Integrated build exits the process so the launcher re-enters a clean Wine state.
                    // Standalone shell returns to .idle in place so previews never exit.
                    self.sendSession(.relaunchFinished)
                }
            case .showCloudConflict:
                overlay = .cloudConflict
                syncArbitratorContext()
            case .showError(let message):
                banner = message
                syncArbitratorContext()
            case .openShell:
                overlay = nil
                path.removeAll()
                resetFocusForNewScreen(showRing: false)
                syncArbitratorContext()
            }
        }
    }

    func resolveConflict(_ choice: ConflictResolutionChoice) {
        overlay = nil
        sendSession(.conflictResolved(choice))
    }

    func game(for appID: Int) -> GameItem? {
        games.first { $0.appID == appID }
    }

    func profile(for appID: Int) -> GameLaunchProfile {
        launchProfiles[appID] ?? GameLaunchProfile()
    }

    func updateProfile(for appID: Int, _ update: (inout GameLaunchProfile) -> Void) {
        var p = profile(for: appID)
        update(&p)
        launchProfiles[appID] = p
        savePreferences()
    }
}

extension Notification.Name {
    static let ardeckLibraryFilter = Notification.Name("ARdeckLibraryFilter")
}
