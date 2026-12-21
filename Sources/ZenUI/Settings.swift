import ZenCompatibility
import SwiftUI
import ZenSystem

public enum ZenMetrics {
    public static let settingsWidth: CGFloat = 460
    public static let tabsTop: CGFloat = 18
    public static let footerHeight: CGFloat = 44
    public static let contentInset: CGFloat = 22
    public static let menuIcon: CGFloat = 18
    public static let panelRadius: CGFloat = 19
}

public struct ZenHint: View {
    private let text: String

    public init(_ text: String) { self.text = text }

    public var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private enum EmbeddedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    fileprivate var embeddedZenSettings: Bool {
        get { self[EmbeddedKey.self] }
        set { self[EmbeddedKey.self] = newValue }
    }
}

extension View {
    /// A suite owns its System page and quit action.
    public func zenEmbeddedSettings() -> some View { environment(\.embeddedZenSettings, true) }
}

public enum ZenSection: String, Hashable {
    case primary, secondary, system
}

public struct ZenTabs {
    public let primary: String
    public let secondary: String?

    public init(_ primary: String, _ secondary: String? = nil) {
        self.primary = primary
        self.secondary = secondary
    }

    public var sections: [ZenSection] { secondary == nil ? [.primary, .system] : [.primary, .secondary, .system] }

    func visibleSections(embedded: Bool) -> [ZenSection] {
        embedded ? sections.filter { $0 != .system } : sections
    }

    public func title(_ section: ZenSection) -> String {
        switch section {
        case .primary: return primary
        case .secondary: return secondary ?? primary
        case .system: return "System"
        }
    }
}

@MainActor
public struct ZenSettings<Content: View, Footer: View>: View {
    @ObservedObject private var services: ZenServices
    @Environment(\.embeddedZenSettings) private var embedded
    @State private var section: ZenSection
    private let tabs: ZenTabs
    private let height: CGFloat
    private let accessibilityHint: String?
    private let permissions: @MainActor () -> Void
    private let content: (ZenSection) -> Content
    private let footer: () -> Footer

    /// Omit the hint for apps that do not use Accessibility. New sessions start on the first tab.
    public init(tabs: ZenTabs, services: ZenServices, height: CGFloat, accessibilityHint: String? = nil,
                permissions: @escaping @MainActor () -> Void = { ZenAccessibility.openSettings() },
                initial: ZenSection = .primary,
                @ViewBuilder content: @escaping (ZenSection) -> Content,
                @ViewBuilder footer: @escaping () -> Footer) {
        self.tabs = tabs
        self.services = services
        self.height = height
        self.accessibilityHint = accessibilityHint
        self.permissions = permissions
        _section = State(initialValue: tabs.sections.contains(initial) ? initial : .primary)
        self.content = content
        self.footer = footer
    }

    public var body: some View {
        let visible = tabs.visibleSections(embedded: embedded)
        VStack(spacing: 0) {
            if visible.count > 1 {
                Picker("Section", selection: $section) {
                    ForEach(visible, id: \.self) { tab in Text(tabs.title(tab)).tag(tab) }
                }
                .labelsHidden().pickerStyle(.segmented)
                .frame(width: tabs.secondary == nil ? 224 : 348).padding(.top, ZenMetrics.tabsTop).padding(.bottom, 12)
                .accessibilityIdentifier("zen.sections")
            }
            Group {
                if section == .system && !embedded {
                    ZenSystemSettings(services: services, accessibilityHint: accessibilityHint, permissions: permissions)
                } else {
                    content(visible.contains(section) ? section : .primary)
                }
            }
            .formStyle(.grouped).toggleStyle(.switch).scrollContentBackground(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                footer()
                Spacer()
                if !embedded {
                    Button { NSApp.terminate(nil) } label: { Label("Quit", systemImage: "power") }
                        .accessibilityIdentifier("zen.quit").keyboardShortcut("q")
                }
            }
            .buttonStyle(.plain).font(.callout)
            .padding(.horizontal, ZenMetrics.contentInset).frame(height: ZenMetrics.footerHeight)
        }
        .frame(width: embedded ? nil : ZenMetrics.settingsWidth, height: embedded ? nil : height)
        .onAppear { services.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            services.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            services.refresh()
        }
    }
}

@MainActor
public struct ZenSystemSettings: View {
    @ObservedObject var services: ZenServices
    let accessibilityHint: String?
    let permissions: @MainActor () -> Void

    public init(services: ZenServices, accessibilityHint: String? = nil,
                permissions: @escaping @MainActor () -> Void = { ZenAccessibility.openSettings() }) {
        self.services = services
        self.accessibilityHint = accessibilityHint
        self.permissions = permissions
    }

    public var body: some View {
        Form {
            Section {
                if services.login == .approvalRequired {
                    Button("Approve in Login Items…") { services.setLogin(true) }
                        .accessibilityIdentifier("zen.approveLogin")
                } else {
                    Toggle(isOn: Binding(get: { services.login == .on }, set: { services.setLogin($0) })) {
                        Label("Launch at login", systemImage: "person.crop.circle")
                    }.accessibilityIdentifier("zen.login")
                }
                if accessibilityHint != nil {
                    LabeledContent {
                        Button(services.trusted ? "Open Settings…" : "Enable…") {
                            if !services.isPreview { permissions() }
                        }.accessibilityIdentifier("zen.accessibility")
                    } label: { Label(ZenPermissions.accessibilityName(), systemImage: "accessibility") }
                }
            } header: {
                Text("System")
            } footer: {
                if services.loginError != nil || (accessibilityHint != nil && !services.trusted) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let error = services.loginError {
                            Text(error).font(.callout).foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        }
                        if let hint = accessibilityHint, !services.trusted { ZenHint(hint) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Section {
                Toggle(isOn: Binding(get: { services.updates == .automatic }, set: { services.setAutomaticUpdates($0) })) {
                    Label("Auto Update", systemImage: "arrow.triangle.2.circlepath")
                }.disabled(services.updates == .unavailable).accessibilityIdentifier("zen.updates")
                LabeledContent {
                    Button("Check Now", action: services.checkNow)
                        .disabled(services.updates == .unavailable).accessibilityIdentifier("zen.check")
                } label: { Label("Version " + services.version, systemImage: "info.circle") }
            } header: {
                Text("Updates")
            } footer: {
                ZenHint(services.updates == .unavailable
                     ? "Updates are unavailable in this build."
                     : "Automatic updates check daily and install on quit.")
            }
        }
    }
}
