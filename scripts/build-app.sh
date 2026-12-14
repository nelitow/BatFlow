#!/usr/bin/env bash
# Builds and signs BatFlow.app. Used by CI and for local builds.
#
# Environment (all optional):
#   VERSION             app version, e.g. 1.2.0. Default: from `git describe`.
#   SIGN_IDENTITY       codesign identity. Default "-" (ad-hoc, no hardened runtime).
#                       Any real identity signs with the hardened runtime and a timestamp.
#   SPARKLE_PUBLIC_KEY  EdDSA public key. Turns on Sparkle updates when set.
#   OUT_DIR             where BatFlow.app is written. Default: build/
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
out_dir="${OUT_DIR:-$root/build}"
identity="${SIGN_IDENTITY:--}"
arch="arm64"

if [[ -z "${VERSION:-}" ]]; then
  described="$(git describe --tags --match 'v[0-9]*' --dirty 2>/dev/null || echo v0.0.0)"
  VERSION="${described#v}"
fi
VERSION="${VERSION#v}"
# CFBundleVersion is what Sparkle compares, so it must be the plain X.Y.Z.
bundle_version="$(sed -E 's/^([0-9]+(\.[0-9]+)*).*/\1/' <<<"$VERSION")"

echo "Building BatFlow $VERSION ($bundle_version) for $arch, identity: $identity"

swift build -c release --arch "$arch"
bin_path="$(swift build -c release --arch "$arch" --show-bin-path)"

app="$out_dir/BatFlow.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"

cp "$bin_path/BatFlow" "$app/Contents/MacOS/BatFlow"
cp "$root/Info.plist" "$app/Contents/Info.plist"
plist="$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $bundle_version" "$plist"
if [[ -n "${SPARKLE_PUBLIC_KEY:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_KEY" "$plist"
fi
plutil -lint "$plist" >/dev/null

# Sparkle. The XPC services are only needed by sandboxed apps; BatFlow isn't sandboxed.
ditto "$bin_path/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
sparkle="$app/Contents/Frameworks/Sparkle.framework"
rm -rf "$sparkle/Versions/B/XPCServices" "$sparkle/XPCServices"

# Sign inside out. No --deep: each nested bundle gets the same flags explicitly.
sign_flags=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then
  sign_flags+=(--options runtime --timestamp)
fi
codesign "${sign_flags[@]}" "$sparkle/Versions/B/Autoupdate"
codesign "${sign_flags[@]}" "$sparkle/Versions/B/Updater.app"
codesign "${sign_flags[@]}" "$sparkle"
codesign "${sign_flags[@]}" --entitlements "$root/BatFlow.entitlements" "$app"

codesign --verify --strict --deep --verbose=2 "$app"
echo "Built $app"
