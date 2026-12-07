#!/bin/sh
# Builds CentralProbe.app (an app bundle, so macOS asks for Bluetooth permission for it).
# Run: open Tools/CentralProbe/build/CentralProbe.app --stdout /tmp/probe.log --args "Virtual HR strap" 120
set -e
cd "$(dirname "$0")"
APP=build/CentralProbe.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/CentralProbe"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.stevonko.ezble.centralprobe</string>
<key>CFBundleName</key><string>CentralProbe</string>
<key>CFBundleExecutable</key><string>CentralProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>Connects to EZ BLE when the iPhone advertises a virtual device.</string>
</dict></plist>
PLIST
codesign -s - --force "$APP"
echo "built $APP"
