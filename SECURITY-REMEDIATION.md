# Security remediation — source-only first pass

Baseline: 9f557fc09844f0d79589acc2e7b123842e4637fe

This branch targets a personal iOS 27+ build. No IPA build or device test is authorized. First pass: neutral unsigned bundle identifier (new installation/signing profile required), opaque per-scene cover, restoration disabled, legacy credential suppression, no link previews or TLS error overrides, file-sharing disabled, manual-only IPA workflows and public diagnostic artifact suppression. Deployment target override requires a verified iOS 27 SDK. Upstream source/license preserved.

Outstanding: serialized Tor lifecycle, proxy generation/invalidation, independent on-device PoW known-answer tests, storage cleanup, native session fail-closed, download lifecycle, ATS compatibility, TLS/auth and permission UI coherence, native cache provenance, Apple OS/PCM bypass testing, fingerprint/stream isolation, dependency probes and device tests. No claim of anonymity or complete remediation.

## Networking pass

Bootstrap circuit completion has a lock-protected one-shot result, 120-second circuit-wait deadline, cancellation and stop completion; concurrent start is rejected. Controller identity and loopback/nonzero port are checked before publishing. Explicit allowFailover=false for WebKit and native sessions. Hardened tab setup and navigation require iOS 27 and ready Tor. Existing visible tabs are retired before stop disconnects the old listener. Shared ephemeral website store preserves same-session cookies; legacy persistent store deletion is awaited before showing browser. Stale navigation response/action callbacks are rejected. Bridge reset errors propagate; bridge changes in bootstrap UI stop and require retry. Full lifecycle and native session cancellation/endpoint replacement remain unverified; a stale subresource or OS bypass cannot be ruled out by static source. Do not claim release clearance.

## Native networking and lifecycle pass

Native session creation now throws on unavailable built-in Tor instead of using port zero, explicitly denies failover, and registers sessions for cancellation before the listener is stopped. Updated identified native download, autocomplete, bookmark and sync call sites. Hardened autocomplete exits without networking. Main-actor start/stop/update and generation checks reject stale startup completion. Automatic dependency IP-status callback no longer mutates active Tor configuration in POW_LAB; bridge changes from circuit UI stop and display bootstrap UI. Tab navigation stop, UA assignment and load run in one synchronous UI step. These are source changes, not device validation. Review full call graph and typecheck on a supported SDK; test native download invalidation and subresource termination on real device. ATS remains broad pending cleartext onion-download compatibility assessment.

## Follow-up source review

Corrected conditional-compilation syntax in native-session guard. Bootstrap observer cleanup occurs on the lifecycle owner, stale progress callbacks are dropped, and the already-established circuit state is queried. TLS downgrade prompts cannot approve deprecated TLS in the hardened variant, HTTP authentication uses nonpersistent credentials without global credential storage, and the legacy external Orbot authentication dialog is compiled out. Old WebView completion/error callbacks are ignored. Native download session remains cancellable until completion. Legacy UIKit restoration disabled. No full Swift SDK typecheck or device validation yet.

## Source preflight

`python3 build-util/check-hardened-source.py` runs Linux Swift parsing in both flavors, shell/plist checks, and extracts the exact BootstrapWaiter from TorManager.swift for 1,500 standalone success/cancellation/race cases. It is deliberately not an Apple SDK typecheck or IPA build. A dedicated branch-only Ubuntu workflow runs these checks without credentials or artifacts. A local standalone transcription of the gate passed 1,500 cases; the repository workflow must independently confirm the exact current source.

## Download lifetime pass

WebKit downloads now retain and cancel the exact WKDownload, reject stale callbacks, and allocate unique sanitized destination folders. Native download destination uses the same helper. QuickLook teardown detaches delegates and avoids forced unwraps; user-requested sharing supplies local title metadata only. Real-device testing remains necessary; cancellation does not prove OS egress isolation.

## Storage and build integrity pass

Storage deletion has awaited operations. Storage settings and clear-data shortcut wait for WebKit completion before reporting results. The hardened remove-all operation includes every website data type regardless of cookie whitelist. Synchronous lifecycle wrappers still schedule asynchronous deletion; the app cannot guarantee termination cleanup, and pages can repopulate storage during an operation. Session rotation remains pending. Native and Swift build cache reuse removed from the Intel workflow; script rejects native cache-hit flag, requires iOS 27 SDK before any dependency build. Fresh dependency builds still require independent revision and provenance validation. No IPA generated.
