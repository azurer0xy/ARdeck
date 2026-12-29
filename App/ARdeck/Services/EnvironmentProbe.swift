// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
// SecTask entitlement lookup pattern adapted from Madeira (EntitlementChecker.swift),
// GPL-3.0-or-later with Madeira Converter Exception (see LICENSE-EXCEPTION.md).
import Foundation
import ARdeckCore
import UIKit
import Darwin

private typealias SecTaskRef = OpaquePointer

@_silgen_name("SecTaskCopyValueForEntitlement")
private func ardeck_SecTaskCopyValueForEntitlement(
    _ task: SecTaskRef,
    _ entitlement: NSString,
    _ error: NSErrorPointer
) -> Unmanaged<CFTypeRef>?

@_silgen_name("SecTaskCreateFromSelf")
private func ardeck_SecTaskCreateFromSelf(
    _ allocator: CFAllocator?
) -> SecTaskRef?

private func readEntitlement(_ name: String) -> Bool {
    guard let task = ardeck_SecTaskCreateFromSelf(nil) else { return false }
    defer { Unmanaged<CFTypeRef>.fromOpaque(UnsafeRawPointer(task)).release() }
    guard let value = ardeck_SecTaskCopyValueForEntitlement(task, name as NSString, nil)?.takeRetainedValue() else {
        return false
    }
    return (value as? NSNumber)?.boolValue ?? false
}

/// Checks kernel flag P_TRACED, which StikDebug / debugger attachment sets (the
/// condition under which JIT mappings are allowed to execute).
private func isDebuggerTraced() -> Bool {
    var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    let result = sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0)
    guard result == 0 else { return false }
    // P_TRACED (0x0002), <sys/proc.h>; macro not exported in all iOS Swift SDK overlays.
    return (info.kp_proc.p_flag & 0x0002) != 0
}

struct IOSEnvironmentProbe: EnvironmentProbing {
    func snapshot() async -> EnvironmentSnapshot {
        let allowJIT = readEntitlement("com.apple.security.cs.allow-jit")
        let traced = isDebuggerTraced()
        let memoryLimit = readEntitlement("com.apple.developer.kernel.increased-memory-limit")
        let thermalLabel: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermalLabel = "nominal"
        case .fair: thermalLabel = "fair"
        case .serious: thermalLabel = "serious"
        case .critical: thermalLabel = "critical"
        @unknown default: thermalLabel = "unknown"
        }
        let freeSpace: UInt64
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let number = attrs[.systemFreeSize] as? NSNumber {
            freeSpace = number.uint64Value
        } else {
            freeSpace = 0
        }
        return EnvironmentSnapshot(
            jitAllowed: allowJIT || traced,
            increasedMemoryLimit: memoryLimit,
            debuggerAttached: traced,
            thermalStateLabel: thermalLabel,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            freeStorageBytes: freeSpace
        )
    }
}
