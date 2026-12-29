// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

public struct CloudFileEntry: Equatable, Sendable {
    public var path: String
    public var size: UInt64
    /// Lowercase hex SHA-1, matching Steam Cloud's sha_file model.
    public var sha: String
    /// Unix seconds.
    public var timestamp: UInt64

    public init(path: String, size: UInt64, sha: String, timestamp: UInt64) {
        self.path = path
        self.size = size
        self.sha = sha.lowercased()
        self.timestamp = timestamp
    }
}

public struct CloudPlan: Equatable, Sendable {
    public var uploads: [CloudFileEntry] = []
    public var downloads: [CloudFileEntry] = []
    public var conflicts: [CloudConflictItem] = []

    public var isEmpty: Bool { uploads.isEmpty && downloads.isEmpty && conflicts.isEmpty }
}

public struct CloudConflictItem: Equatable, Sendable {
    public var path: String
    public var local: CloudFileEntry?
    public var remote: CloudFileEntry?
}

public enum CloudPlanner {
    /// Decides transfer actions from local vs remote file manifests and the last-synced
    /// baseline hash map. Files differing on both sides (or divergent with no sync record)
    /// become conflicts instead of being silently overwritten.
    public static func plan(
        local: [String: CloudFileEntry],
        remote: [String: CloudFileEntry],
        lastSyncedSHAs: [String: String]
    ) -> CloudPlan {
        var result = CloudPlan()
        let allPaths = Set(local.keys).union(remote.keys).sorted()
        for path in allPaths {
            let l = local[path]
            let r = remote[path]
            let base = lastSyncedSHAs[path]?.lowercased()
            switch (l, r) {
            case (nil, let remoteOnly?):
                result.downloads.append(remoteOnly)
            case (let localOnly?, nil):
                result.uploads.append(localOnly)
            case (let localFile?, let remoteFile?) where localFile.sha == remoteFile.sha:
                continue
            case (let localFile?, let remoteFile?):
                let localChanged = base == nil || localFile.sha != base
                let remoteChanged = base == nil || remoteFile.sha != base
                if base != nil, localChanged, !remoteChanged {
                    result.uploads.append(localFile)
                } else if base != nil, !localChanged, remoteChanged {
                    result.downloads.append(remoteFile)
                } else {
                    result.conflicts.append(CloudConflictItem(path: path, local: localFile, remote: remoteFile))
                }
            case (nil, nil):
                continue
            }
        }
        result.uploads.sort { $0.path < $1.path }
        result.downloads.sort { $0.path < $1.path }
        result.conflicts.sort { $0.path < $1.path }
        return result
    }
}

public enum ConflictResolutionChoice: String, Codable, Sendable {
    case useLocal
    case useCloud
    case keepBoth
}

public struct PendingSyncRecord: Codable, Equatable, Sendable {
    public var appID: Int
    public var paths: Set<String>
    public var createdAt: Date
    public var attempts: Int
}

/// Crash-safe queue of cloud uploads that must complete before they can be forgotten.
public struct PendingSyncQueue: Codable, Equatable, Sendable {
    public private(set) var records: [Int: PendingSyncRecord]

    public init(records: [Int: PendingSyncRecord] = [:]) {
        self.records = records
    }

    public var isEmpty: Bool { records.isEmpty }

    public func record(for appID: Int) -> PendingSyncRecord? { records[appID] }

    public var pendingAppIDs: [Int] { records.keys.sorted() }

    public mutating func markPending(appID: Int, paths: Set<String>, now: Date = Date()) {
        guard !paths.isEmpty else { return }
        if var existing = records[appID] {
            existing.paths.formUnion(paths)
            records[appID] = existing
        } else {
            records[appID] = PendingSyncRecord(appID: appID, paths: paths, createdAt: now, attempts: 0)
        }
    }

    public mutating func markSynced(appID: Int, paths: Set<String>) {
        guard var existing = records[appID] else { return }
        existing.paths.subtract(paths)
        if existing.paths.isEmpty {
            records.removeValue(forKey: appID)
        } else {
            records[appID] = existing
        }
    }

    public mutating func noteAttempt(appID: Int) {
        guard var existing = records[appID] else { return }
        existing.attempts += 1
        records[appID] = existing
    }

    public static func load(from fileURL: URL) -> PendingSyncQueue {
        guard let data = try? Data(contentsOf: fileURL),
              let queue = try? JSONDecoder().decode(PendingSyncQueue.self, from: data) else {
            return PendingSyncQueue()
        }
        return queue
    }

    public func save(to fileURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: [.atomic])
    }
}
