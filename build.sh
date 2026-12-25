#!/usr/bin/env bash
# Jalankan di Mac:  chmod +x build.sh && ./build.sh
set -euo pipefail
cd "$(dirname "$0")"

# 1. Dependensi (scrcpy sudah membawa dukungan audio; adb dari platform-tools)
if ! command -v brew >/dev/null; then
  echo "Homebrew belum terpasang: https://brew.sh"; exit 1
fi
brew list scrcpy >/dev/null 2>&1 || brew install scrcpy
brew list --cask android-platform-tools >/dev/null 2>&1 || brew install --cask android-platform-tools

# 2. Build release
swift build -c release
BIN="$(swift build -c release --show-bin-path)/PhoneMirror"

# 3. Bungkus jadi PhoneMirror.app
APP="PhoneMirror.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/PhoneMirror"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Phone Mirror</string>
  <key>CFBundleIdentifier</key><string>local.phonemirror</string>
  <key>CFBundleExecutable</key><string>PhoneMirror</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Untuk terhubung ke HP Android lewat Wi-Fi.</string>
</dict></plist>
EOF
codesign --force --deep -s - "$APP" 2>/dev/null || true

echo "Selesai: $(pwd)/$APP"
echo "Buka dengan: open $APP"
