# nanobot iOS app

The iOS app is a native SwiftUI client for nanobot's existing WebSocket gateway. Like the [terminal UI](../tui/README.md), it owns presentation and input only; the Python gateway remains the single implementation of sessions, the agent loop, tools, memory, and security policy.

```bash
brew install xcodegen              # once; Nanobot.xcodeproj is generated, not committed
cd ios && xcodegen
swift test --package-path NanobotKit
open Nanobot.xcodeproj
```

To run on an iPhone, select your team under **Signing & Capabilities** for the `Nanobot` target. If the bundle identifier is already taken by another team, change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` locally and regenerate.

## Source layout

`NanobotKit/` is a Swift package with no UI, so its tests run on macOS with `swift test`. `InboundEvent` and `OutboundEnvelope` decode and encode the wire frames, `GatewayAPI` owns bootstrap and REST, `GatewayClient` owns the socket and reconnection, and `Transcript` groups events into display rows for history and live updates alike. `Nanobot/` is the app: `AppModel` keeps the saved gateway and routes socket events to open chats, `ChatModel` owns one chat, and `Views/` holds the SwiftUI screens. `NanobotUITests/` drives the app against a real gateway.

## Connecting

Sign in with the address you open the WebUI at and its password (`channels.websocket.tokenIssueSecret`). A bare host name such as `my-mac.tailnet.ts.net` means HTTPS, which suits `tailscale serve`; plain HTTP works only where App Transport Security allows it, such as loopback and local-network addresses. The app checks the password by bootstrapping once before saving it; the password stays in the Keychain on this device only, and Sign out removes it.

Every connection bootstraps fresh credentials from `/webui/bootstrap`: a single-use WebSocket token and a short-lived REST token. The app reconnects with capped backoff when the socket drops and immediately when it returns to the foreground, then re-attaches open chats and reloads their history so events missed while suspended are not lost.

## Chats

The chat list shows the gateway's WebSocket chats, including those started in the WebUI or TUI. Chats from other channels are not listed because this client cannot attach to them. Sessions are live across clients: a chat open on the phone and in the WebUI shows the same messages and activity, while the gateway runs each input once.

While nanobot is working, sending a message adds it to the running conversation, as `Enter` does in the TUI. With an empty composer, the stop button sends the gateway's `/stop` command. Tool calls of one uninterrupted run appear as one activity card that collapses to a summary when nothing is running; reasoning appears in a collapsed **Thinking** row. A failed turn ends with the same notice the TUI shows.

## Tests

`NanobotKit` tests decode the shared `packages/client-events/fixtures.json`, which `tests/webui/test_notification_contract.py` proves against the gateway's real projections, so a wire change that breaks the iOS decoder fails `swift test` too. No CI job builds the app yet.

The UI smoke test is skipped unless a gateway is configured. It starts one chat on that gateway and sends one short prompt to its model:

```bash
TEST_RUNNER_NANOBOT_GATEWAY_URL=http://127.0.0.1:8765 \
TEST_RUNNER_NANOBOT_GATEWAY_PASSWORD=<tokenIssueSecret> \
xcodebuild test -project Nanobot.xcodeproj -scheme Nanobot -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

Debug builds also accept `NANOBOT_GATEWAY_URL` and `NANOBOT_GATEWAY_PASSWORD` launch environment variables (`SIMCTL_CHILD_…` with `xcrun simctl launch`) to sign in without the form; nothing is saved.
