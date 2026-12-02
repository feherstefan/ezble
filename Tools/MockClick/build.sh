#!/bin/sh
# Builds MockClick.app (an app bundle, so macOS asks for Bluetooth permission for it).
# Run: open Tools/MockClick/build/MockClick.app --args /tmp/mockclick.cmd --stdout /tmp/mockclick.log
set -e
cd "$(dirname "$0")"
APP=build/MockClick.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/MockClick"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.stevonko.ezble.mockclick</string>
<key>CFBundleName</key><string>MockClick</string>
<key>CFBundleExecutable</key><string>MockClick</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>Pretends to be a Zwift Click V2 pod for testing EZ BLE.</string>
</dict></plist>
PLIST
codesign -s - --force "$APP"
echo "built $APP"
