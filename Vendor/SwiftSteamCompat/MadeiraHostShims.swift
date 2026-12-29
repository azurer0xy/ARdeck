// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

/// Minimal host configuration backing for vendored SwiftSteam.
/// Defaults mirror standalone ARdeck behaviour and can be overridden in UserDefaults.
enum MadeiraConfig {
    private static func defaultsKey(_ key: String) -> String { "ardeck.cfg." + key }

    static func get(_ key: String) -> String? {
        UserDefaults.standard.string(forKey: defaultsKey(key))
    }

    static func set(_ key: String, _ value: String?) {
        if let value {
            UserDefaults.standard.set(value, forKey: defaultsKey(key))
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey(key))
        }
    }

    static func flag(_ name: String, fallback: Bool = true) -> Bool {
        guard let raw = get(name) ?? ProcessInfo.processInfo.environment[name] else { return fallback }
        return !(raw == "0" || raw.lowercased() == "false")
    }
}

/// Log sink for vendored SwiftSteam (Madeira's LogStore replacement).
final class LogStore: @unchecked Sendable {
    static let shared = LogStore()
    func log(_ message: String) {
        print("[SwiftSteam] \(message)")
    }
}
