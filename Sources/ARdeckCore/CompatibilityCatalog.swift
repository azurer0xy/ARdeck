// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

public struct CompatibilityCatalog: Equatable, Sendable {
    public private(set) var tiersByAppID: [Int: CompatibilityTier]
    public var sourceName: String

    public init(tiersByAppID: [Int: CompatibilityTier] = [:], sourceName: String = "built-in") {
        self.tiersByAppID = tiersByAppID
        self.sourceName = sourceName
    }

    public func tier(for appID: Int) -> CompatibilityTier {
        tiersByAppID[appID] ?? .unverified
    }

    /// Tolerant decoder for Playport's site/compatibility/games.json, which may be a
    /// top-level array or a { "games": [...] } object, and may carry status under
    /// several key names. Unknown entries default to .unverified.
    public static func decode(jsonData data: Data, sourceName: String = "Playport") throws -> CompatibilityCatalog {
        let root = try JSONSerialization.jsonObject(with: data)
        let entries: [[String: Any]]
        if let array = root as? [[String: Any]] {
            entries = array
        } else if let object = root as? [String: Any] {
            if let games = object["games"] as? [[String: Any]] { entries = games }
            else if let results = object["results"] as? [[String: Any]] { entries = results }
            else { entries = [] }
        } else {
            entries = []
        }

        var map: [Int: CompatibilityTier] = [:]
        for entry in entries {
            let appID = firstInt(in: entry, keys: ["steam_appid", "appid", "appId", "app_id", "steamAppID", "id"])
            guard let appID else { continue }
            var label = firstString(in: entry, keys: ["status", "rating", "compatibility", "label", "tier"])
            if let nested = entry["status"] as? [String: Any] {
                label = firstString(in: nested, keys: ["label", "name", "value"]) ?? label
            }
            map[appID] = CompatibilityTier(label: label)
        }
        return CompatibilityCatalog(tiersByAppID: map, sourceName: sourceName)
    }

    private static func firstInt(in dict: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let value = dict[key] as? Int { return value }
            if let value = dict[key] as? String, let int = Int(value) { return int }
        }
        return nil
    }

    private static func firstString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String { return value }
        }
        return nil
    }
}
