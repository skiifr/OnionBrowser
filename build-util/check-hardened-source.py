#!/usr/bin/env python3
"""Source-only checks; no Apple SDK, IPA, or Tor native build."""
import pathlib, plistlib, re, subprocess, tempfile

root = pathlib.Path(__file__).resolve().parents[1]
manager = (root / "OnionBrowser/TorManager.swift").read_text()
assert "port: .any" not in manager, "Placeholder SOCKS endpoint"
assert not re.search(r"(?<![\w.])NWEndpoint\b", manager), "Network.NWEndpoint must be qualified when importing NetworkExtension"
assert "configuration.allowFailover = false" in manager
assert "guard #available(iOS 27.0, *)" in manager
assert "waiter.finish(.failure(Errors.bootstrapTimeout))" in manager
assert "checkGeneration(generation)" in manager
assert "session.invalidateAndCancel()" in manager
tab = (root / "OnionBrowser/Browsing/Tab.swift").read_text()
assert "configuration.allowFailover = false" in tab
assert "WebsiteStorage.shared.store" in tab
assert "WKWebsiteDataStore.nonPersistent()" in (root / "OnionBrowser/Helpers/WebsiteStorage.swift").read_text()
with (root / "Resources/Info.plist").open("rb") as f:
    assert plistlib.load(f)["UIFileSharingEnabled"] is False
build = (root / "build-util/build-pow-ipa.sh").read_text()
assert "IPHONEOS_DEPLOYMENT_TARGET=27.0" in build
assert 'CompiledProofOfWorkHash' in build and '--enable-gpl' in build
subprocess.run(["bash", "-n", str(root / "build-util/build-pow-ipa.sh")], check=True)

# Test the exact implementation extracted from the app source.
gate = manager.split("\tprivate final class BootstrapWaiter:", 1)[1].split("\n\tprivate let bootstrapLock", 1)[0].strip()
gate = "private final class BootstrapWaiter:" + gate
# Keep the space after the colon for readability; the lexer also accepts no space.
harness = r'''
@main struct Check {
    static func main() async throws {
        for _ in 0..<250 {
            let gate = BootstrapWaiter()
            gate.finish(.success(()))
            gate.finish(.failure(CancellationError()))
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in gate.install(c) }
        }
        for _ in 0..<250 {
            let gate = BootstrapWaiter()
            gate.finish(.failure(CancellationError()))
            gate.finish(.success(()))
            do {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in gate.install(c) }
                fatalError("cancelled gate returned success")
            } catch is CancellationError { }
        }
        for _ in 0..<1000 {
            let gate = BootstrapWaiter()
            do {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    DispatchQueue.global().async { gate.install(c) }
                    DispatchQueue.global().async { gate.finish(.success(())) }
                    DispatchQueue.global().async { gate.finish(.failure(CancellationError())) }
                }
            } catch is CancellationError { }
        }
        print("PASS: 1500 one-shot completion cases")
    }
}
'''
with tempfile.TemporaryDirectory() as directory:
    path = pathlib.Path(directory)
    swift = path / "BootstrapWaiterCheck.swift"
    swift.write_text("import Foundation\n\n" + gate + "\n" + harness)
    executable = path / "check"
    subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", str(swift), "-o", str(executable)], check=True)
    subprocess.run([str(executable)], check=True, timeout=30)

for swift in sorted((root / "OnionBrowser").rglob("*.swift")):
    for flags in ([], ["-D", "POW_LAB"]):
        subprocess.run(["swiftc", "-frontend", "-parse", *flags, str(swift)], check=True)
print("PASS: Swift parse, shell syntax, plist and source policy checks (not Apple SDK typechecking)")
