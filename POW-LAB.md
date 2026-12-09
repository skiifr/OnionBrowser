# Onion PoW Lab (experimental, not an official Onion Browser release)

This isolated build tests the hypothesis that C Tor builds lacking Equi-X support may experience compatibility problems with PoW-enabled onion services. It does not disable service protections: it implements Tor's standard client puzzles.

- Upstream browser branch: 3.X.
- Tor.framework pinned to 409.18.1 commit f5f5d972f815373c3d0cfded8493fbf419688e3a, C Tor 0.4.9.18.
- Builds device arm64 only, using the upstream build functions with --enable-gpl.
- Links a local Swift package, verifies Equi-X/HashX symbols and checks final executable link map.
- Uses the supported HashX interpreter (CompiledProofOfWorkHash=0) and disables the Apple ARM64 HashX code generator at compile time. No browser JIT or additional privileges. A device-target Equi-X executable link probe runs before browser compilation; this is not a device execution test.
- Uses a distinct app identifier and name. Intended for built-in Tor, not external Orbot.
- Retains SafeLogging and upstream browser security settings. Set the browser to its safest setting before testing.

The automatic pipeline uses macos-26-intel with Xcode 26.6; the Xcode 27 pipeline is manual-only. Native build results and pinned Swift package downloads are cached separately. Run the complete script locally on a compatible Mac with `bash build-util/build-pow-ipa.sh`. Output is an unsigned IPA plus hashes, build evidence and corresponding source archive. Signing is intentionally outside CI. SideInstaller must support signing the IPA and provisioning it for the device. Never enter Apple credentials into GitHub or share them in chat. No guarantee of installation, anonymity or access to any particular service. Device testing (including a known-good onion, authorized PoW test service and leak checks) is required before relying on it. Do not publish a binary until license and corresponding-source obligations are reviewed.

References: https://onionservices.torproject.org/technology/security/pow/ and https://github.com/iCepa/Tor.framework/tree/409.18.1 .

## Runtime diagnostics

Settings → PoW Lab → Diagnostics / Debug Mode. Off by default; enable, reproduce, return, copy or export. Bounded 1,200-entry in-memory capture; disable clears. Captures sanitized Tor HS_DESC, CIRC, STREAM, classified log messages, PoW effort when exposed, and main-frame HTTP status, redirects and navigation errors. No raw URLs, relay identities, cookies or request bodies. Does not expose raw SOCKS reply bytes or precise solver duration. Built-in Tor only; no automatic upload. The unsigned release keeps system Lockdown Mode enforced when it cannot be disabled without Apple's browser entitlement.

## Privacy variant

The POW_LAB build uses built-in Tor exclusively on iOS 17+, disables Orbot onboarding and request fallback, unified app logging and optional local diagnostics capture, live search suggestions, Nextcloud sync and automatic favicon downloads, and returns no bookmark/tab entities from Apple App Intents queries. Existing local app lock, Tor SafeLogging, bridge support, proxy checks and browser security settings remain. No claim of OS-wide anonymity, zero Apple telemetry or a complete dependency/network audit is made. Apple signing and WebKit remain required. User-initiated links and export actions remain available.

## Settings stability pass

Security preset and switch edits now update the model and controls as a single guarded transaction. Custom changes require one confirmation; cancel restores the committed UI. App-lock changes no longer detach the form delegate. No-op host saves avoid needless tab reloads; changed site UA is applied before refresh. WebView progress observers and refresh targets are explicitly removed. Storage and search-engine selection guard stale indices; deleted search engines fall back safely. The build parses affected Swift sources before native work. These are source-level fixes; real-device crash reproduction and regression tests are still required.
