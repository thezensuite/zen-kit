import SwiftUI

@MainActor
public enum ZenSettingsWindow {
    /// Callers close the previous window first so any app-specific delegate can finish editing.
    public static func make<Content: View>(product: String, delegate: NSWindowDelegate? = nil,
                                          @ViewBuilder content: () -> Content) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content()))
        window.title = product + " Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = delegate
        window.center()
        return window
    }

    public static func show(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

/// A nonactivating utility surface. Each product chooses its position and dismissal policy.
open class ZenPanel: NSPanel {
    open override var canBecomeKey: Bool { true }

    public init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
    }
}

public struct ZenSurface: NSViewRepresentable {
    public init() {}
    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    public func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

@MainActor
public enum ZenStatusMenu {
    public static func configure(_ item: NSStatusItem, product: String, fallback: String,
                                 target: AnyObject, action: Selector) {
        let image = Bundle.main.image(forResource: "MenuBarTemplate")
            ?? NSImage(systemSymbolName: fallback, accessibilityDescription: product)
        image?.isTemplate = true
        image?.size = NSSize(width: ZenMetrics.menuIcon, height: ZenMetrics.menuIcon)
        item.button?.image = image
        item.button?.toolTip = product
        item.button?.setAccessibilityLabel(product)
        item.button?.target = target
        item.button?.action = action
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    public static func isSecondaryClick(_ event: NSEvent?) -> Bool {
        event?.type == .rightMouseUp || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)
    }

    public static func isSettingsShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command else { return false }
        return event.charactersIgnoringModifiers == "," || event.keyCode == 43
    }

    public static func append(to menu: NSMenu, product: String, target: AnyObject, settings: Selector,
                              includeQuit: Bool = true) {
        if !menu.items.isEmpty && menu.items.last?.isSeparatorItem != true { menu.addItem(.separator()) }
        let preferences = menu.addItem(withTitle: "Settings…", action: settings, keyEquivalent: ",")
        preferences.target = target
        preferences.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        guard includeQuit else { return }
        let quit = menu.addItem(withTitle: "Quit " + product, action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q")
        quit.target = NSApp
        quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
    }

    public static func present(_ menu: NSMenu, on item: NSStatusItem) {
        item.menu = menu
        defer { item.menu = nil }
        item.button?.performClick(nil)
    }
}

public struct ZenSettingsButton: View {
    private let action: () -> Void

    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "slider.horizontal.3").font(.system(size: 16))
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Settings").accessibilityIdentifier("zen.settings")
        .help("Settings… (⌘,)")
    }
}

public extension View {
    func zenPanelStyle() -> some View {
        let shape = RoundedRectangle(cornerRadius: ZenMetrics.panelRadius, style: .continuous)
        return background(ZenSurface()).clipShape(shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.15)).allowsHitTesting(false))
    }
}
