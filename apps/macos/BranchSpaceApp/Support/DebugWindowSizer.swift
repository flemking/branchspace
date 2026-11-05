#if DEBUG
import AppKit
import SwiftUI

/// Applies `ScanDebugOptions.windowSize` to the hosting window once, after state restoration has run.
struct DebugWindowSizer: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        guard let size = ScanDebugOptions.windowSize else { return view }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let window = view.window else { return }
            window.setContentSize(size)
            window.center()
            // A bare `swift build` binary doesn't come to the front on its own; screenshots need it active.
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
#endif
