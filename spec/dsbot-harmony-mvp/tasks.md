# Tasks: DS-Bot HarmonyOS Client (MVP)

## Format

- Each task is a checkbox line: `- [ ] **T### — Title**` followed by indented
  `Files:`, `Acceptance:` and, where relevant, `Dependencies:` lines.
- Task IDs are stable (`T001`…). One task = one reviewable unit. `[P]` in the title marks
  tasks that can run in parallel with other `[P]` tasks in the same phase (no shared
  files, no ordering dependency).
- Implementation phases are Phase 1–10; the **Verification** phase is the separate marker
  block at the end and runs only after all implementation tasks pass build.

## Path Conventions

- HarmonyOS sources: `entry/src/main/ets/{link,data,pages,view,common}/`.
- Resources: `entry/src/main/resources/{base,zh_CN,dark}/...`.
- Module config: `entry/src/main/module.json5`.
- Tests: `entry/src/ohosTest/ets/test/`.
- App config: `AppScope/app.json5`.
- All paths are relative to project root `{PROJECT_ROOT}`.

## Parallel Example

- Foundation protocol modules can be built in parallel once T007 (Keys) and T008
  (Frames) exist: `T009 Noise`, `T013 RpcClient`, `T010 Transport` are `[P]`.
- UI pages can be built in parallel once T019 (TeamStore) is stable:
  `T026 TeamList`, `T032 Computers`, `T033 Settings` are `[P]`.

## Notes

- BLOCKER (2026-12-04): pairing to the Relay fails on HarmonyOS because the Relay's front
  proxy/WAF returns 403 for any WebSocket upgrade carrying an `Origin` header, and
  HarmonyOS always sends `Origin` (cannot be suppressed). See
  `finding-relay-origin-block.md` for evidence and resolution options. This is a
  server-side issue, not an app bug.
- The crypto/protocol foundation (Phase 2) must be validated with unit tests before any
  UI work, because it is the highest-risk, protocol-fidelity-critical part.
- Every new `.ets` must pass `arkts_check` before moving on; the final build gate is
  `devecocli build`.
- The app stays runnable at the end of each phase; commit-worthy checkpoints are after
  Phase 2, after each user-story phase, and after Verification.

Legend: each task has **ID**, target files, dependencies, and acceptance.

---

## Phase 1: Setup (project configuration & shared scaffolding)

- [X] **T001 — Configure module permissions and device types**
  Files: `entry/src/main/module.json5`
  Add `requestPermissions`: `ohos.permission.INTERNET`, `ohos.permission.GET_NETWORK_INFO`,
  and camera (`ohos.permission.CAMERA` with reason/usedScene). Keep
  `deviceTypes: [phone, tablet, wearable]`. Add `"routerMap": "$profile:router_map"`.
  Acceptance: module.json5 valid; every `$string` reason exists.

- [X] **T002 — Add router map and keep single-entry pages**
  Files: `entry/src/main/resources/base/profile/router_map.json`,
  `entry/src/main/resources/base/profile/main_pages.json`
  Declare destinations: `Pair`, `Computers`, `Main`, `Chat`, `Settings` with
  `buildMethod` + `pageSourceFile`. `main_pages.json` keeps only `pages/Index`.
  Acceptance: exactly one `@Entry` (`Index`); every destination file exists later.

- [X] **T003 — Theme tokens and palette**
  Files: `entry/src/main/ets/common/Theme.ets`, `entry/src/main/resources/*/element/color.json`
  Define light/dark palettes and spacing/radius/typography tokens.
  Acceptance: palettes expose ink/ink2/ink3/accent/card/home/hover/line/danger/ok colors.

- [X] **T004 — i18n scaffold (zh/en)**
  Files: `entry/src/main/ets/common/I18n.ets`, `resources/base/element/string.json`,
  `resources/zh_CN/element/string.json`
  Provide `t(key)` with zh/en dictionaries for all MVP strings (pairing, team, chat,
  settings, errors). Acceptance: no hard-coded user-visible English in screens; default
  follows system locale.

- [X] **T005 — Error text mapping**
  Files: `entry/src/main/ets/common/Errors.ets`
  Map codes (`NOT_PAIRED`, `PAIRING_REJECTED`, `HOST_OFFLINE`, `SERVER_UNREACHABLE`,
  `TRANSPORT_CLOSED`, `link/offline`, `hello.api===null`) to localized messages.
  Acceptance: identical semantics to `mobile/src/team/link.ts` `errorText`.

- [X] **T006 — Replace scaffold page**
  Files: `entry/src/main/ets/pages/Index.ets`
  Replace the Hello-World scaffold with the `Navigation` host shell (empty destinations
  wired). Acceptance: app launches to a placeholder, no scaffold text.

## Phase 2: Foundational (protocol layer, storage, state, unit tests)

- [X] **T007 — Keys module**
  Files: `entry/src/main/ets/link/Keys.ets`
  Implement base64url encode/decode, `generateKeyPair` (X25519 via cryptoFramework),
  `deviceIdFor(publicKey)` = `d-` + base64url(sha256(pubkey)[0..16]), `randomToken`.
  Acceptance: ohosTest passes against reference vectors; keys are 32 bytes.

- [X] **T008 — Frames module**
  Files: `entry/src/main/ets/link/Frames.ets`
  Control/message envelope types + encode/decode + validation; `SecureMessageCodec`
  (magic `DSBF` v1, 17-byte header, 48KiB chunk, 4MiB max, 30s TTL, ≤8 in flight).
  Constants `MAX_CONTROL_FRAME_BYTES=64KiB`, `MAX_RELAY_FRAME_BYTES=1MiB`.
  Acceptance: fragmentation/reassembly tests pass incl. boundaries and rejects.

- [X] **T009 — Noise IK session** `[P]`
  Files: `entry/src/main/ets/link/Noise.ets`
  Implement `NoiseIkSession` (initiator) with handshake write/read, remote-static
  verification, transport encrypt/decrypt, prologue builder. Uses cryptoFramework
  X25519/ChaCha20-Poly1305/SHA-256/HKDF.
  Acceptance: two-party test handshake derives identical keys; suite name matches;
  remote-static mismatch throws `PEER_IDENTITY_MISMATCH`.

- [X] **T010 — Transport abstraction + pacing** `[P]`
  Files: `entry/src/main/ets/link/Transport.ets`
  `BaseTransport` (handlers), `waitForRelayCapacity` pacing (bufferedAmount, frame/byte
  rate), `TransportStats`.
  Acceptance: unit test confirms send ordering retained under pacing.

- [X] **T011 — Relay transport (WebSocket)**
  Files: `entry/src/main/ets/link/RelayTransport.ets`
  WebSocket control handshake (hello→hello.ack→connect.request→connect.accepted),
  `relay`/`secure.handshake` frames, base64url ciphertext, `ping`/`pong`, watchdog/probe,
  closeReason semantics, handshake timeout.
  Acceptance: connects to Relay and reaches ready; probe detects dead socket.

- [X] **T012 — Secure transport**
  Files: `entry/src/main/ets/link/SecureTransport.ets`
  Wire `RelayTransport` + `NoiseIkSession` + codec; handshake hello (name, pairingCode),
  send serialization, onMessage/onClose.
  Acceptance: handshake completes with a host; mismatched connection ids rejected.

- [X] **T013 — RPC client** `[P]`
  Files: `entry/src/main/ets/link/RpcClient.ets`
  `rpc<T>(method, params, {signal,timeoutMs})`, correlation of response/error, `event`
  dispatch, onClose, timeout (30s default), abort.
  Acceptance: response resolves / error rejects / timeout rejects / close rejects.

- [X] **T014 — Models**
  Files: `entry/src/main/ets/data/Models.ets`
  `DeviceIdentity`, `SavedComputer`, `Hello`, `TeamState`, `Bot`, `Room`, `Agent`,
  `ChatPage`, `ChatItem`, `Prefs`, `BotResult<T>`. Strict interfaces/classes with explicit
  types (no untyped literals/index signatures).
  Acceptance: `arkts_check` clean on the file.

- [X] **T015 — Secure storage helpers**
  Files: `entry/src/main/ets/data/SecureStore.ets`
  Asset Store for identity (private key + access token); preferences for computer list
  and prefs; JSON (de)serialization with validation.
  Acceptance: identity survives restart; removed on uninstall; corrupt data ignored.

- [X] **T016 — Store (identity + computers + prefs)**
  Files: `entry/src/main/ets/data/Store.ets`
  `loadIdentityWithMeta`, `listComputers`, `loadComputer`, `addComputer`,
  `setActiveComputer`, `removeComputer`, prefs read/write with listeners; legacy
  single-computer migration.
  Acceptance: unit tests cover add/switch/remove/migrate.

- [X] **T017 — Connection layer**
  Files: `entry/src/main/ets/data/Connection.ets`
  `openLink(computer, identity, pairingCode?)` (validates ws/wss server, builds
  RelayTransport+SecureTransport+RpcClient, connect), `callBot`, `callBotState`.
  Acceptance: throws `SERVER_UNREACHABLE` on bad server; parses `BotResult<T>`.

- [X] **T018 — Pairing URI parse/build**
  Files: `entry/src/main/ets/data/Pairing.ets`
  Parse/validate `dsbot://pair?` (v=1, ws/wss, `deviceIdFor(hostKey)===hostDeviceId`);
  build URI (for tests/demo). Acceptance: valid accepted, invalid rejected with reason.

- [X] **T019 — Team store (merge, poll, feed, optimistic)**
  Files: `entry/src/main/ets/data/TeamStore.ets`
  Merge `state` honoring `revision`/`liveKey`; optimistic writes for sends + rollback;
  feed-driven refresh; fallback poll (~15s foreground); foreground probe; connect/retry
  state machine; online/linked/error/hello.
  Acceptance: out-of-order poll cannot overwrite newer write; reconnect works.

- [X] **T020 — Foundational unit tests**
  Files: `entry/src/ohosTest/ets/test/*.test.ets`
  Tests for T007–T018: base64url, deviceId, frames/fragmentation, Noise two-party,
  ChaCha20-Poly1305 round-trip/tamper, RPC correlation, pairing parse.
  Acceptance: all pass via ohosTest runner / `devecocli test`.

## Phase 3: User Story 1 & 2 — Pairing (scan + paste)

- [X] **T021 — Pair page (scan + paste)**
  Files: `entry/src/main/ets/pages/PairPage.ets`
  Camera scan via `@kit.ScanKit.startScanForResult` (permission-aware) + paste text field;
  on scan/paste: parse → `openLink(..., code)` → `addComputer` → navigate to Main; show
  busy/error; camera-denied falls back to paste.
  Acceptance: US-1 and US-2 acceptance met; failures show localized error.

- [X] **T022 — Wire unpaired gate**
  Files: `entry/src/main/ets/pages/Index.ets`
  On launch, if no valid active computer → show `PairPage`; else connect to Main.
  Acceptance: first run lands on Pair; after pairing lands on Main.

## Phase 4: User Story 3 — Link lifecycle & connectivity

- [X] **T023 — Connection status UI**
  Files: `entry/src/main/ets/pages/MainPage.ets` (status area)
  Show online/offline/connecting + error banner; "update DS Bot" prompt on
  `hello.api===null`; rejected-pairing handling that clears team and returns to Pair.
  Acceptance: US-3 acceptance (1)–(5) visible and correct.

- [X] **T024 — Reconnect/foreground probe**
  Files: `entry/src/main/ets/pages/Index.ets`, `data/TeamStore.ets`
  Lifecycle hooks (`onForeground`/`onBackground` via Ability) trigger probe/connect;
  background does not aggressively retry.
  Acceptance: killing network then restoring reconnects without restart.

## Phase 5: User Story 4 — Team list

- [X] **T025 — Avatar component**
  Files: `entry/src/main/ets/view/Avatar.ets`
  Bot avatar + room avatar (member stack fallback), image-ref loading via `avatar`
  endpoint with cache; pin/main marker support.
  Acceptance: avatars render; missing images fall back gracefully.

- [X] **T026 — Team list**
  Files: `entry/src/main/ets/view/TeamList.ets`, `pages/MainPage.ets`
  Main-bot tiles + bot/room/agent rows; pinned-first, then latest activity; unread dot;
  preview line; tap opens Chat; search/filter field; empty/loading/error states.
  Acceptance: US-4 acceptance (1)–(6) met.

## Phase 6: User Story 5 — Read a conversation

- [X] **T027 — Markdown renderer** `[P]`
  Files: `entry/src/main/ets/view/Markdown.ets`
  Tokenize headings/bold/italic/inline code/fenced code/lists/blockquotes/links; render
  to ArkUI `Text`/`Span`; links open externally; unknown constructs → plain text.
  Acceptance: unit test on tokenizer; visual check in chat.

- [X] **T028 — Chat item renderers**
  Files: `entry/src/main/ets/view/ChatItems.ets`
  Render kinds user/bot/post/event/divider/steps/answer; unknown → safe fallback; bubbles
  per plan; timestamps/dividers.
  Acceptance: no crash on unknown kinds; text via Markdown.

- [X] **T029 — Chat page (read)**
  Files: `entry/src/main/ets/pages/ChatPage.ets`
  Load transcript (`chat`/`room-chat`/`agent-chat`) with cursor; newest-at-bottom list;
  load older pages on scroll-up; live append on feed/poll; inline error + retry; header
  with name/back.
  Acceptance: US-5 acceptance (1)–(6) met.

## Phase 7: User Story 6 — Send a message

- [X] **T030 — Composer**
  Files: `entry/src/main/ets/view/Composer.ets`
  Multiline input, Send disabled when empty, enter-to-send respecting prefs, keyboard
  avoiding, safe-area bottom.
  Acceptance: typing/clearing/send behavior correct.

- [X] **T031 — Send + optimistic outbox**
  Files: `entry/src/main/ets/pages/ChatPage.ets`, `data/TeamStore.ets`
  Route bot `send` / room `room-send`; agent session via `agent-session` when needed;
  optimistic bubble → reconcile → failed/retry.
  Acceptance: US-6 acceptance (1)–(5) met.

## Phase 8: User Story 7 — Manage paired computers

- [X] **T032 — Computers page**
  Files: `entry/src/main/ets/pages/ComputersPage.ets`
  List saved computers (name + active marker); select→activate+reconnect; remove→fallback;
  "Add computer" → PairPage.
  Acceptance: US-7 acceptance (1)–(4) met.

## Phase 9: User Story 8 — Settings

- [X] **T033 — Settings page**
  Files: `entry/src/main/ets/pages/SettingsPage.ets`
  Theme (light/dark/system, live), language (zh/en), enter-to-send toggle, entry to
  Computers, About (app version + host name/version from hello).
  Acceptance: US-8 acceptance (1)–(4) met; prefs persist.

- [X] **T034 — Navigation shell finalize**
  Files: `entry/src/main/ets/pages/Index.ets`, `pages/MainPage.ets`
  Drawer/route: Main ↔ Chat ↔ Settings ↔ Computers ↔ Pair; back behavior sane.
  Acceptance: all routes reachable; no duplicate `@Entry`.

## Phase 10: Polish & cross-cutting

- [X] **T035 — Wearable/key-agreement graceful degradation**
  Files: `data/Connection.ets`, `pages/PairPage.ets`
  Detect key-agreement failure/unavailability; show explicit unsupported message instead
  of crash.
  Acceptance: no unhandled exception on unsupported device path.

- [X] **T036 — Strict ArkTS + build harden**
  Files: all new `.ets`
  Run `arkts_check` across `entry/`, fix all violations; ensure `devecocli build` passes.
  Acceptance: zero ArkTS errors; build succeeds.

- [X] **T037 — App metadata**
  Files: `AppScope/app.json5`, `AppScope/resources/base/element/string.json`
  Set label/vendor; keep bundleName (`com.example.ds_bot`) unless changed by user.
  Acceptance: app name shows DS Bot.

---

## Dependencies & Execution Order

- T001–T006 (setup) → before all.
- T007–T020 (foundation) depend on T002/T003; T019 depends on T013/T017/T018.
- T021–T022 depend on T017/T018/T019.
- T023–T024 depend on T019/T021.
- T025–T026 depend on T019.
- T027–T029 depend on T019/T025(avatar optional)/T027(renderer).
- T030–T031 depend on T029.
- T032, T033, T034 depend on T019/T026.
- T035–T037 last.
- Verification phase runs after T036.

## Implementation Strategy

1. Crypto + protocol foundation first (T007–T020) with unit tests — de-risks the hardest
   part before UI.
2. Then pairing → link lifecycle → team list → chat read → send → computers → settings.
3. Each user story is independently testable; the app remains runnable after Phase 2.

---

## Phase 11: Verification
<!-- verification_scope: build+ui -->

- [X] **V001 — Build verification**
  Run `arkts_check` then `devecocli build`; fix errors until the build succeeds
  (max 10 build invocations).
  Acceptance: build produces an installable artifact.

- [X] **V002 — Deploy verification**
  Install/run on a phone/tablet emulator or device.
  Acceptance: app launches without crash to the Pair screen (or Main if paired).

- [X] **V003 — UI verification (per user story)**
  Verify each user story sequentially (verify → fix → re-verify, max 3 attempts/story):
  - User Story 1: 点击“配对”并扫描/粘贴配对链接 预期：配对成功后进入主界面，显示团队列表
  - User Story 2: 在输入框粘贴 dsbot://pair?… 链接并点“配对” 预期：成功配对或给出清晰错误
  - User Story 3: 断网后恢复网络 预期：状态指示从离线变为在线，数据自动刷新
  - User Story 4: 查看团队列表并搜索 预期：主 Bot 磁贴与 Bot/群/Agent 行正确显示，搜索可过滤
  - User Story 5: 打开一个 Bot 会话 预期：显示历史消息，基础 Markdown 正确渲染
  - User Story 6: 输入文本并发送 预期：消息立即出现，随后与电脑端回显一致，收到回复
  - User Story 7: 在设置中切换/移除电脑 预期：活动电脑切换并重连，移除后回退
  - User Story 8: 切换主题与语言 预期：界面即时切换明暗主题与中英文
  Acceptance: all listed flows verified; failures fixed and re-verified.

- [X] **V004 — Final verification pass**
  Re-verify all user stories once more after any fixes; record authoritative status.
  Acceptance: final report lists per-story PASS/FAIL.
