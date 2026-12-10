# Security remediation — source-only first pass

Baseline: 9f557fc09844f0d79589acc2e7b123842e4637fe

This branch targets a personal iOS 27+ build. No IPA build or device test is authorized. First pass: neutral unsigned bundle identifier (new installation/signing profile required), opaque per-scene cover, restoration disabled, legacy credential suppression, no link previews or TLS error overrides, file-sharing disabled, manual-only IPA workflows and public diagnostic artifact suppression. Deployment target override requires a verified iOS 27 SDK. Upstream source/license preserved.

Outstanding: serialized Tor lifecycle, proxy generation/invalidation, independent on-device PoW known-answer tests, storage cleanup, native session fail-closed, download lifecycle, ATS compatibility, TLS/auth and permission UI coherence, native cache provenance, Apple OS/PCM bypass testing, fingerprint/stream isolation, dependency probes and device tests. No claim of anonymity or complete remediation.
