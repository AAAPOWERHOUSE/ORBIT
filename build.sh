#!/bin/bash
# Build both products locally. The app uses only Apple frameworks.
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
    ""|--open|--test) ;;
    *) echo "Usage: ./build.sh [--open | --test]" >&2; exit 2 ;;
esac

name=Orbit
flags=(-c release)
if [[ "${1:-}" == --test ]]; then
    name=OrbitChecks
    flags+=(-Xswiftc -DORBIT_TEST)
fi
swift build "${flags[@]}"
bin="$(swift build -c release --show-bin-path)"
app="$PWD/build/$name.app"
mkdir -p build/Assets/Orbit.iconset "$app/Contents/MacOS" "$app/Contents/Resources"
(cd build && "$bin/OrbitArtwork")
cp Resources/Info.plist "$app/Contents/"
cp Resources/Player.js build/Assets/Orbit.icns build/Assets/Nebula.png "$app/Contents/Resources/"
cp "$bin/Orbit" "$app/Contents/MacOS/Orbit"
if [[ "$name" == OrbitChecks ]]; then
    plutil -replace CFBundleIdentifier -string io.github.aaapowerhouse.orbit.checks "$app/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string OrbitChecks "$app/Contents/Info.plist"
    plutil -replace CFBundleName -string OrbitChecks "$app/Contents/Info.plist"
fi
codesign --force --options runtime --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
if [[ "${1:-}" == --open ]]; then open "$app"; fi
