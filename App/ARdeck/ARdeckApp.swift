// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import UIKit

final class ShellAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        .landscape
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return true
    }
}

@main
@MainActor
struct ARdeckApp: App {
    @UIApplicationDelegateAdaptor(ShellAppDelegate.self) private var appDelegate
    @StateObject private var model = DeckShellModel()

    var body: some Scene {
        WindowGroup {
            ShellHostingBridge {
                RootShellView()
                    .environmentObject(model)
                    .preferredColorScheme(.dark)
                    .statusBarHidden(true)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }
}
