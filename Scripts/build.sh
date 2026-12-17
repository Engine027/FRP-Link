#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app='dist/FRP Link.app'
engine='Vendor/frp-0.72.1'
mkdir -p .build/ModuleCache "$app/Contents/"{MacOS,Helpers,Resources}
plutil -lint Resources/Info.plist
swiftc -O -whole-module-optimization -target arm64-apple-macos13.0 \
    -module-cache-path .build/ModuleCache -module-name FRPLink \
    Sources/FRPLink/*.swift Sources/FRPLink/Core/*.swift Sources/FRPLink/UI/*.swift \
    -o .build/FRPLink
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$engine/LICENSE" "$app/Contents/Resources/frp-LICENSE.txt"
cp "$engine/frpc" "$app/Contents/Helpers/frpc"
cp .build/FRPLink "$app/Contents/MacOS/FRPLink"
codesign --force --sign - --identifier local.frplink.mac.frpc "$app/Contents/Helpers/frpc"
codesign --force --sign - "$app"
codesign --verify --strict --deep --verbose=2 "$app"
file "$app/Contents/MacOS/FRPLink" "$app/Contents/Helpers/frpc"
printf 'frpc version: '
"$app/Contents/Helpers/frpc" --version
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
archive="dist/FRP-Link-$version-Apple-Silicon.zip"
rm -f "$archive"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
unzip -tq "$archive"
printf 'Package: %s\n' "$archive"
