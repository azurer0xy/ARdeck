// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import SwiftUI
import UIKit

final class DeckHostingController<Content: View>: UIHostingController<Content> {
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersStatusBarHidden: Bool { true }
}

struct ShellHostingBridge<Content: View>: UIViewControllerRepresentable {
    @ViewBuilder let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    func makeUIViewController(context: Context) -> DeckHostingController<Content> {
        DeckHostingController(rootView: content())
    }

    func updateUIViewController(_ uiViewController: DeckHostingController<Content>, context: Context) {
        uiViewController.rootView = content()
    }
}
