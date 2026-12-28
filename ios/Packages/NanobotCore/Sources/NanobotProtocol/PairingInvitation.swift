import Foundation

/// The one-time invitation in the gateway's QR code: `nanobot://pair?code=nbmp1.…`, or only the code.
public struct PairingInvitation: Sendable, Equatable {
    public static let scheme = "nanobot"
    private static let prefix = "nbmp1."

    /// Where the gateway may be reached. The ones that encrypt come first, because the answer carries a secret.
    public var addresses: [URL]
    /// Good for one device, once.
    public var token: String
    public var gatewayName: String
    public var expiresAt: Date?

    public init(addresses: [URL], token: String, gatewayName: String, expiresAt: Date? = nil) {
        self.addresses = addresses
        self.token = token
        self.gatewayName = gatewayName
        self.expiresAt = expiresAt
    }

    /// Nil unless `text` is an invitation this app can use. A code copied from a terminal can have line breaks in it.
    public init?(_ text: String) {
        var code = text.filter { !$0.isWhitespace }
        if let link = URLComponents(string: code), link.scheme?.lowercased() == Self.scheme {
            guard link.host == "pair", let value = link.queryItems?.first(where: { $0.name == "code" })?.value else { return nil }
            code = value
        }
        struct Payload: Decodable {
            var v: Int
            var u: [String]
            var t: String
            var n: String?
            var e: Double?
        }
        guard code.hasPrefix(Self.prefix), code.count <= 8192,
              let data = Data(base64URL: String(code.dropFirst(Self.prefix.count))),
              let payload = try? JSONDecoder().decode(Payload.self, from: data), payload.v == 1, !payload.t.isEmpty else { return nil }
        let addresses = payload.u.compactMap(URL.init(string:)).filter { url in
            ["http", "https"].contains(url.scheme?.lowercased()) && url.host()?.isEmpty == false && url.user() == nil
        }
        guard !addresses.isEmpty else { return nil }
        let isSecure = { (url: URL) in url.scheme?.lowercased() == "https" }
        self.init(
            addresses: addresses.filter(isSecure) + addresses.filter { !isSecure($0) }, token: payload.t,
            gatewayName: payload.n ?? "", expiresAt: payload.e.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil })
    }

    public func isExpired(at now: Date = .now) -> Bool { expiresAt.map { $0 <= now } ?? false }
}

extension Data {
    fileprivate init?(base64URL text: String) {
        let standard = text.replacing("-", with: "+").replacing("_", with: "/")
        self.init(base64Encoded: standard + String(repeating: "=", count: (4 - standard.count % 4) % 4))
    }
}
