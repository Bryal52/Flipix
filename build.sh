#!/bin/sh
# Builds Flipix.app, checks that it cannot talk to the network, signs it locally and installs it into /Applications.
#   ./build.sh               build, self-test, sign, install and make the DMG
#   ./build.sh --no-install  the same without touching /Applications or the running Flipix
set -e
cd "$(dirname "$0")"
INSTALL=1
[ "$1" = "--no-install" ] && INSTALL=0
VERSION=1.0.0

swift build -c release --product Flipix -Xswiftc -Osize
BIN=.build/release/Flipix
"$BIN" --selftest

# No network, ever: neither in the sources nor among the symbols the binary imports.
if grep -rnE 'URLSession|URLRequest|NSURLConnection|NWConnection|NWListener|import Network|CFSocket|CFStream|import WebKit|WKWebView|getaddrinfo|socket\(' Sources; then
  echo "error: network code found in Sources" >&2
  exit 1
fi
if nm -u "$BIN" | grep -E 'NSURLSession|NSURLConnection|NSURLRequest|nw_|_socket$|_connect$|_getaddrinfo|CFSocket|CFStreamCreatePair|WK[A-Z]'; then
  echo "error: the binary imports network APIs" >&2
  exit 1
fi
if otool -L "$BIN" | grep -E 'Network.framework|WebKit|CFNetwork|libcurl'; then
  echo "error: the binary links a network framework" >&2
  exit 1
fi
echo "Network check passed: no network APIs in Flipix"

# And the kernel refuses it anyway: try to get out for real after the same lockdown.
swiftc Sources/Flipix/Lockdown.swift tools/lockdown-probe/main.swift -o .build/lockdown-probe
.build/lockdown-probe

APP=dist/Flipix.app
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Flipix"
strip -x "$APP/Contents/MacOS/Flipix" 2>/dev/null
cp -R Resources/donate "$APP/Contents/Resources/donate"

[ -f Resources/icon-1024.png ] || swift tools/make-icon.swift Resources/icon-1024.png
ICONSET=dist/AppIcon.iconset
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  [ $s = 512 ] && continue  # a 1024 px copy would double the whole app and is never shown that big
  sips -z $((s*2)) $((s*2)) Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>Flipix</string>
  <key>CFBundleIdentifier</key><string>com.umid.flipix</string>
  <key>CFBundleName</key><string>Flipix</string>
  <key>CFBundleDisplayName</key><string>Flipix</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>ru</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST

# Sign with the Apple Development certificate from the login keychain. macOS then ties permissions
# (and Keychain items) to that certificate: they survive rebuilds, and another app cannot inherit them
# just by using the same bundle identifier. Without the certificate the signature is ad hoc and pinned
# to this exact build (macOS asks for permissions again after each rebuild) - never identifier-only.
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/"Apple Development: /{print $2; exit}')
# Hardened Runtime: DYLD_* variables are ignored and only Apple-signed or same-team libraries load, so
# no code can be slipped into Flipix to read the keyboard through its permission.
codesign --force --sign "${IDENTITY:--}" --options runtime "$APP"
codesign -d -r- "$APP" 2>&1 | grep designated
codesign --verify --strict "$APP"

if [ "$INSTALL" = 1 ]; then
pkill -x Flipix 2>/dev/null || true
rm -rf /Applications/Flipix.app
cp -R "$APP" /Applications/
xattr -dr com.apple.quarantine /Applications/Flipix.app 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Flipix.app
echo "Installed /Applications/Flipix.app"
fi

rm -rf dist/dmg "dist/Flipix-$VERSION.dmg"
mkdir -p dist/dmg
cp -R "$APP" dist/dmg/
ln -s /Applications dist/dmg/Applications
hdiutil create -quiet -volname "Flipix $VERSION" -srcfolder dist/dmg -ov -format UDZO "dist/Flipix-$VERSION.dmg"
rm -rf dist/dmg
echo "Disk image dist/Flipix-$VERSION.dmg"
