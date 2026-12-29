// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import XCTest
@testable import ARdeckCore

final class DownloadQueueTests: XCTestCase {
    func testEnqueueAndDuplicate() {
        var queue = DownloadQueue()
        XCTAssertTrue(queue.enqueue(appID: 730, title: "Counter-Strike 2"))
        XCTAssertFalse(queue.enqueue(appID: 730, title: "Counter-Strike 2"))
        XCTAssertEqual(queue.entries.count, 1)
        XCTAssertEqual(queue.entry(for: 730)?.phase, .queued)
        XCTAssertEqual(queue.activeCount, 1)
    }

    func testStartProgressAndComplete() {
        var queue = DownloadQueue()
        queue.enqueue(appID: 550, title: "Left 4 Dead 2")
        XCTAssertEqual(queue.start(appID: 550), 0)
        XCTAssertEqual(queue.entry(for: 550)?.phase, .downloading)

        XCTAssertEqual(queue.updateProgress(appID: 550, receivedBytes: 100, totalBytes: 400), 0.25)
        // Progress is monotonic and clamped to total.
        XCTAssertEqual(queue.updateProgress(appID: 550, receivedBytes: 50, totalBytes: 400), 0.25)
        XCTAssertEqual(queue.updateProgress(appID: 550, receivedBytes: 999, totalBytes: 400), 1.0)
        XCTAssertEqual(queue.entry(for: 550)?.receivedBytes, 400)
        XCTAssertEqual(queue.entry(for: 550)?.bytesSummary, "400 B / 400 B")

        XCTAssertTrue(queue.beginInstalling(appID: 550))
        XCTAssertEqual(queue.entry(for: 550)?.phase, .installing)
        XCTAssertTrue(queue.complete(appID: 550))
        XCTAssertEqual(queue.entry(for: 550)?.phase, .completed)
        XCTAssertEqual(queue.entry(for: 550)?.progress, 1.0)
        XCTAssertEqual(queue.activeCount, 0)
        XCTAssertTrue(queue.entry(for: 550)!.phase.isTerminal)
    }

    func testProgressIsIgnoredForWrongPhase() {
        var queue = DownloadQueue()
        queue.enqueue(appID: 730, title: "CS2")
        XCTAssertNil(queue.updateProgress(appID: 730, receivedBytes: 10, totalBytes: 20), "queued entry ignores bytes")
        XCTAssertNil(queue.updateProgress(appID: 999, receivedBytes: 10, totalBytes: 20), "unknown app ignored")
        XCTAssertFalse(queue.complete(appID: 730), "queued entry cannot complete")
    }

    func testPauseAndResumeKeepsBytes() {
        var queue = DownloadQueue()
        queue.enqueue(appID: 730, title: "CS2")
        queue.start(appID: 730)
        queue.updateProgress(appID: 730, receivedBytes: 250, totalBytes: 1000)
        XCTAssertTrue(queue.pause(appID: 730))
        XCTAssertEqual(queue.entry(for: 730)?.phase, .paused)
        XCTAssertNil(queue.updateProgress(appID: 730, receivedBytes: 300, totalBytes: 1000), "paused entry ignores bytes")

        XCTAssertEqual(queue.start(appID: 730), 250, "resume continues from stored offset")
        XCTAssertEqual(queue.entry(for: 730)?.phase, .downloading)
        XCTAssertEqual(queue.entry(for: 730)?.receivedBytes, 250)
        XCTAssertFalse(queue.pause(appID: 730) == false, "downloading entry can pause again")
    }

    func testFailAndRetryResetsBytes() {
        var queue = DownloadQueue()
        queue.enqueue(appID: 730, title: "CS2")
        queue.start(appID: 730)
        queue.updateProgress(appID: 730, receivedBytes: 100, totalBytes: 1000)
        XCTAssertTrue(queue.fail(appID: 730, reason: "连接中断"))
        XCTAssertEqual(queue.entry(for: 730)?.phase, .failed("连接中断"))
        XCTAssertEqual(queue.activeCount, 0)
        XCTAssertFalse(queue.entry(for: 730)!.phase.marksGameDownloading)

        XCTAssertEqual(queue.start(appID: 730), 0, "retry restarts from zero")
        XCTAssertEqual(queue.entry(for: 730)?.receivedBytes, 0)
    }

    func testWaitingForRuntime() {
        var queue = DownloadQueue()
        queue.enqueue(appID: 500, title: "Left 4 Dead")
        XCTAssertTrue(queue.waitForRuntime(appID: 500))
        XCTAssertEqual(queue.entry(for: 500)?.phase, .waitingForRuntime)
        XCTAssertTrue(queue.entry(for: 500)!.phase.isActive)
        XCTAssertFalse(queue.entry(for: 500)!.phase.marksGameDownloading, "not actively downloading yet")
        XCTAssertNil(queue.start(appID: 500), "waiting tasks need the runtime to resume")

        XCTAssertTrue(queue.waitForRuntime(appID: 500) == false, "already waiting")
    }

    func testCancelAndRemoveCompleted() {
        var queue = DownloadQueue()
        queue.enqueue(appID: 1, title: "A")
        queue.enqueue(appID: 2, title: "B")
        queue.start(appID: 2)
        queue.complete(appID: 2)
        XCTAssertTrue(queue.cancel(appID: 1))
        XCTAssertFalse(queue.cancel(appID: 1))
        XCTAssertEqual(queue.entries.map(\.appID), [2])
        queue.removeCompleted()
        XCTAssertTrue(queue.isEmpty)
    }

    func testProgressMarksAndByteFormatting() {
        var queue = DownloadQueue()
        queue.enqueue(appID: 10, title: "G")
        XCTAssertTrue(DownloadPhase.queued.marksGameDownloading)
        XCTAssertTrue(DownloadPhase.downloading.marksGameDownloading)
        XCTAssertTrue(DownloadPhase.installing.marksGameDownloading)
        XCTAssertFalse(DownloadPhase.paused.marksGameDownloading)
        XCTAssertFalse(DownloadPhase.completed.marksGameDownloading)
        XCTAssertNil(queue.entry(for: 10)?.bytesSummary)
        XCTAssertEqual(queue.entry(for: 10)?.progress, 0)

        XCTAssertEqual(DownloadEntry.format(0), "0 B")
        XCTAssertEqual(DownloadEntry.format(512), "512 B")
        XCTAssertEqual(DownloadEntry.format(1536), "1.5 KB")
        XCTAssertEqual(DownloadEntry.format(5 * 1024 * 1024 * 1024), "5.0 GB")
    }
}
