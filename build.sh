set -eu
xcodebuild -version
xcodebuild -version | grep -Fx 'Xcode 26.6'
xcrun swiftc Ledger.swift Check.swift -o "${RUNNER_TEMP:-.}/check"
"${RUNNER_TEMP:-.}/check"
app=Payload/Luma.app
mkdir -p "$app"
cp Info.plist Icon*.png "$app/"
plutil -lint "$app/Info.plist"
xcrun --sdk iphoneos swiftc -parse-as-library -O -target arm64-apple-ios17.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" Luma.swift Market.swift Ledger.swift Activity.swift -o "$app/Luma"
file "$app/Luma" | grep arm64
zip -qr Luma.ipa Payload
unzip -t Luma.ipa
