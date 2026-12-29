// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
// Loopback probing logic rewritten from Madeira (JITNetwork.swift, LoopbackProbe),
// GPL-3.0-or-later with Madeira Converter Exception (see LICENSE-EXCEPTION.md).
import Darwin
import Network
import SwiftUI
import UIKit

// JIT 回环连接自检：启用 JIT 时，调试服务（本机 lockdownd 10.7.0.1:62078）只能通过一条
// 指向 10.7.0.1 的本地 VPN 隧道到达（LocalDevVPN，或 SideStore 导出到 WireGuard 的隧道）。
// 蜂窝网络下该回环不可用。三项按顺序检测，前一项失败时后一项显示为"跳过"。
// 探测不发送任何业务数据：路由用未发送的 UDP connect 询问内核，回环只做一次 TCP 连接（≤0.4 s）。

enum LoopbackProbe {
    static let address = "10.7.0.1"
    static let port: UInt16 = 62078

    struct Route {
        let interface: String
        let address: String
        var isVPN: Bool { ["utun", "ipsec", "ppp"].contains { interface.hasPrefix($0) } }
        /// LocalDevVPN / SideStore-WireGuard 的隧道：VPN 接口且本地址在 10.7.0.0/16。
        var isLoopbackTunnel: Bool { isVPN && address.hasPrefix("10.7.") }
    }

    struct Result {
        let reachable: Bool
        let milliseconds: Double
        let detail: String
    }

    private static func target(port: UInt16 = LoopbackProbe.port) -> sockaddr_in? {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        return inet_pton(AF_INET, address, &addr.sin_addr) == 1 ? addr : nil
    }

    private static func connect(_ fd: Int32, _ addr: inout sockaddr_in) -> Int32 {
        withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    /// 流量到 10.7.0.1 将从哪个接口出去；无路由时为 nil。
    static func route() -> Route? {
        guard var addr = target() else { return nil }
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard connect(fd, &addr) == 0 else { return nil }
        var local = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let got = withUnsafeMutablePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        guard got == 0 else { return nil }
        var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        var sin = local.sin_addr
        inet_ntop(AF_INET, &sin, &text, socklen_t(INET_ADDRSTRLEN))
        return Route(interface: interfaceName(holding: local.sin_addr.s_addr) ?? "?",
                     address: String(cString: text))
    }

    private static func interfaceName(holding ip: in_addr_t) -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            if let sa = entry.pointee.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET),
               sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1, { $0.pointee.sin_addr.s_addr }) == ip {
                return String(cString: entry.pointee.ifa_name)
            }
            cursor = entry.pointee.ifa_next
        }
        return nil
    }

    /// 通过隧道 TCP 连接 10.7.0.1:62078，最多阻塞 `timeout` 秒。
    static func check(timeout: TimeInterval = 0.4) -> Result {
        let start = CFAbsoluteTimeGetCurrent()
        func done(_ ok: Bool, _ detail: String) -> Result {
            Result(reachable: ok, milliseconds: (CFAbsoluteTimeGetCurrent() - start) * 1000, detail: detail)
        }
        guard let route = route() else { return done(false, "无路由") }
        if !route.isLoopbackTunnel { return done(false, "经由 \(route.interface)，不是回环隧道") }
        guard var addr = target() else { return done(false, "地址无效") }
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return done(false, "socket: \(String(cString: strerror(errno)))") }
        defer { close(fd) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)
        if connect(fd, &addr) != 0 {
            guard errno == EINPROGRESS else { return done(false, String(cString: strerror(errno))) }
            var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            let ready = poll(&pfd, 1, Int32(max(1, (start + timeout - CFAbsoluteTimeGetCurrent()) * 1000)))
            guard ready > 0 else {
                return done(false, ready == 0 ? "超时（经由 \(route.interface)）" : String(cString: strerror(errno)))
            }
            var err: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
            guard err == 0 else { return done(false, "\(String(cString: strerror(err)))（经由 \(route.interface)）") }
        }
        return done(true, "经由 \(route.interface) \(route.address) 已应答")
    }
}

@MainActor final class LoopbackStatusModel: ObservableObject {
    static let shared = LoopbackStatusModel()

    enum Item: String, CaseIterable, Identifiable {
        case wifi, tunnel, loopback
        var id: String { rawValue }
        var title: String {
            switch self {
            case .wifi: return "Wi-Fi"
            case .tunnel: return "回环隧道"
            case .loopback: return "本机回环 10.7.0.1"
            }
        }
    }

    enum State: Equatable {
        case idle, checking
        case ok(String)
        case skipped(String)
        case failed(String)

        var detail: String? {
            switch self {
            case .idle, .checking: return nil
            case .ok(let d), .skipped(let d), .failed(let d): return d
            }
        }
    }

    /// 回环由哪个 App 提供：LocalDevVPN（已安装时）或 SideStore 导出的 WireGuard 隧道。
    enum Backend: String, CaseIterable, Identifiable {
        case localDevVPN, sideStoreWireGuard
        var id: String { rawValue }
        var title: String { self == .localDevVPN ? "LocalDevVPN" : "SideStore + WireGuard" }
    }

    /// 回环由哪个 App 提供；LocalDevVPN 已安装时优先。
    @Published var backend: Backend
    @Published private(set) var states: [Item: State] = [:]
    @Published private(set) var cellularOnly = false

    private let monitor = NWPathMonitor()
    private var started = false
    private var task: Task<Void, Never>?

    private init() {
        backend = UIApplication.shared.canOpenURL(URL(string: "localdevvpn://")!) ? .localDevVPN : .sideStoreWireGuard
    }

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let cellular = path.status == .satisfied && path.usesInterfaceType(.cellular) && !path.usesInterfaceType(.wifi)
            Task { @MainActor in self?.cellularOnly = cellular }
        }
        monitor.start(queue: DispatchQueue(label: "dev.ardeck.loopback-status", qos: .utility))
    }

    var ready: Bool {
        Item.allCases.allSatisfy { if case .ok = states[$0] ?? .idle { return true }; return false }
    }

    func refresh() {
        task?.cancel()
        task = Task { @MainActor in
            for item in Item.allCases { states[item] = .checking }

            let path = monitor.currentPath
            let cellular = cellularOnly || (path.status == .satisfied && path.usesInterfaceType(.cellular) && !path.usesInterfaceType(.wifi))
            if cellular {
                states[.wifi] = .failed("正在使用蜂窝网络。回环只能在 Wi-Fi 下工作。")
            } else if path.status != .satisfied {
                states[.wifi] = .ok("无网络连接也可以（WireGuard 在飞行模式下会自动关闭）")
            } else {
                states[.wifi] = .ok(path.usesInterfaceType(.wifi) ? "已连接 Wi-Fi" : "未使用蜂窝数据")
            }
            guard case .ok = states[.wifi] else {
                states[.tunnel] = .skipped("Wi-Fi 就绪后检测")
                states[.loopback] = .skipped("Wi-Fi 就绪后检测")
                return
            }
            guard !Task.isCancelled else { return }

            let route = await Task.detached(priority: .userInitiated) { LoopbackProbe.route() }.value
            guard !Task.isCancelled else { return }
            if let route {
                if !route.isVPN {
                    states[.tunnel] = .failed("10.7.0.1 经由 \(route.interface) 出去，没有经过隧道。请连接回环隧道。")
                } else if !route.isLoopbackTunnel {
                    states[.tunnel] = .failed("开启了其他 VPN（\(route.interface) \(route.address)）。iOS 同一时间只允许一个 VPN，请先关闭它。")
                } else {
                    states[.tunnel] = .ok("已通过 \(route.interface)（\(route.address)）")
                }
            } else {
                states[.tunnel] = .failed("没有到 10.7.0.1 的路由。请连接回环隧道。")
            }
            guard case .ok = states[.tunnel] else {
                states[.loopback] = .skipped("隧道就绪后检测")
                return
            }
            guard !Task.isCancelled else { return }

            let probe = await Task.detached(priority: .userInitiated) { LoopbackProbe.check(timeout: 0.4) }.value
            guard !Task.isCancelled else { return }
            if probe.reachable {
                states[.loopback] = .ok(String(format: "本机已应答（%.0f ms）", probe.milliseconds))
            } else {
                states[.loopback] = .failed("隧道已连接，但本机没有应答（\(probe.detail)）。隧道另一端的 App 需要在运行。")
            }
        }
    }

    // MARK: 修复

    func steps(for item: Item) -> [String] {
        switch item {
        case .wifi:
            return ["打开设置，连接一个 Wi-Fi 网络。",
                    "启用 JIT 期间保持 Wi-Fi 开启。蜂窝网络会打断隧道与本机之间的路径。"]
        case .tunnel:
            return backend == .sideStoreWireGuard
                ? ["在 SideStore 中打开 设置 → User Customizations，开启 EMProxy (WireGuard) Server，提示时点 Restart Now（一次性）。",
                   "同一页面点 Export WireGuard Config 分享到 WireGuard，并允许 VPN 配置（一次性）。",
                   "在 WireGuard 中开启「SideStore」隧道。若开启了其他 VPN，请先关闭：iOS 同一时间只允许一个 VPN。"]
                : ["打开 LocalDevVPN 并连接。若开启了其他 VPN，请先关闭：iOS 同一时间只允许一个 VPN。"]
        case .loopback:
            return backend == .sideStoreWireGuard
                ? ["让 SideStore 保持在后台，不要划掉：WireGuard 的隧道由它应答。",
                   "在 SideStore 中打开 设置 → Developer Options，点 Start EMProxy。",
                   "在 WireGuard 中把「SideStore」隧道关闭再打开。"]
                : ["把 LocalDevVPN 关闭再打开。",
                   "回到这里点「重新检测」。"]
        }
    }

    func openApp(for item: Item) {
        if item == .wifi {
            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
        } else if backend == .localDevVPN {
            UIApplication.shared.open(URL(string: "localdevvpn://enable?scheme=ardeck")!)
        } else if UIApplication.shared.canOpenURL(URL(string: "sidestore://")!) {
            UIApplication.shared.open(URL(string: "sidestore://")!)
        }
    }

    var canOpenApp: Bool {
        backend == .localDevVPN || UIApplication.shared.canOpenURL(URL(string: "sidestore://")!)
    }
}

/// 三行状态；失败行带「修复」按钮，未全部通过时显示「重新检测」。
struct LoopbackStatusRows: View {
    @ObservedObject private var model = LoopbackStatusModel.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var fix: LoopbackStatusModel.Item?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(LoopbackStatusModel.Item.allCases) { item in row(item) }
            if !model.ready {
                ARdeckPlainButton(title: "重新检测", symbol: "arrow.clockwise") { model.refresh() }
            }
        }
        .onAppear {
            model.start()
            model.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refresh() }   // 从设置 / WireGuard / LocalDevVPN 回来
        }
        .sheet(item: $fix) { LoopbackFixSheet(item: $0) }
    }

    private func icon(_ state: LoopbackStatusModel.State) -> some View {
        let symbol: String, color: Color
        switch state {
        case .ok: (symbol, color) = ("checkmark.circle.fill", ShellTheme.green)
        case .failed: (symbol, color) = ("exclamationmark.circle.fill", ShellTheme.danger)
        case .skipped: (symbol, color) = ("minus.circle", ShellTheme.textSecondary)
        case .idle, .checking: (symbol, color) = ("circle.dotted", ShellTheme.textSecondary)
        }
        return Image(systemName: symbol).foregroundStyle(color).frame(width: 22)
    }

    @ViewBuilder
    private func row(_ item: LoopbackStatusModel.Item) -> some View {
        let state = model.states[item] ?? .idle
        HStack(alignment: .top, spacing: 12) {
            icon(state)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.bold()).foregroundStyle(.white)
                if let detail = state.detail {
                    Text(detail).font(.caption).foregroundStyle(ShellTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            switch state {
            case .checking: ProgressView()
            case .failed:
                Button("修复") { fix = item }
                    .font(.subheadline.bold())
                    .foregroundStyle(ShellTheme.accent)
                    .buttonStyle(.plain)
            default: EmptyView()
            }
        }
        .frame(minHeight: 36)
    }
}

/// 引导页环境卡片里的紧凑版本。
struct LoopbackStatusCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("JIT 回环连接（启用 JIT 时需要）").font(.subheadline.bold()).foregroundStyle(.white)
            LoopbackStatusRows()
            Text("JIT 开启后隧道即可关闭；Madeira 重启后需要重新启用 JIT。")
                .font(.caption).foregroundStyle(ShellTheme.textSecondary)
        }
        .padding(.top, 6)
    }
}

struct LoopbackFixSheet: View {
    let item: LoopbackStatusModel.Item
    @ObservedObject private var model = LoopbackStatusModel.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("回环由谁提供", selection: $model.backend) {
                        ForEach(LoopbackStatusModel.Backend.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.backend) { _, _ in dismiss() }
                    if let detail = model.states[item]?.detail {
                        Text(detail).font(.subheadline).foregroundStyle(ShellTheme.amber)
                    }
                    ForEach(Array(model.steps(for: item).enumerated()), id: \.offset) { index, step in
                        Text("\(index + 1). \(step)")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if model.canOpenApp || item == .wifi {
                        ARdeckPlainButton(title: item == .wifi ? "打开设置"
                                          : (model.backend == .localDevVPN ? "打开 LocalDevVPN" : "打开 SideStore"),
                                          symbol: "arrow.up.forward.app") {
                            dismiss()
                            model.openApp(for: item)
                        }
                    }
                    ARdeckPlainButton(title: "重新检测", symbol: "arrow.clockwise", prominent: true) {
                        dismiss()
                        model.refresh()
                    }
                }
                .padding(20)
            }
            .background(ShellTheme.background)
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

/// 与设置页其他按钮同款的触摸按钮。
struct ARdeckPlainButton: View {
    let title: String
    var symbol: String = ""
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if !symbol.isEmpty { Image(systemName: symbol) }
                Text(title).font(.subheadline.bold())
            }
            .foregroundStyle(prominent ? .black : .white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 10).fill(prominent ? ShellTheme.accent : Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
    }
}
