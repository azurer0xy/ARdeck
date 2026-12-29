// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import XCTest
@testable import ARdeckCore

final class CloudAndSessionTests: XCTestCase {
    func testCloudPlannerDownloadUploadAndConflict() {
        let local = [
            "upload.sav": CloudFileEntry(path: "upload.sav", size: 10, sha: "l1", timestamp: 20),
            "download.sav": CloudFileEntry(path: "download.sav", size: 10, sha: "old", timestamp: 10),
            "conflict.sav": CloudFileEntry(path: "conflict.sav", size: 10, sha: "lc", timestamp: 20),
            "nobase.sav": CloudFileEntry(path: "nobase.sav", size: 10, sha: "lc2", timestamp: 20),
            "same.sav": CloudFileEntry(path: "same.sav", size: 10, sha: "eq", timestamp: 10),
            "newlocal.sav": CloudFileEntry(path: "newlocal.sav", size: 10, sha: "nl", timestamp: 30),
        ]
        let remote = [
            "upload.sav": CloudFileEntry(path: "upload.sav", size: 10, sha: "old", timestamp: 10),
            "download.sav": CloudFileEntry(path: "download.sav", size: 10, sha: "r1", timestamp: 25),
            "conflict.sav": CloudFileEntry(path: "conflict.sav", size: 10, sha: "rc", timestamp: 25),
            "nobase.sav": CloudFileEntry(path: "nobase.sav", size: 10, sha: "rc2", timestamp: 25),
            "same.sav": CloudFileEntry(path: "same.sav", size: 10, sha: "eq", timestamp: 10),
            "newremote.sav": CloudFileEntry(path: "newremote.sav", size: 10, sha: "nr", timestamp: 30),
        ]
        let base = ["upload.sav": "old", "download.sav": "old", "conflict.sav": "old", "same.sav": "eq"]
        let plan = CloudPlanner.plan(local: local, remote: remote, lastSyncedSHAs: base)
        XCTAssertEqual(plan.uploads.map(\.path), ["newlocal.sav", "upload.sav"])
        XCTAssertEqual(plan.downloads.map(\.path), ["download.sav", "newremote.sav"])
        XCTAssertEqual(plan.conflicts.map(\.path), ["conflict.sav", "nobase.sav"])
        XCTAssertFalse(plan.isEmpty)
    }

    func testPendingQueuePersistsAndPartialSyncClears() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ARdeck-tests-\(UUID().uuidString)/pending.json")
        var queue = PendingSyncQueue()
        queue.markPending(appID: 413150, paths: ["save1"], now: Date(timeIntervalSince1970: 1000))
        queue.markPending(appID: 413150, paths: ["save2"], now: Date(timeIntervalSince1970: 2000))
        try queue.save(to: url)

        var loaded = PendingSyncQueue.load(from: url)
        XCTAssertEqual(loaded, queue)
        loaded.markSynced(appID: 413150, paths: ["save1"])
        XCTAssertEqual(loaded.record(for: 413150)?.paths, ["save2"])
        loaded.markSynced(appID: 413150, paths: ["save2"])
        XCTAssertTrue(loaded.isEmpty)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func testSaveAndExitHappyPathAndUploadFailureRetry() {
        let game = GameItem(appID: 413150, title: "Stardew Valley")
        var session = SessionMachine()
        XCTAssertEqual(session.handle(.startRequested(game)), [.probeEnvironment])
        XCTAssertEqual(session.handle(.environmentChecked(jitAllowed: true, increasedMemoryLimit: true)), [.pullCloud(appID: 413150)])
        XCTAssertEqual(session.handle(.cloudPullCompleted(hasConflict: false)), [.launchRuntime(game)])
        XCTAssertEqual(session.handle(.runtimeReady), [])
        XCTAssertEqual(session.state.phase, .running)

        XCTAssertEqual(session.handle(.saveAndExitRequested), [.requestGracefulExit(timeoutSeconds: 8)])
        let exitEffects = session.handle(.runtimeExited(changedPaths: ["saves/a.sav"], cleanly: true))
        XCTAssertEqual(exitEffects, [.persistPendingQueue, .collectChangedFilesAndUpload(appID: 413150)])
        XCTAssertEqual(session.state.pendingQueue.pendingAppIDs, [413150])

        // Simulate network failure -> still pending, attempts incremented, ready for next launch flush
        XCTAssertEqual(session.handle(.cloudSyncFailed(reason: "offline")), [.persistPendingQueue, .relaunchApp])
        XCTAssertEqual(session.state.pendingQueue.record(for: 413150)?.attempts, 1)
        XCTAssertEqual(session.handle(.relaunchFinished), [.openShell])
        XCTAssertEqual(session.state.phase, .idle)
        XCTAssertEqual(session.pendingSyncAppIDs, [413150])
    }

    func testUnexpectedCrashStillProtectsChangedSaves() {
        let game = GameItem(appID: 1145360, title: "Hades")
        var session = SessionMachine()
        _ = session.handle(.startRequested(game))
        _ = session.handle(.environmentChecked(jitAllowed: true, increasedMemoryLimit: true))
        _ = session.handle(.cloudPullCompleted(hasConflict: false))
        _ = session.handle(.runtimeReady)

        let effects = session.handle(.runtimeExited(changedPaths: ["Progress.sav"], cleanly: false))
        XCTAssertEqual(effects, [.persistPendingQueue, .collectChangedFilesAndUpload(appID: 1145360)])
        XCTAssertEqual(session.pendingSyncAppIDs, [1145360])
    }

    func testEnvironmentFailureBlocksLaunchWithReason() {
        let game = GameItem(appID: 1, title: "Demo")
        var session = SessionMachine()
        _ = session.handle(.startRequested(game))
        let effects = session.handle(.environmentChecked(jitAllowed: false, increasedMemoryLimit: true))
        XCTAssertEqual(session.state.phase, .failed("JIT 未启用，请按引导附加调试器后再试"))
        XCTAssertEqual(effects, [.showError("JIT 未启用，请按引导附加调试器后再试")])
    }
}

final class CompatibilityCatalogTests: XCTestCase {
    func testDecodePlayportFormats() throws {
        let json = """
        {
          "games": [
            { "appid": 413150, "status": "Works" },
            { "appId": "1145360", "rating": "Playable with issues" },
            { "steam_appid": 620, "status": { "label": "Broken" } }
          ]
        }
        """.data(using: .utf8)!
        let catalog = try CompatibilityCatalog.decode(jsonData: json)
        XCTAssertEqual(catalog.tier(for: 413150), .verified)
        XCTAssertEqual(catalog.tier(for: 1145360), .playableWithIssues)
        XCTAssertEqual(catalog.tier(for: 620), .broken)
        XCTAssertEqual(catalog.tier(for: 999999), .unverified)
    }

    func testControllerGlyphMapping() {
        XCTAssertEqual(ControllerKind.xbox.glyph(for: .a), "A")
        XCTAssertEqual(ControllerKind.playstation.glyph(for: .a), "✕")
        XCTAssertEqual(ControllerKind.playstation.glyph(for: .b), "○")
        XCTAssertEqual(ControllerKind.infer(vendorName: "DualSense Edge Wireless Controller"), .playstation)
    }
}
