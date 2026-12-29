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

    // Session
    @Published private(set) var sessionMachine: SessionMachine
    private let pendingFileURL: URL
    private var environmentProbe: any EnvironmentProbing
    private var libraryProvider: any LibraryProviding
    private var runtimeHost: any RuntimeHosting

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
        candidates = Array(unique.values)
        focusEngine.validate(candidates: candidates)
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
                case .pageUp, .pageDown:
                    break // Screens with long lists hook page scroll here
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
                    break
                case .search:
                    isSearching = true
                }
            case .touchDirect, .routeGamepadToGame, .routeTouchControlToGame, .swallow:
                break // Routed by runtime host in integrated build (Madeira GamepadInput)
            }
        }
    }

    // MARK: - Navigation & focus activation

    func openOverlay(_ next: ShellOverlay?) {
        overlay = next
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
    }

    func selectTab(_ tab: TopTab) {
        selectedTab = tab
        path = []
        focusEngine = FocusEngine()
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
        if !path.isEmpty { path.removeLast(); return }
    }

    func openGame(_ game: GameItem) {
        path.append(.gameDetail(appID: game.appID))
        focusEngine = FocusEngine()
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
            if let appID = Int(raw), let game = games.first(where: { $0.appID == appID }) {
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
            focusEngine = FocusEngine()
            banner = "运行时已请求重载（集成构建将重启进程清理 Wine 状态）"
            overlay = nil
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
            showPerformanceHUD.toggle()
        case "finishOnboarding":
            finishOnboarding()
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
                    // MadeiraBridgeCloudSync: flush pending uploads -> pull remote (M0 hook).
                    _ = appID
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
                        self.sendSession(.environmentChecked(jitAllowed: false, increasedMemoryLimit: false))
                        self.banner = "启动失败：\(error.localizedDescription)"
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
    }
}

extension Notification.Name {
    static let ardeckLibraryFilter = Notification.Name("ARdeckLibraryFilter")
}
