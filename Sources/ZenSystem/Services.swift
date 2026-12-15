import AppKit
import Combine
import ServiceManagement
import Sparkle

public enum ZenLoginState: Equatable {
    case off, on, approvalRequired
}

public enum ZenUpdateState: Equatable {
    case unavailable, manual, automatic
}

@MainActor
public enum ZenAccessibility {
    public static func openSettings() {
        if !AXIsProcessTrusted() {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Inject a local implementation for previews or tests. Nothing registers at login on init.
@MainActor
protocol SystemClient: AnyObject {
    var login: ZenLoginState { get }
    var trusted: Bool { get }
    var updates: ZenUpdateState { get }
    func start()
    func changeLogin(_ enabled: Bool) throws
    func approveLogin()
    func changeUpdates(_ enabled: Bool)
    func check()
}

@MainActor
final class MacClient: SystemClient {
    private var controller: SPUStandardUpdaterController?

    var login: ZenLoginState {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .approvalRequired
        default: return .off
        }
    }

    var trusted: Bool { AXIsProcessTrusted() }
    var updates: ZenUpdateState {
        guard let updater = controller?.updater else { return .unavailable }
        return updater.automaticallyChecksForUpdates && updater.automaticallyDownloadsUpdates
            ? .automatic : .manual
    }

    static func configured(_ info: [String: Any]) -> Bool {
        guard let feed = info["SUFeedURL"] as? String,
              let url = URL(string: feed), url.scheme == "https", url.host?.isEmpty == false,
              let key = info["SUPublicEDKey"] as? String,
              let bytes = Data(base64Encoded: key), bytes.count == 32 else { return false }
        return true
    }

    func start() {
        guard controller == nil, Self.configured(Bundle.main.infoDictionary ?? [:]) else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil,
                                                      userDriverDelegate: nil)
        self.controller = controller
        controller.startUpdater()
    }

    func changeLogin(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
    }

    func approveLogin() { SMAppService.openSystemSettingsLoginItems() }

    func changeUpdates(_ enabled: Bool) {
        guard let updater = controller?.updater else { return }
        // Downloads require scheduled checks. Reverse the order when disabling both.
        if enabled { updater.automaticallyChecksForUpdates = true }
        updater.automaticallyDownloadsUpdates = enabled
        if !enabled { updater.automaticallyChecksForUpdates = false }
    }

    func check() { controller?.checkForUpdates(nil) }
}

@MainActor
public final class ZenServices: ObservableObject {
    @Published public private(set) var login: ZenLoginState = .off
    @Published public private(set) var trusted = false
    @Published public private(set) var updates: ZenUpdateState = .unavailable
    @Published public private(set) var loginError: String?
    public let version: String
    private let client: SystemClient?
    public var isPreview: Bool { client == nil }

    public convenience init() {
        self.init(client: MacClient())
    }

    init(client: SystemClient) {
        self.client = client
        version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev"
        refresh()
    }

    /// No Keychain, Login Items, Accessibility, Sparkle or network access.
    public init(previewLogin: ZenLoginState, trusted: Bool, updates: ZenUpdateState,
                version: String = "1.0.0", loginError: String? = nil) {
        client = nil
        self.version = version
        self.login = previewLogin
        self.trusted = trusted
        self.updates = updates
        self.loginError = loginError
    }

    public func start() {
        client?.start()
        refresh()
    }

    public func refresh() {
        guard let client else { return }
        if login != client.login { login = client.login; loginError = nil }
        if trusted != client.trusted { trusted = client.trusted }
        if updates != client.updates { updates = client.updates }
    }

    public func setLogin(_ enabled: Bool) {
        guard let client else { return }
        loginError = nil
        do {
            if client.login == .approvalRequired {
                client.approveLogin()
            } else if (client.login == .on) != enabled {
                try client.changeLogin(enabled)
                if client.login == .approvalRequired { client.approveLogin() }
            }
        } catch {
            loginError = "Could not change launch at login. Check Login Items in System Settings."
        }
        refresh()
    }

    public func setAutomaticUpdates(_ enabled: Bool) {
        guard let client, client.updates != .unavailable else { return }
        client.changeUpdates(enabled)
        refresh()
    }

    public func checkNow() {
        guard let client, client.updates != .unavailable else { return }
        client.check()
    }
}
