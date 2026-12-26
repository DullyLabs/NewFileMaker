#!/bin/zsh
set -e
cd "${0:A:h}"
APP=NewFileMaker.app
rm -rf $APP && mkdir -p $APP/Contents/{MacOS,Resources}
xcrun --sdk macosx swiftc -O -target arm64-apple-macosx26.0 $(ls *.swift CustomFileTypes/*.swift | grep -v make-icon) -o $APP/Contents/MacOS/NewFileMaker
cp AppIcon.icns Templates/* $APP/Contents/Resources/
# One right-click item per FileAction in Actions.swift.
SERVICES=$(sed -nE 's/^ *FileAction\(title: "([^"]+)".* message: "([^"]+)"(.* accepts: "([^"]+)")?.*/\1|\2|\4/p' Actions.swift | while IFS='|' read -r title message accepts; do
cat <<PLIST
<dict>
<key>NSMenuItem</key><dict><key>default</key><string>$title</string></dict>
<key>NSMessage</key><string>$message</string>
<key>NSPortName</key><string>NewFileMaker</string>
<key>NSRequiredContext</key><dict/>
<key>NSSendFileTypes</key><array><string>${accepts:-public.item}</string></array>
</dict>
PLIST
done)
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
<key>NSAppleEventsUsageDescription</key><string>Reads the folder open in Finder and the emails selected in Mail.</string>
<key>NSServices</key><array>$SERVICES</array>
</dict></plist>
PLIST
ID=5D2G58P6ZB; security find-identity -v -p codesigning | grep -q $ID || ID=-
codesign -s $ID --options runtime --entitlements NewFileMaker.entitlements -i com.dulangaj.NewFileMaker --force $APP
echo "Built $PWD/$APP"
