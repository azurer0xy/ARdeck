// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation

/// Single-binary runtime adaptation for iOS 26 and iOS 27.
/// Both OS generations run the same IPA; differences are resolved in-process
/// from the host OS major version rather than shipping separate builds.
enum OSAdaptation {
    enum Generation: String {
        case iOS26 = "iOS 26"
        case iOS27 = "iOS 27"
    }

    static var generation: Generation {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? .iOS27 : .iOS26
    }

    /// iOS 27 enables stricter pointer/focus region defaults; keep explicit focus inset.
    static var focusRingInset: CGFloat {
        generation == .iOS27 ? 3 : 2
    }

    static var statusSummary: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "当前系统：\(v.majorVersion).\(v.minorVersion)（\(generation.rawValue) 适配配置已生效，单包通用）"
    }
}
