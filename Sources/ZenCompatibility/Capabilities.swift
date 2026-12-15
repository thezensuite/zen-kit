/// App-specific allowlists are opt-in. Never infer support for a new major from the previous one.
public enum ZenCapability: Equatable, Sendable {
    case available
    case unsupportedSystem
    case needsAccessibility

    public static func evaluate(on os: ZenOSVersion = .current, supportedMajors: Set<Int>? = nil,
                                requiresAccessibility: Bool, trusted: Bool) -> Self {
        if let supportedMajors, !supportedMajors.contains(os.major) { return .unsupportedSystem }
        if requiresAccessibility && !trusted { return .needsAccessibility }
        return .available
    }
}
