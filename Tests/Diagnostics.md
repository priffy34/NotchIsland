# Diagnostics checks

From the repository on macOS, with the same Swift SDK as the app:

```zsh
setopt extendedglob
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed '/^@main$/d' Main.swift >"$out/App.swift"
swiftc -swift-version 5 -parse-as-library *.swift~Main.swift "$out/App.swift" Tests/DiagnosticsCheck.swift -o "$out/check"
"$out/check"
```

Manual acceptance (use a locally signed app):
- Open Settings → Диагностика, verify all module rows and permission rows appear; return to existing Settings tabs.
- With Yandex Music closed, module reports waiting (or not installed); click reconnect and verify it opens without changing a track. With playback active, reconnect should preserve playback and position.
- Disable Music and verify player and spectrum report disabled, reconnect is unavailable; re-enable using Modules and verify recovery.
- Toggle clipboard monitoring pause, system clipboard permission, accessibility for keyboard/phone modules: verify diagnostic changes and no permission prompt from inspection alone. Restore previous permissions and options.
- With spectrum enabled, distinguish waiting, active analysis, Bluetooth decorative fallback, and permission-check advice. A system audio permission that has not been exercised must remain unverified.
- Save the report via the explicit save dialog; verify schema, module/permission tokens, version only. No account data, paths, identifiers, track names, clipboard items or logs. Cancel save and confirm no output file is created.
