# Implementation Plan: DS-Bot HarmonyOS Client (MVP)

## Summary

Build a HarmonyOS (ArkTS/ArkUI) client that reproduces the DS-Bot mobile app's MVP core
loop against the **existing** computer-side DS Bot and Relay Server, without changing the
protocol. The work is a from-scratch reimplementation of the portable parts of
`link/src/` (Relay WebSocket transport, Noise IK secure channel, RPC) plus the MVP
screens (pairing, computer management, team list, chat read/send, basic settings).

The largest risk is implementing **Noise_IK_25519_ChaChaPoly_SHA256** on HarmonyOS. The
plan maps each primitive to `@ohos.security.cryptoFramework` and validates with golden
vectors from the existing `link/test/link.test.ts` and a live handshake before building
UI on top.

The workspace `E:\ai\DS_Bot` is already a valid Stage-model HarmonyOS project
(`entry/`, `AppScope/`, `build-profile.json5`). Implementation replaces the scaffold
`Index.ets` and adds modules under `entry/src/main/ets/`.

**Constitution alignment:** no implementation code before Phase 4; protocol fidelity is
mandated (golden-vector validation); all crypto via cryptoFramework; secrets in Asset
Store; strict ArkTS with `arkts_check` gate; spec non-goals stay out of scope.

## Technical Context

- **Language / UI:** ArkTS + ArkUI, Stage model, Declarative UI. Strict ArkTS (no `any`,
  no untyped object literals, no index signatures, etc.).
- **SDK:** HarmonyOS `targetSdkVersion 26.0.1`, `runtimeOS HarmonyOS`.
- **Networking:** `@ohos.net.webSocket` (`createWebSocket`) for the Relay control channel
  (text JSON control frames; ciphertext carried as base64url inside JSON).
- **Crypto:** `@kit.CryptoArchitectureKit` (`@ohos.security.cryptoFramework`):
  - X25519 keypair + key agreement (`createAsyKeyGenerator`, `convertKey`,
    `createKeyAgreement`, `doKeyAgreement`).
  - ChaCha20-Poly1305 AEAD (`createCipher('ChaCha20-Poly1305')` with nonce/AAD/tag).
  - SHA-256 digest (`createMd('SHA256')`), HMAC-SHA256 (`createMac('SHA256')`),
    HKDF (`createKdf('HKDF')`) for Noise `MixHash`/`MixKey`/`Split`.
- **Secure storage:** `@ohos.security.asset` for the private identity key + access
  token; `@ohos.data.preferences` for non-secret prefs and the computer list.
- **QR pairing:** `@kit.ScanKit` `scanBarcode.startScanForResult` (system default UI) +
  paste-link fallback.
- **Navigation:** `Navigation` + `NavPathStack` + `NavDestination`; single `@Entry` host.
- **State:** ArkUI V2 (`@ComponentV2`, `@Local`, `@Param`, `@ObservedV2`/`@Trace`) for
  reactive stores; plain synchronized singletons for the link client.
- **Markdown:** custom lightweight tokenizer → ArkUI `Text`/`Span` composables.
- **Testing:** `ohosTest` (Hypium) for crypto golden vectors, base64url, device-id,
  frame codec, fragmentation, RPC correlation.

## Research & Decisions

### RD-1 Layered port of `link/` (protocol-faithful)

Modules mirror the reference library one-to-one so behavior is auditable:

| Reference (`link/src/`) | HarmonyOS target (`entry/src/main/ets/link/`) | Notes |
|---|---|---|
| `keys.ts` | `Keys.ets` | base64url, `generateKeyPair`, `deviceIdFor`, `randomToken` |
| `noise.ts` | `Noise.ets` | `NoiseIkSession` state machine over cryptoFramework |
| `frames.ts` | `Frames.ets` | control/message envelopes, `SecureMessageCodec` |
| `transport.ts` | `Transport.ets` | `BaseTransport` abstraction + relay pacing |
| `relay-transport.ts` | `RelayTransport.ets` | WebSocket control protocol, watchdog/probe |
| `secure-transport.ts` | `SecureTransport.ets` | Noise handshake + codec wiring |
| `rpc-client.ts` | `RpcClient.ets` | request/reply/event correlation |

### RD-2 Crypto composition strategy

- Identity: X25519 keypair; store private key bytes (32) in Asset.
- Noise IK handshake messages `<- s`, `-> e, es, s, ss`, `<- e, ee, se` built by hand
  over primitives: X25519 DH, SHA-256, ChaCha20-Poly1305 AEAD, HKDF/HMAC. Prologue
  `DS-BOT-LINK\0v=1\0connection=<id>\0host=<host>\0client=<client>` (ASCII, NUL
  separators) exactly as `createNoisePrologue`.
- Transport messages: ChaCha20-Poly1305 with 64-bit counter nonce (Noise nonce format),
  empty AAD; split yields two directional keys.
- **Validation gate:** prove byte-compatibility against `link/test/link.test.ts` vectors
  and a live handshake with a real host before UI work.

### RD-3 Endpoint and state layer

- `Connection.ets` reproduces `mobile/src/connection.ts`: `openLink`, `callBot`,
  `callBotState`, `TeamState`/`Bot`/`Room`/`Agent` models (`BotResult<T>` union).
- `TeamStore.ets` reproduces merge semantics (`revision`, `liveKey` monotonic; optimistic
  writes; re-read on failure) + ~15s fallback poll + feed-driven refresh.
- `Store.ets` reproduces identity/computer persistence (add/switch/remove/legacy).

### RD-4 UI shell

- `Index.ets` is the single `@Entry`, hosting a `Navigation`. Route table in
  `resources/base/profile/router_map.json`; each destination rooted in `NavDestination`.
- Screens: `PairPage`, `ComputersPage`, `MainPage` (team list + drawer), `ChatPage`
  (bot/room/agent, one component parameterized by kind), `SettingsPage`.

### RD-5 MVP simplifications (documented, deliberate)

- Text-only composer (no photo attach/upload).
- Basic Markdown only; advanced inline views/cards/documents render as plain text.
- No background sync/notifications; reconnect only in foreground.
- Light/Dark + zh/en only.

### RD-6 Test strategy

- **Unit (ohosTest):** base64url round-trip; `deviceIdFor(hostKey)` equals `d-` + first
  16 bytes of SHA-256 (base64url); Noise IK two-party handshake (test-only responder)
  derives identical keys and rejects remote-static mismatch; ChaCha20-Poly1305
  round-trip/tamper rejection; fragmentation boundaries (<=48KiB single, >48KiB multi,
  >4MiB reject); RPC correlation (response/error/timeout/close).
- **Integration (on device):** pair by pasted link to a real computer, `hello` succeeds,
  `state` loads, `chat` renders, `send` round-trips and the reply streams.

## Data Model

- **DeviceIdentity:** `{ deviceId, publicKey, privateKey, accessToken }` (private key in
  Asset).
- **SavedComputer:** `{ server, hostDeviceId, hostKey, name, addedAt }` + active id.
- **Hello:** `{ api, capabilities, boot, seq }`.
- **TeamState:** `revision`, `liveKey`, `bots: Bot[]`, `rooms?: Room[]`,
  `agents?: Agent[]`, `mainBotIds?`, `prefs?`; MVP-irrelevant fields ignored.
- **Bot:** `id, name, role?, color?, avatar?, model?, main?, pinned?, hidden?, lastAt?,
  lastBotAt?, preview?, sessionId?`.
- **Room:** `id, name, avatar?, members?, admin?, pinned?, hidden?, lastAt?, preview?`.
- **Agent:** `{ id, name?, sessions: string[] }`.
- **ChatPage:** `{ sessionId?, items: ChatItem[], cursor }`.
- **ChatItem:** `{ id?, kind, text?, time?, seq?, role?, event?, images?, local? }`
  (kind: bot|user|event|divider|steps|post|answer|view|closed|relay; unsupported kinds
  render a safe fallback).
- **Prefs:** `{ theme: 'light'|'dark'|'system', lang: 'zh'|'en', enterToSend: boolean }`.

## Contracts & Interfaces

- **Control frames** (JSON over WebSocket, per `Frames.ets`): `hello`(role:client,
  deviceId, identityKey, accessToken, protocols:[1], capabilities:['transport.relay'])
  → `hello.ack`(protocol, serverVersion, connectionSessionId, heartbeatIntervalMs,
  maxControlFrameBytes, maxRelayFrameBytes, capabilities) → `connect.request`(hostDeviceId)
  → `connect.accepted`(connectionId). Then `secure.handshake`(connectionId,
  targetDeviceId, step, data:b64url) and `relay`(connectionId, targetDeviceId, counter,
  ciphertext:b64url). Client answers `ping` with `pong`. Honor
  `MAX_CONTROL_FRAME_BYTES=64KiB`, `MAX_RELAY_FRAME_BYTES=1MiB`.
- **Noise:** initiator; prologue as RD-2; verify remote static == `hostKey`; suite name
  must equal `Noise_IK_25519_ChaChaPoly_SHA256`.
- **Secure codec:** magic `DSBF`, version 1, 17-byte header (`[0..3]`magic, `[4]`ver,
  `[5..8]`msgId u32, `[9..10]`index u16, `[11..12]`total u16, `[13..16]`totalBytes u32);
  chunk `48KiB`; max message `4MiB`; TTL `30s`; max 8 in flight.
- **RPC envelopes:** `{v:1,id,type,timestamp,payload}`; types `rpc.request{method,params}`,
  `rpc.response{requestId,result}`, `rpc.error{requestId,code,message}`,
  `event{event,data,seq?}`. Timeout default `30s`.
- **Bot calls:** `rpc('bot', { endpoint, payload, state? })` yields
  `BotResult<T> = {ok:true,value}|{ok:false,error:{code,message}}`.
- **Endpoints:** `hello`, `state {since,avatars:'ref',live}`, `notices`, `avatar
  {botId|roomId}`, `chat {botId,cursor?,steps?}`, `room-chat {roomId,…}`, `agent-chat
  {agentId,…}`, `send {botId,text}`, `room-send {roomId,text}`, `agent-session {agentId}`.
- **Pairing URI:** `dsbot://pair?v=1&server=<ws|wss>&host=<id>&key=<b64url>&code=<code>&name=<name>`.

## Project Structure

### Documentation (this feature)

```
spec/dsbot-harmony-mvp/
├── spec.md        # Phase 1 requirements (done)
├── plan.md        # this file (Phase 2)
└── tasks.md       # Phase 3 (pending)
```

### Source Code (target layout under entry/src/main/ets)

```
entry/src/main/ets/
├── link/
│   ├── Keys.ets             # base64url, keypair, deviceIdFor, randomToken
│   ├── Noise.ets            # NoiseIkSession (IK initiator)
│   ├── Frames.ets           # control/message envelopes, SecureMessageCodec
│   ├── Transport.ets        # BaseTransport, relay capacity pacing
│   ├── RelayTransport.ets   # WebSocket relay control protocol, watchdog/probe
│   ├── SecureTransport.ets  # Noise handshake + codec wiring
│   └── RpcClient.ets        # RPC request/response/event
├── data/
│   ├── Models.ets           # Bot, Room, Agent, TeamState, ChatItem, Hello
│   ├── Store.ets            # identity + computer list + prefs persistence
│   ├── SecureStore.ets      # Asset + preferences helpers
│   ├── Connection.ets       # openLink, callBot, callBotState
│   └── TeamStore.ets        # state merge, polling, feed, optimistic writes
├── pages/
│   ├── Index.ets            # single @Entry, Navigation host
│   ├── PairPage.ets
│   ├── ComputersPage.ets
│   ├── MainPage.ets
│   ├── ChatPage.ets
│   └── SettingsPage.ets
├── view/
│   ├── TeamList.ets         # tiles + bot/room/agent rows
│   ├── ChatItems.ets        # message item renderers
│   ├── Markdown.ets         # lightweight markdown -> spans
│   ├── Composer.ets         # text composer
│   └── Avatar.ets           # avatar / room avatar
├── common/
│   ├── Theme.ets            # light/dark palette, tokens
│   ├── I18n.ets             # zh/en strings
│   └── Errors.ets           # error text mapping
└── entryability/EntryAbility.ets  # existing (minor edits for window/theme)
```

### Config / resources to touch

```
entry/src/main/module.json5                              # permissions, routerMap, deviceTypes
entry/src/main/resources/base/profile/main_pages.json    # keep single Index entry
entry/src/main/resources/base/profile/router_map.json    # destination routes
entry/src/main/resources/base/element/string.json        # app strings
entry/src/main/resources/*/element/*                     # theme / colors
```

## Complexity Tracking

| Risk | Why | Mitigation |
|---|---|---|
| Noise IK on cryptoFramework | Hand-rolled state machine; AEAD nonce/counter format | Golden-vector + local two-party test before UI |
| cryptoFramework key formats | Raw 32-byte keys vs encoded keys | `convertKey` with key data; verify lengths |
| X25519 shared secret endianness | Interop with `@noble` | Cross-check against a known vector |
| WebSocket binary/close semantics | Native API event model differs from JS | Wrap in transport with explicit state + watchdog |
| Markdown rendering in ArkUI | No DOM | Custom tokenizer → `Text`/`Span` layout |
| Strict ArkTS | Many forbidden constructs | `arkts_check` after each module |