#!/bin/zsh
set -e
cd "${0:A:h}"
APP=NewFileMaker.app
ID=5D2G58P6ZB
if ! security find-identity -v -p codesigning | grep -q $ID; then
  echo "Can't see the signing certificate $ID, so nothing was built: without it, the app would lose its permissions. Unlock the login keychain, then run this again." >&2
  exit 1
fi
rm -rf $APP && mkdir -p $APP/Contents/{MacOS,Resources}
xcrun --sdk macosx swiftc -O -target arm64-apple-macosx26.0 $(ls *.swift CustomFileTypes/*.swift | grep -v make-icon) -o $APP/Contents/MacOS/NewFileMaker
cp AppIcon.icns Templates/* $APP/Contents/Resources/
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>NewFileMaker</string>
<key>CFBundleIdentifier</key><string>com.dulangaj.NewFileMaker</string>
<key>CFBundleName</key><string>New File Maker</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>New File Maker finds the open folder, shows new files there, and reads emails you save as PDFs.</string>
$(for place in DesktopFolder DocumentsFolder DownloadsFolder RemovableVolumes NetworkVolumes; do echo "<key>NS${place}UsageDescription</key><string>New File Maker needs this to make your new file there.</string>"; done)
<key>NSServices</key><array><dict>
<key>NSMenuItem</key><dict><key>default</key><string>Copy Full Path</string></dict>
<key>NSMessage</key><string>copyPath</string>
<key>NSPortName</key><string>NewFileMaker</string>
<key>NSRequiredContext</key><dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
<key>NSSendFileTypes</key><array><string>public.item</string></array>
</dict><dict>
<key>NSMenuItem</key><dict><key>default</key><string>Convert to iPad PDF</string></dict>
<key>NSMessage</key><string>annotatablePDF</string>
<key>NSPortName</key><string>NewFileMaker</string>
<key>NSRequiredContext</key><dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
<key>NSSendFileTypes</key><array><string>net.daringfireball.markdown</string></array>
</dict><dict>
<key>NSMenuItem</key><dict><key>default</key><string>New File Maker…</string></dict>
<key>NSMessage</key><string>openMenu</string>
<key>NSPortName</key><string>NewFileMaker</string>
<key>NSRequiredContext</key><dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
<key>NSSendFileTypes</key><array><string>public.item</string></array>
</dict></array>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>com.dulangaj.NewFileMaker</string><key>CFBundleURLSchemes</key><array><string>newfilemaker</string></array></dict></array>
</dict></plist>
PLIST
APPEX=$APP/Contents/PlugIns/NewFileMakerMenu.appex
mkdir -p $APPEX/Contents/MacOS
xcrun --sdk macosx swiftc -O -target arm64-apple-macosx26.0 -parse-as-library -application-extension -module-name NewFileMakerMenu \
  -framework FinderSync -Xlinker -e -Xlinker _NSExtensionMain \
  Extension/FinderMenu.swift Command.swift FileTypes.swift Actions.swift Prefs.swift Templates.swift -o $APPEX/Contents/MacOS/NewFileMakerMenu
cat > $APPEX/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>NewFileMakerMenu</string>
<key>CFBundleIdentifier</key><string>com.dulangaj.NewFileMaker.Menu</string>
<key>CFBundleName</key><string>New File Maker</string>
<key>CFBundleDisplayName</key><string>New File Maker</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.FinderSync</string>
<key>NSExtensionPrincipalClass</key><string>FinderMenu</string>
</dict>
</dict></plist>
PLIST
codesign -s $ID --options runtime --entitlements Extension/FinderMenu.entitlements -i com.dulangaj.NewFileMaker.Menu --force $APPEX
codesign -s $ID --options runtime --entitlements NewFileMaker.entitlements -i com.dulangaj.NewFileMaker --force $APP
echo "Built $PWD/$APP"

[[ $1 == install ]] || exit 0
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
DEST=/Applications/NewFileMaker.app
OTHERS=($PWD/$APP ~/Code/NewFileMaker-run/$APP ${(f)"$(mdfind "kMDItemCFBundleIdentifier == 'com.dulangaj.NewFileMaker'")"}
  ${(f)"$(pluginkit -m -A -D -v -i com.dulangaj.NewFileMaker.Menu | sed -nE 's|.*[[:space:]](/.*)/Contents/PlugIns/.*|\1|p')"})
pkill -x NewFileMaker || true
pkill -x NewFileMakerMenu || true
while pgrep -qx NewFileMaker; do sleep 0.1; done
rm -rf $DEST && ditto $APP $DEST
for old in $OTHERS; do
  [[ $old == $DEST ]] && continue
  pluginkit -r $old/Contents/PlugIns/NewFileMakerMenu.appex 2>/dev/null || true
  $LSREGISTER -u $old 2>/dev/null || true
done
rm -rf $APP ~/Code/NewFileMaker-run/$APP
$LSREGISTER -f $DEST
pluginkit -a $DEST/Contents/PlugIns/NewFileMakerMenu.appex
$DEST/Contents/MacOS/NewFileMaker --restart-finder || echo "Finder is busy, so its menu is not updated yet. Run ./build.sh install again when it has finished."
open $DEST
echo "Installed $DEST"
