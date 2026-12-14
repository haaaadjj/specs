/// Stable persisted values, independent of any platform's rendering framework.
public enum AppearancePreference: String, CaseIterable, Sendable {
    case system
    case light
    case dark

    /// Missing, corrupt or newer values must preserve a usable system appearance.
    /// This does not overwrite the stored value; only an explicit selection does.
    public init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .system
    }
}
