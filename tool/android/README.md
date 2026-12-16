# FlClash RE for Android

- **EasyTier** lives under Advanced Settings → Mesh Networks. Enter the existing
  EasyTier network name, secret, and the URL of a reachable peer. FlClash starts
  and stops the node with its Android service. Add the authenticated local
  SOCKS5 proxy to your local proxies, then use it in a group or route rules to
  it. The outbound supports TCP. Its listener binds to `127.0.0.1:17890`.
- **Zashboard** opens from Advanced Settings. Enable External Controller in
  General and start FlClash first. The APK contains the panel and uses Concord's
  local Clash-compatible API on port 9090.

The `android-re` branch builds one arm64-v8a APK with the application ID
`com.follow.clash.re`. The Actions run summary links to the APK in a Release.
Set `KEYSTORE` (base64-encoded), `KEY_ALIAS`, `STORE_PASSWORD`, and
`KEY_PASSWORD` as repository Actions secrets to use the same signing key for
updates. A build without those secrets uses the runner's debug key.

The EasyTier library is LGPL-3.0. The build uses
[EasyTier source at f7d6fc8](https://github.com/EasyTier/EasyTier/tree/f7d6fc8787a89407ea69a82c8570928bce96fc5f),
with the source changes in [easytier.patch](easytier.patch) and the Android
socket protection bridge in [easytier-jni.rs](easytier-jni.rs). The APK also
includes the MIT-licensed [Zashboard v3.30.0](https://github.com/Zephyruso/zashboard/tree/v3.30.0).
