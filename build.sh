#!/bin/zsh
set -e
cd "$(dirname "$0")"
APP=ed3z.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS
swiftc -O -swift-version 5 -module-name ed3z main.swift Markdown.swift Highlighter.swift TeX.swift -o $APP/Contents/MacOS/ed3z
cat > $APP/Contents/Info.plist <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>ed3z</string>
<key>CFBundleDisplayName</key><string>ed3z</string>
<key>CFBundleIdentifier</key><string>dev.local.ed3z</string>
<key>CFBundleIconFile</key><string>ed3z</string>
<key>CFBundleExecutable</key><string>ed3z</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array>
<dict><key>CFBundleTypeName</key><string>Plain Text</string><key>CFBundleTypeRole</key><string>Editor</string>
<key>NSDocumentClass</key><string>Document</string><key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>public.plain-text</string><string>public.text</string><string>public.source-code</string><string>net.daringfireball.markdown</string><string>org.tug.tex</string><string>public.tex</string></array></dict>
<dict><key>CFBundleTypeName</key><string>Any File</string><key>CFBundleTypeRole</key><string>Editor</string>
<key>NSDocumentClass</key><string>Document</string><key>LSHandlerRank</key><string>None</string>
<key>LSItemContentTypes</key><array><string>public.data</string></array></dict>
</array>
</dict></plist>
PL
mkdir -p $APP/Contents/Resources
cp -R vendor/katex $APP/Contents/Resources/katex
TMP=$(mktemp -d)
swiftc -O tools/make_icon.swift -o $TMP/make_icon
$TMP/make_icon $TMP/ed3z.iconset
iconutil -c icns $TMP/ed3z.iconset -o $APP/Contents/Resources/ed3z.icns
rm -rf $TMP
codesign --force --sign - $APP
echo "built $APP"
