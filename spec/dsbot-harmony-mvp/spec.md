# Feature Specification: DS-Bot HarmonyOS Client (MVP)

## Overview

DS-Bot is a desktop-centric product: a team of long-lived bots runs on the user's
computer, and a mobile app controls that team remotely. The existing `mobile/` client
is a React Native (Expo) app for iOS/Android/web that does **not** run models locally —
it only connects to the computer's DS Bot over an end-to-end encrypted link relayed
through a Relay Server.

This feature re-implements, for **HarmonyOS (ArkTS/ArkUI)**, the **MVP core loop** of
that mobile client: pair with a computer, open the encrypted link, see the team
(bots / group chats / DSH agents), read a conversation, and send messages — with the
**existing computer-side DS Bot, Relay Server, and wire protocol unchanged**.

**Goal:** A HarmonyOS phone/tablet user can scan the pairing QR code shown in DS Bot's
**Settings → Phone**, then browse the bot team and have a working, live conversation
with a bot or group — behaving like the iOS/Android app against the same computer, with
zero changes to the computer or Relay Server.

**Background — System Architecture (existing; not modified):**

```
HarmonyOS app  ──wss──▶  Relay Server  ◀──wss──  DS Bot on computer
   (this feature)        (forwards          (owns bots, models, tools)
                          ciphertext only)
```

- The app speaks the Relay control protocol over a WebSocket, then establishes an
  end-to-end **Noise IK** channel (`Noise_IK_25519_ChaChaPoly_SHA256`) directly with
  the paired computer. The Relay only forwards ciphertext.
- Application traffic is JSON RPC envelopes (`rpc.request`/`rpc.response`/`rpc.error`/
  `event`) inside the Noise channel; large messages are fragmented before encryption.
- Pairing is a `dsbot://pair?...` URI carrying `server`, `host` (hostDeviceId), `key`
  (host X25519 public key, base64url), `code`, `name`; the pairing code travels only
  inside the first encrypted handshake, never to the Relay.

**Non-Goals (out of scope for this MVP):** creating/editing bots, group chats, models,
providers, or connectors from the phone; NeedsYou inbox, approvals, questions,
secret/connector/mail requests, learning; browser/computer-use control, scheduled
tasks; Usage analytics, Capabilities, Connectors, Secrets, Tools pages; file download/
preview/save, document view, photo attach-and-upload (text-only send); push
notifications, background sync, keep-alive, UnifiedPush; side chats, group goals,
stop-work controls, app self-update; full 8-language localization and full appearance
parity; web build; and any change to the computer-side DS Bot, `link/` protocol, or
Relay Server.

**Hard Constraints:**

- **C-1 Protocol compatibility:** interoperate byte-for-byte with the existing `link/`
  library and Relay Server. No protocol/framing/crypto-suite changes.
- **C-2 Crypto via HarmonyOS `cryptoFramework`:** X25519, ChaCha20-Poly1305, SHA-256
  (and HMAC-SHA256/HKDF as Noise requires) come from `@ohos.security.cryptoFramework`
  / `@kit.CryptoArchitectureKit`, not ported JS libs. Documented limitation:
  **lightweight wearables do not support key agreement**, so the encrypted link cannot
  function there (see Device Scope).
- **C-3 Secure storage:** device identity (X25519 keypair + access token) and the
  paired-computer list persist encrypted (HUKS/asset-backed); survive restart, cleared
  on uninstall.
- **C-4 Build target:** HarmonyOS SDK per `build-profile.json5` (`targetSdkVersion
  26.0.1`, `runtimeOS HarmonyOS`), ArkTS strict mode.

**Device Scope (user decision: include wearables):** primary phone and tablet (full
MVP). `module.json5` also lists wearable; the app installs there, but on a lightweight
wearable (no key agreement) the link must degrade to a clear unsupported state rather
than crash. Full wearable UI parity is not an MVP goal; wearable support = graceful
behavior + responsive layout where the device permits.

## User Scenarios & Testing

**US-1 — Pair by scanning a QR code.** Scan the pairing QR from Settings → Phone so this
device becomes a trusted controller. Acceptance: (1) "Pair" opens the camera; detecting
`dsbot://pair?...` starts pairing automatically. (2) Pairing performs a first encrypted
handshake carrying the pairing code; on success the computer is saved and becomes
active. (3) If camera is unavailable/permission denied, paste a pairing link and pair
the same way. (4) On failure, show a human-readable error (rejected / unreachable /
invalid) and allow retry.

**US-2 — Paste a pairing link.** As a user without a camera, paste a `dsbot://pair?…`
link to pair. Acceptance: (1) A text input accepts a pairing URI; "Pair" validates and
applies it. (2) Invalid input shows an error and performs no partial pairing.

**US-3 — Maintain the encrypted link and reflect connectivity.** Keep the encrypted link
to the active computer live and show online/offline state. Acceptance: (1) On launch with
a saved active computer: Relay control handshake → Noise IK → RPC `hello`. (2) Successful
`hello` marks online; then load team state and stay fresh (live feed events + periodic
fallback poll). (3) On drop, reconnect with a short delay and show offline/connecting; on
foreground, probe. (4) If host too old (`hello.api === null`), show "update DS Bot on the
computer". (5) Rejected pairing (`NOT_PAIRED`/`PAIRING_REJECTED`) clears team data and
explains the device is no longer trusted.

**US-4 — View the team list.** See Main Bots, other Bots, group chats, and DSH agents with
avatars/names/previews and unread/pinned markers. Acceptance: (1) Main Bots as tiles on
top; other Bots and rooms as rows, pinned-first then by latest activity (desktop sidebar
semantics). (2) Each row shows name, avatar (profile-photo refs fetched on demand,
cached), one-line preview. (3) Pinned items show a pin marker; unread replies show an
unread indicator. (4) Tapping a row opens the conversation. (5) Search/filter narrows by
bot name / room title / agent name. (6) Empty/loading/error states shown appropriately.

**US-5 — Read a conversation.** Open a bot/group/agent conversation and read history.
Acceptance: (1) Opening loads the transcript (`chat`/`room-chat`/`agent-chat`) with
cursor, newest at bottom. (2) Kinds render reasonably: user, bot/post, inline event
lines, dividers, simple steps; unknown kinds render a safe fallback and never crash.
(3) Bot/post text renders **basic Markdown**: headings, bold, italic, inline code,
fenced code, bullet/numbered lists, block quotes, links (open externally). Tables/
images/charts/forms are out of scope → plain text. (4) Live updates append streamed/
updated replies (feed events + fallback poll). (5) Scrolling up loads older history
pages. (6) A failed load shows an inline error and can be retried.

**US-6 — Send a message.** Type and send a message to a bot or group. Acceptance:
(1) Composer at the bottom accepts multiline text; Send disabled while empty. (2) Sending
shows immediately (optimistic), reconciles with server transcript; on failure shows
failed state and can retry. (3) Bot `send` and room `room-send` route to correct endpoints
with the mobile app's params. (4) Agent with all Sessions archived: create a session via
`agent-session` first. (5) Enter-to-send vs newline configurable, consistent with desktop
`prefs.enterToSend`.

**US-7 — Manage paired computers.** See paired computers, switch the active one, remove
one. Acceptance: (1) Settings lists saved computers with names and active marker.
(2) Selecting a computer makes it active and (re)connects. (3) Removing deletes it
locally; if active, fall back to another or the Pair screen. (4) At least one computer
with a valid identity is required to enter the main UI.

**US-8 — Basic settings & appearance.** Small settings surface for theme, language,
computer management. Acceptance: (1) Theme Light/Dark/Follow system; applies live.
(2) Language 简体中文 / English; UI strings switch. (3) Enter-to-send toggle. (4) Entry to
computer management (US-7) and an About line (app version + connected computer
name/version from `hello`).

## Requirements

**Functional Requirements**

| ID | Requirement | Traces |
|----|-------------|--------|
| FR-01 | Parse/validate `dsbot://pair?` URIs (v=1; server ws/wss; `deviceIdFor(hostKey)===hostDeviceId`). | US-1, US-2 |
| FR-02 | Generate/persist a device X25519 identity + access token on first launch in secure storage; derive `deviceId`. | US-1, C-3 |
| FR-03 | Persist paired-computer list (server, hostDeviceId, hostKey, name, addedAt) + active id; add/switch/remove/legacy-migrate. | US-1, US-7 |
| FR-04 | Relay control transport over WebSocket (hello/hello.ack/connect.*/relay/secure.handshake/ping/pong/error) per `frames.ts`: frame-size limits, base64url ciphertext, counters, watchdog/probe. | US-3, C-1 |
| FR-05 | Noise IK initiator handshake (X25519+ChaCha20-Poly1305+SHA-256) with prologue `DS-BOT-LINK\0v=1\0connection=…`; verify remote static == paired `hostKey`. | US-3, C-1, C-2 |
| FR-06 | Secure message codec: plaintext fragmentation (magic `DSBF`, header, messageId/index/total/length) before encryption; reassembly after decryption; enforce limits/TTL. | US-3, C-1 |
| FR-07 | RPC client: send `rpc.request`, correlate `rpc.response`/`rpc.error`, dispatch `event`; timeouts, abort, close. | US-3, C-1 |
| FR-08 | Wrap endpoints: `hello`, `state`, `notices`, `avatar`, `chat`/`room-chat`/`agent-chat`, `send`/`room-send`, `agent-session`; parse `BotResult<T>`. | US-3..US-6 |
| FR-09 | Team state: merge `state` snapshots honoring `revision`/`liveKey` monotonicity; optimistic writes for sends; re-read on failure. | US-4, US-5, US-6 |
| FR-10 | Fetch profile-photo refs via `avatar` on demand, cache by ref, fill into rows. | US-4 |
| FR-11 | Chat rendering: map `ChatItem` kinds to UI, render basic Markdown, group `steps`, show event/divider lines; text-only send. | US-5, US-6 |
| FR-12 | Optimistic outbox: show sent messages immediately, reconcile with transcript, mark failed with retry. | US-6 |
| FR-13 | Live freshness: feed events (`revision`,`live`,`notice`) trigger refresh; fallback poll ~15s foreground; probe on resume. | US-3, US-5 |
| FR-14 | Navigation shell: Pair screen (unpaired) ↔ main app (team list/drawer + conversation view); route bot/room/agent. | US-1, US-4, US-5 |
| FR-15 | Settings: theme, language, enter-to-send, computer management, about; persist locally. | US-7, US-8 |
| FR-16 | Error/status surfaces: rejected pairing, host offline, server unreachable, too-old host, offline calls. | US-3, US-7 |
| FR-17 | Graceful unsupported state when key agreement is unavailable (lightweight wearable) instead of crash. | C-2 |

**Non-Functional Requirements**

- **NFR-1 Interop:** Handshake/RPC interoperate with the real `link/` host and Relay.
  Crypto outputs (X25519 pubkey, base64url, `d-<first16 of sha256(pubkey)>`) match exactly.
- **NFR-2 Security:** Private keys never leave secure storage; pairing code only inside
  the encrypted handshake; constant-time compares for keys/codes; no secret logging.
- **NFR-3 Resilience:** Reconnect on drop; watchdog/probe detect half-open sockets; no
  unhandled exceptions on malformed frames (close channel, surface error).
- **NFR-4 Performance:** Responsive with hundreds of messages; lazy/cached avatars; no
  main-thread blocking crypto.
- **NFR-5 ArkTS compliance:** Passes `arkts_check` and `devecocli build`; no forbidden syntax.
- **NFR-6 UX baseline:** Light/Dark; safe-area aware; keyboard-avoiding composer;
  empty/loading/error states; touch targets ≥ 44vp.

**Interface Contracts (summary; detail in plan)**

- **Pairing URI:** `dsbot://pair?v=1&server=<ws|wss>&host=<id>&key=<b64url>&code=<code>&name=<name>`.
- **Hello:** `{ api, capabilities, boot, seq }`; `api===null` ⇒ host too old.
- **State:** `state { since, avatars:'ref', live }` ⇒ `TeamState` (bots, rooms, agents, prefs, revision, liveKey…).
- **Chat reads:** `chat {botId, cursor?, steps?}`, `room-chat {roomId, …}`, `agent-chat {agentId, …}` ⇒ `{ sessionId, items, cursor }`.
- **Sends:** `send {botId, text}`, `room-send {roomId, text}`, `agent-session {agentId}` ⇒ `{ sessionId }`.
- **Avatar:** `avatar {botId|roomId}` ⇒ `{ ref, image }`.
- **Events:** `{ event:'revision'|'live'|'notice', data }` drive refreshes.

Authoritative byte-level contract: `link/src/frames.ts`, `noise.ts`, `keys.ts`,
`relay-transport.ts`, `secure-transport.ts`, `rpc-client.ts`, `mobile/src/connection.ts`.

## Success Criteria

1. On a HarmonyOS phone, a user pairs by QR (and pasted link) to a real computer and
   stays connected with a valid Noise IK channel.
2. Team list matches the desktop's bots/rooms/agents and updates live.
3. Opening a bot and a group chat shows history and renders basic Markdown text.
4. Sending a message appears immediately; the bot/group receives and replies; the reply
   streams in live.
5. Reconnect after network loss restores state without manual restart.
6. `arkts_check` and `devecocli build` pass.

## Assumptions

- **A-1:** The computer runs a DS Bot whose `hello.api` is a number (not null).
- **A-2:** Profile photos may be by ref; if `avatar` returns only inline images on some
  hosts, that path is handled as a graceful fallback.
- **A-3:** Basic Markdown only; advanced blocks (tables, charts, forms, documents, inline
  "views") degrade to plain text in MVP.
- **A-4:** MVP composer is **text-only** (photo attach deferred).
- **A-5:** `bundleName` may stay `com.example.ds_bot` for MVP; renaming is a release task.
- **A-6:** "Include wearables" = installs + graceful behavior; full wearable UI not in MVP.

## Open Questions

- **Q-1:** Is text-only send acceptable for MVP, or must photo attach-and-upload ship in
  the first version? (Spec assumes text-only.)
- **Q-2:** Must the app support HarmonyOS "lightweight wearable" at all, given key
  agreement is unavailable there, or is phone/tablet (full) + wearable (graceful only)
  sufficient?
- **Q-3:** Preferred final `bundleName` / app label for release (currently `com.example.ds_bot` / `DS_Bot`)?
- **Q-4:** Should the MVP include the NeedsYou inbox read-only, or fully defer all
  approvals/questions to a later version?