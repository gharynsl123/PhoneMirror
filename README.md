# PhoneMirror

A simple macOS app built with **Swift** and **SwiftUI** to mirror an Android phone screen (and audio) to a Mac using `adb` and `scrcpy`.

I built this as a small hands-on project while learning **Swift** and native macOS app development.

## What I'm Practicing

- Building a desktop UI with **SwiftUI** (`ContentView`, `@StateObject`, `@Published`, `ObservableObject`)
- Running CLI tools (`adb`, `scrcpy`) asynchronously from Swift using `Process`, `Pipe`, and `async`/`await`
- Parsing command output (`adb devices -l`, `adb mdns services`, `ip route`)
- Packaging a Swift Package Manager executable into a `.app` bundle via `build.sh`

## Features

- **Device detection** over USB and Wi-Fi (`adb devices`)
- **Wireless debugging** support:
  - Auto-discover endpoints via mDNS (`adb mdns services`)
  - Pair with a 6-digit pairing code (Android 11+)
  - Switch an active USB connection to Wi-Fi (`adb tcpip 5555`)
  - Manual `IP:PORT` connection
- **Mirroring options** powered by `scrcpy`:
  - Forward phone audio to Mac (Android 11+)
  - Keep phone awake / turn phone screen off while mirroring
  - Configurable max resolution (`720`, `1080`, `1280`, `1920`, or original), bitrate (`4`–`24` Mbps), and FPS (`30`, `60`, `90`)
- **Live log viewer** inside the app window

## Requirements

- macOS 13.0 or later
- Swift 5.9+ (Xcode or Command Line Tools)
- [Homebrew](https://brew.sh)
- `scrcpy` and `android-platform-tools` (`adb`)

## Build & Run

```bash
chmod +x build.sh
./build.sh
open PhoneMirror.app
```

`build.sh` installs `scrcpy` and `android-platform-tools` via Homebrew if needed, builds the release binary with `swift build -c release`, and bundles it into `PhoneMirror.app`.

## Project Structure

- [Package.swift](Package.swift) — Swift Package Manager manifest (`macOS 13+`)
- [Sources/PhoneMirror/PhoneMirrorApp.swift](Sources/PhoneMirror/PhoneMirrorApp.swift) — App entry point and SwiftUI interface
- [Sources/PhoneMirror/MirrorController.swift](Sources/PhoneMirror/MirrorController.swift) — `adb` / `scrcpy` process management and Wi-Fi pairing logic
- [build.sh](build.sh) — Dependency check, release build, and `.app` bundler
