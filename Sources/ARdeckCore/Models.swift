// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

public enum CompatibilityTier: String, Codable, CaseIterable, Sendable {
    case verified
    case playableWithIssues
    case broken
    case unverified

    public var displayName: String {
        switch self {
        case .verified: "已适配"
        case .playableWithIssues: "可玩（有瑕疵）"
        case .broken: "不可玩"
        case .unverified: "未验证"
        }
    }

    public var sortOrder: Int {
        switch self {
        case .verified: 0
        case .playableWithIssues: 1
        case .unverified: 2
        case .broken: 3
        }
    }

    /// Maps upstream compatibility strings (e.g. Playport's games.json labels).
    public init(label: String?) {
        switch label?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "works", "verified", "已适配": self = .verified
        case "playable with issues", "playable", "可玩（有瑕疵）": self = .playableWithIssues
        case "broken", "不可玩": self = .broken
        default: self = .unverified
        }
    }
}

public enum CloudSyncState: Equatable, Codable, Sendable {
    case unknown
    case synced
    case pendingUpload
    case syncing
    case conflict
    case failed(String)

    public var badgeText: String {
        switch self {
        case .unknown: "云状态未知"
        case .synced: "已同步"
        case .pendingUpload: "待上传"
        case .syncing: "同步中…"
        case .conflict: "存在冲突"
        case .failed(let reason): "同步失败：\(reason)"
        }
    }
}

public struct GameItem: Identifiable, Codable, Equatable, Sendable {
    public var id: Int { appID }
    public let appID: Int
    public var title: String
    public var coverURL: URL?
    public var heroURL: URL?
    public var isInstalled: Bool
    public var isDownloading: Bool
    public var downloadProgress: Double
    public var playtimeMinutes: Int
    public var compatibility: CompatibilityTier
    public var cloudState: CloudSyncState
    public var lastPlayed: Date?
    public var isFavorite: Bool

    public init(
        appID: Int,
        title: String,
        coverURL: URL? = nil,
        heroURL: URL? = nil,
        isInstalled: Bool = false,
        isDownloading: Bool = false,
        downloadProgress: Double = 0,
        playtimeMinutes: Int = 0,
        compatibility: CompatibilityTier = .unverified,
        cloudState: CloudSyncState = .unknown,
        lastPlayed: Date? = nil,
        isFavorite: Bool = false
    ) {
        self.appID = appID
        self.title = title
        self.coverURL = coverURL
        self.heroURL = heroURL
        self.isInstalled = isInstalled
        self.isDownloading = isDownloading
        self.downloadProgress = downloadProgress
        self.playtimeMinutes = playtimeMinutes
        self.compatibility = compatibility
        self.cloudState = cloudState
        self.lastPlayed = lastPlayed
        self.isFavorite = isFavorite
    }

    public static func steamCoverURL(appID: Int) -> URL {
        URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/library_600x900.jpg")!
    }

    public static func steamHeroURL(appID: Int) -> URL {
        URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/library_hero.jpg")!
    }
}

public enum TopTab: String, CaseIterable, Codable, Sendable {
    case home
    case library
    case downloads
    case settings

    public var title: String {
        switch self {
        case .home: "主页"
        case .library: "库"
        case .downloads: "下载"
        case .settings: "设置"
        }
    }
}

public enum ControllerKind: String, Codable, Sendable {
    case xbox
    case playstation
    case nintendo
    case mfi

    public static func infer(vendorName: String?) -> ControllerKind {
        let name = (vendorName ?? "").lowercased()
        if name.contains("xbox") { return .xbox }
        if name.contains("dualsense") || name.contains("dualshock") || name.contains("playstation") || name.contains("wireless controller") { return .playstation }
        if name.contains("nintendo") || name.contains("pro controller") || name.contains("joy-con") { return .nintendo }
        return .mfi
    }

    public var familyLabel: String {
        switch self {
        case .xbox: "Xbox"
        case .playstation: "PlayStation"
        case .nintendo: "Nintendo"
        case .mfi: "MFi"
        }
    }

    /// Physical button labels shown to the user. On Nintendo layout A/B and X/Y
    /// physical positions are swapped relative to Xbox, so prompts show physical glyphs.
    public func glyph(for button: ShellButton) -> String {
        switch (self, button) {
        case (_, .a): self == .playstation ? "✕" : "A"
        case (_, .b): self == .playstation ? "○" : "B"
        case (.playstation, .x): "□"
        case (.playstation, .y): "△"
        case (_, .x): "X"
        case (_, .y): "Y"
        case (_, .lb): self == .playstation ? "L1" : "LB"
        case (_, .rb): self == .playstation ? "R1" : "RB"
        case (_, .lt): self == .playstation ? "L2" : "LT"
        case (_, .rt): self == .playstation ? "R2" : "RT"
        case (_, .guide): "Guide"
        case (_, .guideLong): "长按 Guide"
        case (_, .guideDouble): "双击 Guide"
        case (_, .start): "Start"
        case (_, .up): "↑"
        case (_, .down): "↓"
        case (_, .left): "←"
        case (_, .right): "→"
        }
    }

    /// Semantic label for the confirm action in hints ("A 确认" or PlayStation "✕ 确认").
    public var confirmGlyph: String { glyph(for: .a) }
    public var backGlyph: String { glyph(for: .b) }
}
