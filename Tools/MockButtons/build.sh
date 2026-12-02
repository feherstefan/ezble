#!/bin/sh
# Builds MockButtons.app (an app bundle, so macOS asks for Bluetooth permission for it).
# Run: open Tools/MockButtons/build/MockButtons.app --args /tmp/mockbuttons.cmd --stdout /tmp/mockbuttons.log
set -e
cd "$(dirname "$0")"
APP=build/MockButtons.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/MockButtons"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.stevonko.ezble.mockbuttons</string>
<key>CFBundleName</key><string>MockButtons</string>
<key>CFBundleExecutable</key><string>MockButtons</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>Pretends to be OpenBikeControl handlebar buttons for testing EZ BLE.</string>
</dict></plist>
PLIST
codesign -s - --force "$APP"
echo "built $APP"
