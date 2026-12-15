import Carbon.HIToolbox

/// Own one registration per shortcut. The app owns its event handler and action policy.
public final class ZenShortcut {
    private let reference: EventHotKeyRef
    public init?(keyCode: Int, modifiers: UInt32, signature: UInt32, id: UInt32 = 1) {
        guard let code = UInt32(exactly: keyCode) else { return nil }
        var ref: EventHotKeyRef?
        let key = EventHotKeyID(signature: signature, id: id)
        guard RegisterEventHotKey(code, modifiers, key, GetApplicationEventTarget(), 0, &ref) == noErr,
              let ref else { return nil }
        reference = ref
    }

    deinit { UnregisterEventHotKey(reference) }

    public static func pressedID(_ event: EventRef?, signature: UInt32) -> UInt32? {
        guard let event else { return nil }
        var key = EventHotKeyID()
        let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                       EventParamType(typeEventHotKeyID), nil,
                                       MemoryLayout<EventHotKeyID>.size, nil, &key)
        return result == noErr && key.signature == signature ? key.id : nil
    }
}
