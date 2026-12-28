#!/bin/bash
# Builds Keni-Homestudio.ipa. Needs a Mac with Xcode (GitHub's own Mac does it for you, see README).
set -euo pipefail; cd "$(dirname "$0")"
A=build/Payload/KeniHomestudio.app; rm -rf build; mkdir -p "$A"
xcrun -sdk iphoneos clang -arch arm64 -miphoneos-version-min=16.4 -fobjc-arc -fmodules -O2 -Wall -Wno-deprecated-declarations app/main.m -framework UIKit -framework WebKit -framework AVFoundation -o "$A/KeniHomestudio"
cp app/Info.plist app/*.png "$A/"; cp -R app/hu.lproj app/en.lproj docs "$A/"; rm -f "$A/docs/sw.js"
plutil -lint "$A/Info.plist"; plutil -convert binary1 "$A/Info.plist"
SDK=$(xcrun -sdk iphoneos --show-sdk-version); plutil -replace DTPlatformName -string iphoneos "$A/Info.plist"; plutil -replace DTSDKName -string "iphoneos$SDK" "$A/Info.plist"; plutil -replace DTPlatformVersion -string "$SDK" "$A/Info.plist"
codesign -s - --force "$A"
(cd build && zip -qry ../Keni-Homestudio.ipa Payload); ls -la Keni-Homestudio.ipa
