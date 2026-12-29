// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

/// Lifecycle of one game install task. Depot content itself is fetched by a
/// `DepotDownloading` engine (Madeira's `SteamInstall`/Steam CM session);
/// the standalone shell parks tasks in `.waitingForRuntime`.
public enum DownloadPhase: Equatable, Sendable {
    case queued
    case downloading
    case installing
    case paused
    case waitingForRuntime
    case completed
    case failed(String)

    public var label: String {
        switch self {
        case .queued: "排队中"
        case .downloading: "下载中"
        case .installing: "安装中"
        case .paused: "已暂停"
        case .waitingForRuntime: "等待运行时"
        case .completed: "已完成"
        case .failed(let reason): "失败：\(reason)"
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed: true
        default: false
        }
    }

    /// Whether the task should still show up as an in-progress item.
    public var isActive: Bool {
        switch self {
        case .queued, .downloading, .installing, .paused, .waitingForRuntime: true
        case .completed, .failed: false
        }
    }

    /// Whether the game should carry the "downloading" badge in the library.
    public var marksGameDownloading: Bool {
        switch self {
        case .queued, .downloading, .installing: true
        default: false
        }
    }
}

public struct DownloadEntry: Identifiable, Equatable, Sendable {
    public var id: Int { appID }
    public let appID: Int
    public var title: String
    public var phase: DownloadPhase
    public var receivedBytes: Int64
    public var totalBytes: Int64

    public init(
        appID: Int,
        title: String,
        phase: DownloadPhase = .queued,
        receivedBytes: Int64 = 0,
        totalBytes: Int64 = 0
    ) {
        self.appID = appID
        self.title = title
        self.phase = phase
        self.receivedBytes = receivedBytes
        self.totalBytes = totalBytes
    }

    /// 0...1 progress; 0 while the total size is still unknown.
    public var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(receivedBytes) / Double(totalBytes)))
    }

    /// "1.2 GB / 4.5 GB" style byte summary; nil when total is unknown.
    public var bytesSummary: String? {
        guard totalBytes > 0 else { return nil }
        return "\(Self.format(receivedBytes)) / \(Self.format(totalBytes))"
    }

    public static func format(_ bytes: Int64) -> String {
        let value = Double(max(0, bytes))
        let units = ["B", "KB", "MB", "GB", "TB"]
        var index = 0
        var scaled = value
        while scaled >= 1024, index < units.count - 1 {
            scaled /= 1024
            index += 1
        }
        return index == 0 ? "\(Int(scaled)) \(units[index])" : String(format: "%.1f %@", scaled, units[index])
    }
}

/// Queue of install/download tasks. Pure value type so every transition is
/// unit-tested; `DeckShellModel` owns one instance and a `DepotDownloading`
/// engine reports bytes into it.
public struct DownloadQueue: Equatable, Sendable {
    public private(set) var entries: [DownloadEntry]

    public init(entries: [DownloadEntry] = []) {
        self.entries = entries
    }

    public var activeCount: Int { entries.filter { $0.phase.isActive }.count }
    public var isEmpty: Bool { entries.isEmpty }

    public func entry(for appID: Int) -> DownloadEntry? {
        entries.first { $0.appID == appID }
    }

    /// Registers a game for installation. Returns false when it is already in
    /// the queue (the caller decides whether to prompt / retry).
    @discardableResult
    public mutating func enqueue(appID: Int, title: String, totalBytes: Int64 = 0) -> Bool {
        guard entry(for: appID) == nil else { return false }
        entries.append(DownloadEntry(appID: appID, title: title, totalBytes: max(0, totalBytes)))
        return true
    }

    /// Starts a queued/failed entry, or resumes a paused one. Returns the
    /// resume byte offset, or nil when the transition is not allowed.
    @discardableResult
    public mutating func start(appID: Int) -> Int64? {
        guard let index = index(of: appID) else { return nil }
        switch entries[index].phase {
        case .queued, .failed:
            entries[index].phase = .downloading
            entries[index].receivedBytes = 0
            return 0
        case .paused:
            entries[index].phase = .downloading
            return entries[index].receivedBytes
        default:
            return nil
        }
    }

    /// Keeps a task queued but marks that no depot engine is linked yet.
    @discardableResult
    public mutating func waitForRuntime(appID: Int) -> Bool {
        guard let index = index(of: appID) else { return false }
        switch entries[index].phase {
        case .queued, .paused, .failed:
            entries[index].phase = .waitingForRuntime
            return true
        default:
            return false
        }
    }

    /// Reports transfer progress. Bytes are monotonic and clamped to the
    /// total; ignored unless the entry is actively downloading.
    @discardableResult
    public mutating func updateProgress(appID: Int, receivedBytes: Int64, totalBytes: Int64) -> Double? {
        guard let index = index(of: appID), entries[index].phase == .downloading else { return nil }
        let total = max(entries[index].totalBytes, totalBytes, 0)
        var received = max(entries[index].receivedBytes, receivedBytes, 0)
        if total > 0 { received = min(received, total) }
        entries[index].totalBytes = total
        entries[index].receivedBytes = received
        return entries[index].progress
    }

    /// Transfer finished; the engine is now installing the downloaded content.
    @discardableResult
    public mutating func beginInstalling(appID: Int) -> Bool {
        guard let index = index(of: appID), entries[index].phase == .downloading else { return false }
        entries[index].phase = .installing
        if entries[index].totalBytes > 0 {
            entries[index].receivedBytes = entries[index].totalBytes
        }
        return true
    }

    /// Marks the install as finished.
    @discardableResult
    public mutating func complete(appID: Int) -> Bool {
        guard let index = index(of: appID) else { return false }
        switch entries[index].phase {
        case .downloading, .installing:
            entries[index].phase = .completed
            entries[index].receivedBytes = max(entries[index].receivedBytes, entries[index].totalBytes)
            return true
        default:
            return false
        }
    }

    @discardableResult
    public mutating func pause(appID: Int) -> Bool {
        guard let index = index(of: appID), entries[index].phase == .downloading else { return false }
        entries[index].phase = .paused
        return true
    }

    @discardableResult
    public mutating func fail(appID: Int, reason: String) -> Bool {
        guard let index = index(of: appID) else { return false }
        switch entries[index].phase {
        case .downloading, .installing:
            entries[index].phase = .failed(reason)
            return true
        default:
            return false
        }
    }

    /// Removes an entry (cancel). Returns false when not present.
    @discardableResult
    public mutating func cancel(appID: Int) -> Bool {
        guard let index = index(of: appID) else { return false }
        entries.remove(at: index)
        return true
    }

    public mutating func removeCompleted() {
        entries.removeAll { $0.phase == .completed }
    }

    private func index(of appID: Int) -> Int? {
        entries.firstIndex { $0.appID == appID }
    }
}
