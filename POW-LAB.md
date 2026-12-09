# Onion PoW Lab (experimental, not an official Onion Browser release)

This isolated build tests the hypothesis that C Tor builds lacking Equi-X support may experience compatibility problems with PoW-enabled onion services. It does not disable service protections: it implements Tor's standard client puzzles.

- Upstream browser branch: 3.X.
- Tor.framework pinned to 409.18.1 commit f5f5d972f815373c3d0cfded8493fbf419688e3a, C Tor 0.4.9.18.
- Builds device arm64 only, using the upstream build functions with --enable-gpl.
- Links a local Swift package, verifies Equi-X/HashX symbols and checks final executable link map.
- Sets CompiledProofOfWorkHash=0 to use the supported interpreter on iOS; no browser JIT or additional privileges.
- Uses a distinct app identifier and name. Intended for built-in Tor, not external Orbot.
- Retains SafeLogging and upstream browser security settings. Set the browser to its safest setting before testing.

Run the build on a macOS Xcode 27 runner with `bash build-util/build-pow-ipa.sh`. Output is an unsigned IPA plus hashes, build evidence and corresponding source archive. Signing is intentionally outside CI. SideInstaller must support signing the IPA and provisioning it for the device. Never enter Apple credentials into GitHub or share them in chat. No guarantee of installation, anonymity or access to any particular service. Device testing (including a known-good onion, authorized PoW test service and leak checks) is required before relying on it. Do not publish a binary until license and corresponding-source obligations are reviewed.

References: https://onionservices.torproject.org/technology/security/pow/ and https://github.com/iCepa/Tor.framework/tree/409.18.1 .
