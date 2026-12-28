import Foundation
import NanobotModel
import NanobotProtocol
import Testing
@testable import NanobotGateway

@Suite struct PairingTests {
    private func invitation(_ addresses: String..., expiresIn seconds: Double = 300) -> PairingInvitation {
        PairingInvitation(
            addresses: addresses.compactMap(URL.init(string:)), token: "token", gatewayName: "studio",
            expiresAt: .now + seconds)
    }

    private func pair(_ invitation: PairingInvitation) async throws -> SavedGateway {
        try await LiveGateway.pair(invitation, deviceName: "iPhone", model: "iPhone", session: StubServer.session())
    }

    private func answer(_ url: String, _ status: Int, _ body: String = "{}", delay: Double = 0) {
        StubServer.answers.withLock { $0[url] = .init(status: status, chunks: [Data(body.utf8)], delay: delay) }
    }

    private static let accepted = #"{"device_id":"dev_1","device_secret":"nbmd_s","name":"iPhone"}"#

    @Test func aDeviceGetsACredentialOfItsOwn() async throws {
        answer("https://pair-a.test/webui/bootstrap", 401)
        answer("https://pair-a.test/api/mobile/pair/redeem", 201, Self.accepted)
        let saved = try await pair(invitation("https://pair-a.test"))
        #expect(saved == SavedGateway(baseURL: URL(string: "https://pair-a.test")!, credential: .device(id: "dev_1", secret: "nbmd_s")))
    }

    /// Asking for an address on the local network makes iOS ask the reader.
    @Test func theLocalNetworkIsLeftAloneIfAnEncryptedAddressAnswers() async throws {
        answer("https://pair-b.test/webui/bootstrap", 401, delay: 0.2)
        answer("https://pair-b.test/api/mobile/pair/redeem", 201, Self.accepted)
        answer("http://pair-b.local:8765/webui/bootstrap", 401)
        let saved = try await pair(invitation("https://pair-b.test", "http://pair-b.local:8765"))
        #expect(saved.baseURL.host() == "pair-b.test")
        #expect(StubServer.asked.withLock { $0["http://pair-b.local:8765/webui/bootstrap"] } == nil)
    }

    @Test(arguments: [(401, "expired"), (404, "can't pair"), (409, "too many"), (429, "Too many")])
    func aRefusalSaysWhatToDo(status: Int, words: String) async {
        answer("https://pair-\(status).test/webui/bootstrap", 401)
        answer("https://pair-\(status).test/api/mobile/pair/redeem", status)
        let error = await #expect(throws: GatewayError.self) { try await pair(invitation("https://pair-\(status).test")) }
        #expect(error?.localizedDescription.contains(words) == true)
    }

    @Test func anExpiredInvitationIsNotSent() async {
        await #expect(throws: GatewayError.self) { try await pair(invitation("https://pair-c.test", expiresIn: -1)) }
        #expect(StubServer.asked.withLock { $0["https://pair-c.test/webui/bootstrap"] } == nil)
    }

    @Test func aPairedDeviceSignsInWithItsSecretUntilItIsRemoved() async throws {
        let endpoint = GatewayEndpoint(
            baseURL: URL(string: "https://pair-d.test")!, credential: .device(id: "dev_1", secret: "nbmd_s"), clientId: "c")
        answer("https://pair-d.test/webui/bootstrap", 200, #"{"token":"t","api_token":"a","ws_url":"wss://pair-d.test/"}"#)
        _ = try await GatewayAPI(endpoint: endpoint, session: StubServer.session()).bootstrap()
        let headers = StubServer.asked.withLock { $0["https://pair-d.test/webui/bootstrap"] }
        #expect(headers?["X-Nanobot-Device-Id"] == "dev_1")
        #expect(headers?["X-Nanobot-Device-Secret"] == "nbmd_s")
        #expect(headers?["X-Nanobot-Auth"] == nil)

        answer("https://pair-d.test/webui/bootstrap", 401, #"{"error":"device_revoked"}"#)
        await #expect(throws: GatewayError.deviceRemoved) {
            try await GatewayAPI(endpoint: endpoint, session: StubServer.session()).bootstrap()
        }
        #expect(!GatewayError.deviceRemoved.isRetryable)
    }
}
