#!/usr/bin/env bash
# Build a device-only, experimental PoW-capable Onion Browser.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
test "$(uname -s)" = Darwin
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
sdk_major="$(xcrun --sdk iphoneos --show-sdk-version | cut -d. -f1)"
[[ "$sdk_major" =~ ^[0-9]+$ ]] && (( sdk_major >= 27 )) || { echo "iOS 27 SDK required" >&2; exit 1; }
OUT="$ROOT/pow-output"
VENDOR="$ROOT/vendor/Tor.framework"
mkdir -p "$OUT" "$ROOT/vendor"
MODE="${1:-all}"
case "$MODE" in all|--prepare|--native|--app) ;; *) echo "Unknown build mode: $MODE" >&2; exit 2;; esac
if [[ "$MODE" == all || "$MODE" == --prepare ]]; then
test ! -e "$VENDOR"
git init "$VENDOR"
git -C "$VENDOR" remote add origin https://github.com/iCepa/Tor.framework.git
git -C "$VENDOR" fetch --depth 1 origin f5f5d972f815373c3d0cfded8493fbf419688e3a
git -C "$VENDOR" checkout --detach FETCH_HEAD
test "$(git -C "$VENDOR" rev-parse HEAD)" = f5f5d972f815373c3d0cfded8493fbf419688e3a

# Keep the upstream dependency build functions; restrict their execution to
# the one physical-device architecture needed for this experimental IPA.
python3 - "$VENDOR" "$ROOT" <<'PY'
import pathlib, re, sys
vendor, root = map(pathlib.Path, sys.argv[1:])
p = vendor / "build-xcframework.sh"
s = p.read_text()
assert 'TOR_VERSION="tor-0.4.9.18"' in s
marker = "        --enable-pic \\\n"
assert s.count(marker) == 1 and "--enable-gpl" not in s
s = s.replace(marker, marker + "        --enable-gpl \\\n")
cut = '\nif [ ! -z $WITH_CTOR ]; then\n'
assert s.count(cut) == 1
s = s.split(cut)[0] + '''
build_liblzma iphoneos arm64 15.0
build_libssl iphoneos arm64 15.0
build_libevent iphoneos arm64 15.0
build_libtor iphoneos arm64 15.0
create_static_lib iphoneos
xcodebuild -create-xcframework \\
    -library "$BUILDDIR/iphoneos/tor.a" \\
    -headers "$BUILDDIR/iphoneos/tor-headers" \\
    -output "$ROOT/tor.xcframework"
'''
# XZ supports skipping translated manpages; this build disables docs anyway.
start = s.index("build_liblzma() {")
end = s.index("\nbuild_libssl() {", start)
xz = s[start:end]
old = "./autogen.sh"
assert xz.count(old) == 1
s = s[:start] + xz.replace(old, old + " --no-po4a") + s[end:]
# Upstream header copy condition is inverted for the lzma-enabled variant.
old = 'if [ ! -z "$NO_LZMA" ]; then\n        HEADERS='
assert s.count(old) == 1
s = s.replace(old, 'if [ -z "$NO_LZMA" ]; then\n        HEADERS=')
# Use the existing interpreter-only fallback on Apple ARM64, where the
# HashX JIT's cache-flush reference is unavailable in the iOS SDK.
# Apply after the upstream git restore and mmap patch.
needle = '    git apply "$ROOT/Tor/mmap-cache.patch" >> "$LOG" 2>&1'
assert s.count(needle) == 1
s = s.replace(needle, needle + """
    python3 -c 'from pathlib import Path; p=Path("src/ext/equix/hashx/src/compiler.h"); s=p.read_text(); old="#elif defined(__aarch64__)"; assert s.count(old)==1; p.write_text(s.replace(old, old+" && !defined(__APPLE__)"))' >> "$LOG" 2>&1
""")
p.write_text(s)
# Expose the existing private observer using an explicit Swift name.
p = vendor / "Sources/TorCore/include/TORController.h"
s = p.read_text()
needle = "- (void)removeObserver:(nullable id)token;"
assert s.count(needle) == 1
s = s.replace(needle, "- (id)addObserver:(TORObserverBlock)observer NS_SWIFT_NAME(addDiagnosticObserver(_:));\n" + needle)
needle = "- (void)listenForEvents:(NSArray<NSString *> *)events completion:(void (^__nullable)(BOOL success, NSError * __nullable error))completion;"
assert s.count(needle) == 1
p.write_text(s.replace(needle, needle[:-1] + " NS_SWIFT_NAME(listenForDiagnosticEvents(_:completion:));"))
# Use only the newly built CTor binary; no original release binary or Arti.
p = vendor / "Package.swift"
p.write_text('''// swift-tools-version: 6.3
import PackageDescription
let package = Package(
    name: "TorFramework",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "CTor", targets: ["CTor"])],
    targets: [
        .target(name: "TorCore", resources: [.process("PrivacyInfo.xcprivacy")], publicHeadersPath: "include"),
        .binaryTarget(name: "tor", path: "tor.xcframework"),
        .target(name: "CTor", dependencies: ["TorCore", "tor"], publicHeadersPath: "include",
                linkerSettings: [.linkedLibrary("z")])
    ],
    swiftLanguageModes: [.v6]
)
''')
# Replace the exact remote Swift package reference with a local reference.
p = root / "OnionBrowser.xcodeproj/project.pbxproj"
s = p.read_text()
pattern = r'(A0724F0F30A222E9005E0A82 /\* XCRemoteSwiftPackageReference "Tor" \*/ = \{\n)\s*isa = XCRemoteSwiftPackageReference;\n\s*repositoryURL = "https://github.com/iCepa/Tor.framework";\n\s*requirement = \{\n\s*kind = upToNextMajorVersion;\n\s*minimumVersion = 409\.18\.1;\n\s*\};'
s, n = re.subn(pattern, r'\1\t\t\tisa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = vendor/Tor.framework;', s)
assert n == 1, "Unexpected Tor package reference; refusing fallback"
s = s.replace('XCRemoteSwiftPackageReference "Tor"', 'XCLocalSwiftPackageReference "Tor"')
p.write_text(s)
# Do not require iOS JIT permissions for HashX. This is Tor's documented
# interpreted puzzle implementation, not the browser's JavaScript engine.
p = root / "OnionBrowser/TorManager.swift"
s = p.read_text()
needle = '"SafeLogging": "1",'
assert s.count(needle) == 1
p.write_text(s.replace(needle, needle + '\n\t\t\t"CompiledProofOfWorkHash": "0",'))
# Distinguish the experimental app from the upstream installation.
p = root / "Resources/Info.plist"
s = p.read_text()
needle = '<string>Onion Browser</string>'
assert s.count(needle) == 1
p.write_text(s.replace(needle, '<string>Onion PoW Lab</string>'))
PY
# Generate upstream metadata before Xcode plans its Info.plist preprocessing.
# The aggregate target also runs the script, but it does not declare outputs.
SRCROOT="$ROOT" bash -euo pipefail "$ROOT/build-util/mk_build_versions.sh"
test -s "$ROOT/OnionBrowser/version.h"
test -s "$ROOT/Resources/credits.html"
cat "$ROOT/OnionBrowser/version.h"
fi
if [[ "$MODE" == --prepare ]]; then exit 0; fi

if [[ "$MODE" == all || "$MODE" == --native ]]; then
if [[ "${POW_NATIVE_CACHE_HIT:-false}" == true ]]; then
  echo "Native cache reuse is disabled for the security-validation build" >&2
  exit 1
fi
for formula in automake autoconf libtool gettext; do
  brew list --versions "$formula" >/dev/null 2>&1 || brew install "$formula"
done
export PATH="$(brew --prefix gettext)/bin:$(brew --prefix libtool)/bin:$PATH"
# Debug mode keeps all compile logs and source; shell is explicit.
if ! bash "$VENDOR/build-xcframework.sh" -cd 2>&1 | tee "$OUT/tor-build.log"; then
  echo "::error::Tor dependency build failed; relevant logs follow"
  for log in "$VENDOR"/build/*.log; do
    test -f "$log" || continue
    echo "::group::$(basename "$log") (last 100 lines)"
    tail -n 100 "$log"
    echo "::endgroup::"
  done
  exit 1
fi

LIB="$VENDOR/build/iphoneos/libtor-arm64/lib/libtor.a"
test -s "$LIB"
xcrun lipo "$LIB" -verify_arch arm64
xcrun lipo -archs "$LIB"
xcrun nm -gU "$LIB" > "$OUT/tor-symbols.txt"
grep -Eq '[[:space:]]_equix_solve$' "$OUT/tor-symbols.txt"
grep -Eq '[[:space:]]_hashx_exec$' "$OUT/tor-symbols.txt"
test -d "$VENDOR/tor.xcframework"
if grep -Eq '[[:space:]]_hashx_compile_a64$' "$OUT/tor-symbols.txt"; then
  echo "::error::Unexpected ARM64 HashX code generator in interpreter-only build"
  exit 1
fi
# Link a minimal device executable against the archive Xcode will consume.
# This is a link test only; it does not execute on the runner.
cat > "$OUT/pow-link-probe.c" <<'C'
#include "equix.h"
int main(void) {
    equix_ctx *ctx = equix_alloc(EQUIX_CTX_SOLVE);
    if (!ctx) return 1;
    equix_solutions_buffer solutions;
    equix_result result = equix_solve(ctx, "link-probe", 10, &solutions);
    equix_free(ctx);
    return (int)result;
}
C
xcrun --sdk iphoneos clang -arch arm64 \
  -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -miphoneos-version-min=15.0 \
  -I "$VENDOR/build/tor/src/ext/equix/include" \
  "$OUT/pow-link-probe.c" "$VENDOR/build/iphoneos/tor.a" \
  -lz -lresolv -framework Security -framework CoreFoundation \
  -o "$OUT/pow-link-probe" 2>&1 | tee "$OUT/pow-link-probe.log"
xcrun lipo "$OUT/pow-link-probe" -verify_arch arm64
echo "Native iOS Equi-X link probe passed"
shasum -a 256 "$LIB" > "$OUT/tor-sha256.txt"
# Confirm cached sources are available for the corresponding-source archive.
for d in "$VENDOR"/build/{tor,xz,openssl,libevent}; do git -C "$d" rev-parse --verify HEAD; done
fi
if [[ "$MODE" == --native ]]; then exit 0; fi

test -s "$ROOT/OnionBrowser/version.h"
test -s "$OUT/tor-sha256.txt"
test -d "$VENDOR/tor.xcframework"
# Require an iOS 27 SDK for the single supported deployment target.
sdk_major="$(xcrun --sdk iphoneos --show-sdk-version | cut -d. -f1)"
[[ "$sdk_major" =~ ^[0-9]+$ ]] && (( sdk_major >= 27 )) || { echo "iOS 27 SDK required" >&2; exit 1; }
# No credentials or privileged entitlements are required to make an unsigned
# payload; installation requires the user's own signing/provisioning process.
xcodebuild -project OnionBrowser.xcodeproj -scheme OnionBrowser \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$ROOT/pow-derived" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
  CODE_SIGN_ENTITLEMENTS= DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
  PRODUCT_BUNDLE_IDENTIFIER=org.onionpowlab.browser IPHONEOS_DEPLOYMENT_TARGET=27.0 \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO ENABLE_USER_SCRIPT_SANDBOXING=NO \
  LD_GENERATE_MAP_FILE=YES SWIFT_ACTIVE_COMPILATION_CONDITIONS=POW_LAB \
  build 2>&1 | tee "$OUT/xcodebuild.log"

APP="$ROOT/pow-derived/Build/Products/Release-iphoneos/OnionBrowser.app"
test -d "$APP"
BIN="$APP/OnionBrowser"
test -s "$BIN"
xcrun lipo "$BIN" -verify_arch arm64
xcrun lipo -archs "$BIN"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")" = org.onionpowlab.browser
test "$(/usr/libexec/PlistBuddy -c 'Print MinimumOSVersion' "$APP/Info.plist")" = 27.0
# Verify the final executable's link map, not just the intermediate archive.
find "$ROOT/pow-derived" -type f -iname '*LinkMap*' -print > "$OUT/link-maps.txt"
test -s "$OUT/link-maps.txt"
while IFS= read -r map; do
  grep -F '_equix_solve' "$map" || true
done < "$OUT/link-maps.txt" > "$OUT/linked-pow.txt"
test -s "$OUT/linked-pow.txt"

mkdir -p "$OUT/staging/Payload"
ditto "$APP" "$OUT/staging/Payload/OnionBrowser.app"
(cd "$OUT/staging" && zip -qry "$OUT/OnionPoWLab-unsigned.ipa" Payload)
unzip -tq "$OUT/OnionPoWLab-unsigned.ipa"
shasum -a 256 "$OUT/OnionPoWLab-unsigned.ipa" > "$OUT/IPA-SHA256.txt"
rm -rf "$OUT/staging"
# Record the exact dependency revisions and retain corresponding sources.
{
  git -C "$ROOT" rev-parse HEAD
  for d in "$VENDOR" "$VENDOR"/build/{tor,xz,openssl,libevent}; do
    printf '%s ' "$(basename "$d")"
    git -C "$d" rev-parse HEAD
    git -C "$d" submodule status --recursive
  done
} > "$OUT/source-revisions.txt"
mkdir -p "$OUT/source"
git -C "$ROOT" archive HEAD | tar -xf - -C "$OUT/source"
cp "$ROOT/OnionBrowser/TorManager.swift" "$OUT/source/OnionBrowser/TorManager.swift"
cp "$ROOT/OnionBrowser.xcodeproj/project.pbxproj" "$OUT/source/OnionBrowser.xcodeproj/project.pbxproj"
cp "$ROOT/Resources/Info.plist" "$OUT/source/Resources/Info.plist"
mkdir -p "$OUT/source/vendor/Tor.framework"
git -C "$VENDOR" archive HEAD | tar -xf - -C "$OUT/source/vendor/Tor.framework"
cp "$VENDOR"/{Package.swift,build-xcframework.sh} "$OUT/source/vendor/Tor.framework/"
cp "$VENDOR/Sources/TorCore/include/TORController.h" "$OUT/source/vendor/Tor.framework/Sources/TorCore/include/TORController.h"
mkdir -p "$OUT/source/vendor/Tor.framework/build"
for dep in tor xz openssl libevent; do
  # Retain checked-out sources, including submodules and applied Tor patch.
  rsync -a --exclude=.git "$VENDOR/build/$dep/" "$OUT/source/vendor/Tor.framework/build/$dep/"
done
cp "$OUT/source-revisions.txt" "$OUT/source/"
tar -czf "$OUT/corresponding-source.tar.gz" -C "$OUT/source" .
rm -rf "$OUT/source"
echo "Unsigned IPA packaged; real-device connectivity and puzzle execution remain unverified."
