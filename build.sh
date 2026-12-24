#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="Sharingan.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
clang -Wall -O2 -fobjc-arc -framework Cocoa -framework WebKit -framework JavaScriptCore -lsqlite3 main.m -o "$app/MacOS/Sharingan"
icons=$(mktemp -d)
setdir="$icons/Sharingan.iconset"
mkdir "$setdir"
for points in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [ "$scale" = 2 ]; then suffix="@2x"; fi
    sips -Z "$((points * scale))" Assets/AppIcon.png --out "$setdir/icon_${points}x${points}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$setdir" -o "$app/Resources/Sharingan.icns"
cp "$setdir/icon_128x128.png" "$app/Resources/Brand.png"
rm "$setdir"/*.png
rmdir "$setdir" "$icons"
cp index.html report.js theme.css "$app/Resources/"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.sharingan.monitor</string>
<key>CFBundleName</key><string>寫輪眼</string>
<key>CFBundleExecutable</key><string>Sharingan</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>7</string>
<key>CFBundleIconFile</key><string>Sharingan.icns</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - Sharingan.app
