import Foundation

/// The running app's own display identity: the `BobDisplayVersion` stamped
/// into the bundle at build time. Read once at launch and kept for the life
/// of the process: the running app must report the build it is, even after a
/// newer bundle replaces it on disk.
public enum AppVersion {
    /// The stamped identity, `<short>+unstamped` when the bundle carries no
    /// stamp, or nil when there is no usable plist (`swift run`, unit tests).
    public static var current: String? {
        current(bundle: .main)
    }

    static func current(bundle: Bundle) -> String? {
        if let display = bundle.object(forInfoDictionaryKey: "BobDisplayVersion") as? String,
            !display.isEmpty
        {
            return display
        }
        if let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            !short.isEmpty
        {
            return "\(short)+unstamped"
        }
        return nil
    }
}
