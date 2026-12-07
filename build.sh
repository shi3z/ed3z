#!/bin/zsh
set -e
cd "$(dirname "$0")"
APP=Ed.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS
swiftc -O -swift-version 5 -module-name Ed main.swift -o $APP/Contents/MacOS/Ed
cat > $APP/Contents/Info.plist <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Ed</string>
<key>CFBundleDisplayName</key><string>Ed</string>
<key>CFBundleIdentifier</key><string>dev.local.ed</string>
<key>CFBundleIconFile</key><string>Ed</string>
<key>CFBundleExecutable</key><string>Ed</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array>
<dict><key>CFBundleTypeName</key><string>Plain Text</string><key>CFBundleTypeRole</key><string>Editor</string>
<key>NSDocumentClass</key><string>Document</string><key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>public.plain-text</string><string>public.text</string><string>public.source-code</string></array></dict>
<dict><key>CFBundleTypeName</key><string>Any File</string><key>CFBundleTypeRole</key><string>Editor</string>
<key>NSDocumentClass</key><string>Document</string><key>LSHandlerRank</key><string>None</string>
<key>LSItemContentTypes</key><array><string>public.data</string></array></dict>
</array>
</dict></plist>
PL
mkdir -p $APP/Contents/Resources
TMP=$(mktemp -d)
swiftc -O tools/make_icon.swift -o $TMP/make_icon
$TMP/make_icon $TMP/Ed.iconset
iconutil -c icns $TMP/Ed.iconset -o $APP/Contents/Resources/Ed.icns
rm -rf $TMP
codesign --force --sign - $APP
echo "built $APP"
