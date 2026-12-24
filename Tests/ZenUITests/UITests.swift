import SwiftUI
import XCTest
import ZenSnapshots
import ZenSystem
@testable import ZenUI

final class UITests: XCTestCase {
    @MainActor func testReferenceSetsDoNotOverlap() {
        let root = URL(fileURLWithPath: "/fixtures")
        XCTAssertEqual(ZenSnapshot.referenceDirectory(root, major: 15), root)
        for major in [14, 26, 27, 28] {
            XCTAssertEqual(ZenSnapshot.referenceDirectory(root, major: major).path, "/fixtures/macos-\(major)")
        }
    }

    func testProductComesFirstAndSystemLast() {
        let two = ZenTabs("Layout")
        XCTAssertEqual(two.sections.map(two.title), ["Layout", "System"])
        let three = ZenTabs("Clipboard", "Privacy")
        XCTAssertEqual(three.sections.map(three.title), ["Clipboard", "Privacy", "System"])
    }

    func testEmbeddedSectionsExcludeHostSystemAndHideSingleTab() {
        let layout = ZenTabs("Layout")
        XCTAssertEqual(layout.visibleSections(embedded: true), [.primary])
        XCTAssertEqual(layout.visibleSections(embedded: false), [.primary, .system])
        XCTAssertEqual(ZenTabs("Clipboard", "Privacy").visibleSections(embedded: true), [.primary, .secondary])
    }

    @MainActor func testEmbeddedSettingsFitTheHostPane() {
        _ = NSApplication.shared
        let services = ZenServices(previewLogin: .off, trusted: false, updates: .manual)
        let content = ZenSettings(tabs: ZenTabs("Layout"), services: services, height: 552) { _ in
            Color.clear
        } footer: { EmptyView() }
        let host = NSHostingView(rootView: content.zenEmbeddedSettings().frame(width: 575, height: 420))
        XCTAssertEqual(host.fittingSize, NSSize(width: 575, height: 420))
        XCTAssertEqual(NSHostingView(rootView: content).fittingSize, NSSize(width: ZenMetrics.settingsWidth, height: 552))
    }

    @MainActor func testHostSystemReplacesOnlyTheEmbeddedSystemAndFooter() throws {
        let services = ZenServices(previewLogin: .off, trusted: false, updates: .manual)
        for tabs in [ZenTabs("Layout"), ZenTabs("Clipboard", "Privacy")] {
            var features = [ZenSection]()
            var footer = false
            var hosted = false
            let view = ZenSettings(tabs: tabs, services: services, height: 510) { section in
                Text("Feature").onAppear { features.append(section) }
            } footer: {
                Text("Feature footer").onAppear { footer = true }
            }
            for section in tabs.sections {
                features = []
                footer = false
                hosted = false
                let embedded = view.zenEmbeddedSettings()
                    .zenHostedSystem(selection: .constant(section), hasUpdate: true) {
                        Text("App controls").onAppear { hosted = true }
                    }.frame(width: 580, height: 566)
                _ = try ZenSnapshot.render(embedded, dark: true)
                XCTAssertEqual(hosted, section == .system)
                XCTAssertEqual(footer, section != .system)
                XCTAssertEqual(features, section == .system ? [] : [section])
            }
            hosted = false
            let standalone = view.zenHostedSystem(selection: .constant(.system), hasUpdate: true) {
                Text("Unexpected").onAppear { hosted = true }
            }
            _ = try ZenSnapshot.render(standalone, dark: false)
            XCTAssertFalse(hosted)
            XCTAssertEqual(features, [.primary])
        }
    }

    @MainActor func testHostedEmptyFooterDoesNotReserveSpace() throws {
        let services = ZenServices(previewLogin: .off, trusted: true, updates: .manual)
        @MainActor func height<Footer: View>(with footer: Footer) throws -> CGFloat {
            var measured: CGFloat?
            let view = ZenSettings(tabs: ZenTabs("Layout"), services: services, height: 510) { _ in
                GeometryReader { proxy in
                    Color.clear.onAppear { measured = proxy.size.height }
                }
            } footer: { footer }
            let page = view.zenEmbeddedSettings()
                .zenHostedSystem(selection: .constant(.primary), hasUpdate: false) { EmptyView() }
                .frame(width: 580, height: 628)
            _ = try ZenSnapshot.render(page, dark: true)
            return try XCTUnwrap(measured)
        }
        let extra = try height(with: EmptyView()) - height(with: Text("Feature footer"))
        XCTAssertEqual(extra, ZenMetrics.footerHeight, accuracy: 1)
    }

    @MainActor func testMenuKeepsProductActionsAndStandardShortcuts() {
        _ = NSApplication.shared
        let menu = NSMenu()
        menu.addItem(withTitle: "Restore", action: nil, keyEquivalent: "")
        ZenStatusMenu.append(to: menu, product: "SampleZen", target: self, settings: #selector(NSObject.copy))
        XCTAssertEqual(menu.items.count, 4)
        XCTAssertEqual(menu.items[0].title, "Restore")
        XCTAssertTrue(menu.items[1].isSeparatorItem)
        XCTAssertEqual(menu.items[2].title, "Settings…")
        XCTAssertEqual(menu.items[2].keyEquivalent, ",")
        XCTAssertEqual(menu.items[3].title, "Quit SampleZen")
        XCTAssertEqual(menu.items[3].keyEquivalent, "q")
        XCTAssertTrue(menu.items[3].target === NSApp)
    }

    @MainActor func testPlainMenuDoesNotStartWithSeparator() {
        _ = NSApplication.shared
        let menu = NSMenu()
        ZenStatusMenu.append(to: menu, product: "SampleZen", target: self, settings: #selector(NSObject.copy))
        XCTAssertEqual(menu.items.map(\.title), ["Settings…", "Quit SampleZen"])
    }

    @MainActor func testSettingsShortcutRequiresExactlyCommand() throws {
        for flags: NSEvent.ModifierFlags in [.command, [.command, .option], .control, .shift, []] {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: 0, context: nil, characters: ",", charactersIgnoringModifiers: ",",
                isARepeat: false, keyCode: 43))
            XCTAssertEqual(ZenStatusMenu.isSettingsShortcut(event), flags == .command)
        }
    }

    @MainActor func testRightClickAndControlClick() throws {
        for type: NSEvent.EventType in [.leftMouseUp, .rightMouseUp] {
            for flags: NSEvent.ModifierFlags in [.control, []] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: flags,
                    timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
                XCTAssertEqual(ZenStatusMenu.isSecondaryClick(event), type == .rightMouseUp || flags == .control)
            }
        }
        XCTAssertFalse(ZenStatusMenu.isSecondaryClick(nil))
    }

    @MainActor func testWindowAndPanelDoNotActivateDuringConstruction() {
        _ = NSApplication.shared
        let services = ZenServices(previewLogin: .off, trusted: false, updates: .unavailable)
        let window = ZenSettingsWindow.make(product: "SampleZen") {
            ZenSettings(tabs: ZenTabs("Actions"), services: services, height: 510) { _ in
                Text("Actions")
            } footer: { Text("Ready") }
        }
        defer { window.close() }
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(window.title, "SampleZen Settings")
        XCTAssertEqual(window.contentView?.fittingSize.width, 460)
        XCTAssertEqual(window.contentView?.fittingSize.height, 510)
        let panel = ZenPanel()
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.isVisible)
        XCTAssertFalse(panel.isOpaque)
    }

    @MainActor func testSnapshotRejectsChangedLayoutAndAppearance() throws {
        func sample(_ alignment: Alignment) -> some View {
            Color.primary.frame(width: 120, height: 60)
                .frame(width: 320, height: 240, alignment: alignment)
        }
        let original = try ZenSnapshot.render(sample(.top), dark: false)
        try ZenSnapshot.compare(original, to: original)
        let moved = try ZenSnapshot.render(sample(.bottom), dark: false)
        let inverted = try ZenSnapshot.render(sample(.top), dark: true)
        XCTAssertThrowsError(try ZenSnapshot.compare(moved, to: original))
        XCTAssertThrowsError(try ZenSnapshot.compare(inverted, to: original))
    }
}
