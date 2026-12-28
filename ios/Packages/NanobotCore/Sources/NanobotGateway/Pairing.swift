import Foundation
import NanobotModel
import NanobotProtocol

/// Trades an invitation for a credential of this device's own, so the gateway's password never leaves it.
enum Pairing {
    static func redeem(
        _ invitation: PairingInvitation, deviceName: String, model: String, session: URLSession
    ) async throws -> SavedGateway {
        guard !invitation.isExpired() else { throw GatewayError.rejected(expired) }
        // Asked first which address answers: if the redeeming request timed out, the invitation could be used up.
        guard let address = await reachable(invitation.addresses, session: session),
              let baseURL = GatewayEndpoint.baseURL(from: address.absoluteString) else {
            throw GatewayError.rejected("Can't reach that gateway from here. Join the network it's on, or connect Tailscale.")
        }
        struct Body: Encodable { var pair_token, device_name, platform, model: String }
        var request = URLRequest(url: baseURL.appending(path: "api/mobile/pair/redeem"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Body(pair_token: invitation.token, device_name: deviceName, platform: "ios", model: model))
        let (data, response) = try await session.data(for: request, delegate: SameHostRedirects.shared)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw GatewayError.invalidResponse("not HTTP") }
        return SavedGateway(baseURL: baseURL, credential: try credential(from: data, status: status))
    }

    static func credential(from data: Data, status: Int) throws -> GatewayCredential {
        struct Payload: Decodable { var deviceId, deviceSecret: String }
        switch status {
        case 200..<300:
            guard let payload = try? Wire.decoder.decode(Payload.self, from: data),
                  !payload.deviceId.isEmpty, !payload.deviceSecret.isEmpty else { throw GatewayError.invalidResponse("pairing") }
            return .device(id: payload.deviceId, secret: payload.deviceSecret)
        case 401: throw GatewayError.rejected(expired)
        case 404, 405, 426: throw GatewayError.rejected("This gateway can't pair devices yet. Update nanobot, or use its address and password.")
        case 409: throw GatewayError.rejected("The gateway has too many paired devices. Remove one in its settings.")
        case 429: throw GatewayError.rejected("Too many tries. Wait a few minutes, then scan a new code.")
        default: throw GatewayError.http(status)
        }
    }

    private static let expired = "This code has expired or was already used. Show a new one and scan it."

    /// Plain addresses are on the local network, which iOS asks about, so they're tried only if no other answers.
    static func reachable(_ addresses: [URL], session: URLSession) async -> URL? {
        let isSecure = { (url: URL) in url.scheme?.lowercased() == "https" }
        if let secure = await firstReachable(addresses.filter(isSecure), session: session) { return secure }
        return await firstReachable(addresses.filter { !isSecure($0) }, session: session)
    }

    /// The first of `addresses` that answers. A later one counts only once those before it have failed.
    private static func firstReachable(_ addresses: [URL], session: URLSession) async -> URL? {
        await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, address) in addresses.enumerated() {
                group.addTask {
                    let request = URLRequest(url: address.appending(path: "webui/bootstrap"), timeoutInterval: 6)
                    let answer = try? await session.data(for: request, delegate: SameHostRedirects.shared)
                    return (index, answer?.1 is HTTPURLResponse)
                }
            }
            var answered: [Int: Bool] = [:]
            for await (index, isReachable) in group {
                answered[index] = isReachable
                guard let best = addresses.indices.first(where: { answered[$0] != false }) else { break }
                if answered[best] == true {
                    group.cancelAll()
                    return addresses[best]
                }
            }
            return nil
        }
    }
}
