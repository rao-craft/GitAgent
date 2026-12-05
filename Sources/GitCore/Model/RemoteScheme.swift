import Foundation

/// How a remote's address is written: over ssh (`git@github.com:owner/name.git`) or https.
public enum RemoteScheme: String, Sendable {
    case ssh, https

    /// The scheme an address is written in; nil for something that is neither.
    public init?(address: String) {
        if address.hasPrefix("git@") || address.hasPrefix("ssh://") { self = .ssh } else if address.hasPrefix("https://") || address.hasPrefix("http://") { self = .https } else { return nil }
    }
}
