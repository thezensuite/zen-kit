import AppKit

public struct ZenPermissions {
    private let check: () -> Bool
    private let prompt: () -> Void
    private let open: (URL) -> Void

    /// Every read checks the current grant. Only a user action should call openAccessibilitySettings.
    public var isTrusted: Bool { check() }

    public init(check: @escaping () -> Bool, prompt: @escaping () -> Void, open: @escaping (URL) -> Void) {
        self.check = check
        self.prompt = prompt
        self.open = open
    }

    /// Apple split the combined pane again in 27.3. This is display copy only.
    /// https://developer.apple.com/news/?id=oqng0zjk
    public static func accessibilityName(on os: ZenOSVersion = .current) -> String {
        os.major == 27 && os.minor < 3 ? "Device Control and Data Access" : "Accessibility"
    }

    public static var live: Self {
        Self(check: { AXIsProcessTrusted() }, prompt: {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }, open: { NSWorkspace.shared.open($0) })
    }

    @MainActor public func openAccessibilitySettings() {
        if !isTrusted { prompt() }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            open(url)
        }
    }
}
