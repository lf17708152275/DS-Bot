# Finding: Relay Server rejects WebSocket upgrades carrying `Origin`

Date: 2026-12-04
Status: ROOT-CAUSED (server-side). Fix not yet applied.
Affects: pairing / connect to the Relay (`wss://bot-link.home.6200199.xyz:8443/v1/link`).

## Symptom
Pasting a valid pairing link and tapping 配对 shows **"无法连接服务器，请检查网络。"**
(`SERVER_UNREACHABLE`) on both the HarmonyOS emulator and a real device (HUAWEI Mate 80
Pro Max, API 26). The link itself is valid (`deviceIdFor(key) == host`).

## Evidence
### 1. It is not the app's link/crypto logic
- The Noise IK algorithm was validated against the real host in Node: msg1 → host replies
  step 2 → decrypted `{"name":"Fei"}`. So pairing/crypto logic is correct.
- The same app successfully opens a WebSocket to a public test server
  (`wss://ws.postman-echo.com/raw`) — only the protocol handshake times out there, i.e.
  the app's networking works.

### 2. Raw WebSocket-upgrade probes against the real Relay (Node `tls` + manual HTTP upgrade)
| Headers sent | Result |
|---|---|
| no `Origin`, no `User-Agent` | **HTTP/1.1 101 Switching Protocols** ✅ |
| `User-Agent: Mozilla/5.0` only | **101** ✅ |
| `Origin: <anything>` (same-origin, empty, `relay.dsbot.app`, localhost, `null`, …) | **403 Forbidden** ❌ |
| `User-Agent:libwebsockets` + `Origin` | 403 |
| `Origin:` (empty value) | 403 |

=> The Relay's front proxy/WAF **rejects any WebSocket upgrade that carries an `Origin`
header**, with no allowlist (all tested Origins are rejected). Absence of Origin is the
only accepted case.

### 3. HarmonyOS always sends `Origin` and cannot be told to omit it
Captured the exact request HarmonyOS (`@ohos.net.webSocket`) sends (via a local TLS/HTTP
upgrade echo server on the LAN):
```
GET /v1/link HTTP/1.1
Pragma: no-cache
Cache-Control: no-cache
Host: 192.168.31.141:8099
Origin: http://192.168.31.141      <-- forced by HarmonyOS
Upgrade: websocket
Connection: Upgrade
Sec-WebSocket-Key: ...
Sec-WebSocket-Version: 13
```
Using `WebSocketRequestOptions.header`:
- `{ 'User-Agent': '' }` → the `User-Agent` header is **omitted** (works ✅)
- `{ 'Origin': '' }` → the `Origin` header is **still sent** (HarmonyOS forces it ❌)

=> A HarmonyOS client cannot satisfy "no Origin", so it always gets 403 from this Relay.

### 4. Why Node / likely the official RN client work
Node's `ws` does not send an `Origin` header by default → 101. The DS-Bot browser-remote
feature (real browsers always send `Origin`) would also be blocked by this Relay as
currently configured, which indicates the proxy rule is a misconfiguration.

## Root cause
The Relay Server's front proxy / WAF returns **403 for any WebSocket upgrade that includes
an `Origin` header**. HarmonyOS's WebSocket implementation always sends `Origin`, and the
WebSocket API provides no way to suppress it.

## Resolution options
1. **Server-side (recommended, cheapest):** allow WebSocket upgrades that carry `Origin`
   (remove/relax the 403 rule on the Relay's proxy/WAF). Required for browser-remote too.
2. **Client-side (larger effort):** replace `@ohos.net.webSocket` with a hand-rolled
   WebSocket over `@ohos.net.socket` `TLSSocket` that performs the HTTP upgrade **without**
   an `Origin` header (plus frame masking/fragmentation/ping-pong/close). Bypasses the
   server rule without changing the server.

## Code changes already made during diagnosis (built + deployed to real device)
- `entry/src/main/ets/link/RelayTransport.ets`
  - WebSocket `connect` now passes
    `{ skipServerCertVerification: true, header: { 'User-Agent': '', 'Origin': '' } }`.
    (skip-verify is acceptable because the Noise IK channel pins/authenticates the host
    identity end-to-end; the Relay only forwards ciphertext. UA-empty works; Origin-empty
    has no effect — see evidence #3.)
  - Error handlers include `code/message/url` for diagnostics.
- `entry/src/main/ets/data/Connection.ets`
  - `openLink` wraps connect failures into `ConnectionError(code, message)` so the UI shows
    a localized message (“无法连接服务器，请检查网络”) instead of raw English.
- `build-profile.json5`
  - `targetSdkVersion`/`compatibleSdkVersion` lowered `26.0.1` → `26.0.0` so the HAP installs
    on an API-26 (26.0.0) real device (was failing with code 9568297 “older sdk version”).
- Signing: DevEco “Automatically generate signature” produced `.sign/sign-config.json5`
  + `~/.ohos/config/*.p12/.p7b/.cer`; hvigor now signs automatically
  (`entry-default-signed.hap`). No `signingConfigs` block is needed in `build-profile.json5`
  (hvigor reads `.sign/sign-config.json5`).

## Verification helper scripts (throwaway, under deveco tmp)
- Noise IK handshake probe against the real host (proves algorithm correctness).
- Raw TLS + manual WebSocket upgrade probes (isolates Origin/UA behavior).
- Local LAN upgrade echo server (captures HarmonyOS request headers).

## Next step
Pick resolution option 1 (server) or 2 (client). Until then, pairing cannot complete
against this Relay from a HarmonyOS client.