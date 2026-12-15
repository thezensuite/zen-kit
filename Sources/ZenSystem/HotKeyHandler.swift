import Carbon.HIToolbox

/// Route only this feature's hotkeys. Never assume ownership of NSApp.delegate.
@MainActor
public final class ZenHotKeyHandler {
    private let signature: UInt32
    private let action: (UInt32) -> Void
    private var handler: EventHandlerRef?

    public init?(signature: UInt32, action: @escaping (UInt32) -> Void) {
        self.signature = signature
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<ZenHotKeyHandler>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated {
                guard let id = ZenShortcut.pressedID(event, signature: owner.signature) else {
                    return OSStatus(eventNotHandledErr)
                }
                owner.action(id)
                return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if result != noErr { return nil }
    }

    deinit { if let handler { RemoveEventHandler(handler) } }
}
