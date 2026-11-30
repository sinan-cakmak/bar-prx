import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let capture = MitmwebManager()

    func applicationWillTerminate(_ notification: Notification) { capture.stop() }
}

@main
struct MITMMenuBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var overrides = OverridesStore()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(mitmweb: delegate.capture, overrides: overrides)
        } label: {
            StatusLabel(mitmweb: delegate.capture)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu bar icon tracks the listener started by this app.
private struct StatusLabel: View {
    @ObservedObject var mitmweb: MitmwebManager

    var body: some View {
        // Menu bar renders SwiftUI symbols as monochrome templates, so to reflect
        // state with color we hand it a pre-tinted, non-template image.
        Image(nsImage: statusIcon)
    }

    private var statusIcon: NSImage {
        let (symbol, color): (String, NSColor)
        switch mitmweb.state {
        case .idle: (symbol, color) = ("network.slash", .secondaryLabelColor)
        case .starting, .stopping: (symbol, color) = ("network", .systemOrange)
        case .running: (symbol, color) = ("network.badge.shield.half.filled", .systemGreen)
        }

        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: "MITM status")?
            .withSymbolConfiguration(config),
              let tinted = base.copy() as? NSImage else {
            return NSImage()
        }

        tinted.lockFocus()
        color.set()
        NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
        tinted.unlockFocus()
        tinted.isTemplate = false
        return tinted
    }
}
