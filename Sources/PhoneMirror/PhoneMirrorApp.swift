import SwiftUI
import AppKit

@main
struct PhoneMirrorApp: App {
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Phone Mirror") {
            ContentView()
        }
        .windowResizability(.contentSize)
    }
}

struct ContentView: View {
    @StateObject private var c = MirrorController()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {

            GroupBox("Perangkat") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("HP", selection: $c.selected) {
                            if c.devices.isEmpty { Text("Tidak ada perangkat").tag("") }
                            ForEach(c.devices) { d in
                                Text("\(d.model) • \(d.isWireless ? "Wi-Fi" : "USB") • \(d.state)").tag(d.id)
                            }
                        }
                        Button("Refresh") { Task { await c.refresh() } }
                    }
                    Text("Aktifkan Developer options → USB debugging di HP, lalu setujui prompt di layar HP.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(6)
            }

            GroupBox("Koneksi Wi-Fi (tanpa kabel)") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button("Pindai Otomatis") { Task { await c.discover() } }
                            .disabled(c.discovering)
                        if c.discovering { ProgressView().controlSize(.small) }
                        Spacer()
                    }
                    HStack {
                        Button("Pindah USB → Wi-Fi") { Task { await c.switchToWifi() } }
                        TextField("IP:PORT connect", text: $c.wifiAddress).frame(width: 150)
                        Button("Connect") { Task { await c.connectWifi() } }
                    }
                    HStack {
                        TextField("IP:PORT pairing", text: $c.pairAddress).frame(width: 150)
                        TextField("Kode", text: $c.pairCode).frame(width: 80)
                        Button("Pair") { Task { await c.pair() } }
                    }
                    Text("Wireless debugging (Android 11+): buka 'Pair device with pairing code' → Pindai Otomatis → isi kode → Pair. App akan otomatis connect setelah pairing.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Penting: port pairing ≠ port connect. Kalau gagal, salin 'IP address & Port' dari layar Wireless debugging ke kolom connect.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Saat pertama jalan, izinkan Phone Mirror di System Settings → Privacy & Security → Local Network.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(6)
            }

            GroupBox("Opsi") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Teruskan suara HP ke Mac (Android 11+)", isOn: $c.audio)
                    Toggle("Jaga HP tetap menyala", isOn: $c.stayAwake)
                    Toggle("Matikan layar HP saat mirroring", isOn: $c.screenOff)
                    HStack {
                        Picker("Resolusi maks", selection: $c.maxSize) {
                            Text("720").tag(720)
                            Text("1080").tag(1080)
                            Text("1280").tag(1280)
                            Text("1920").tag(1920)
                            Text("Asli").tag(0)
                        }
                        Picker("Bitrate", selection: $c.bitrate) {
                            ForEach([4, 8, 16, 24], id: \.self) { Text("\($0) Mbps").tag($0) }
                        }
                        Picker("FPS", selection: $c.maxFps) {
                            ForEach([30, 60, 90], id: \.self) { Text("\($0)").tag($0) }
                        }
                    }
                }
                .padding(6)
            }

            HStack {
                Button(c.running ? "Stop" : "Mulai Mirroring") {
                    c.running ? c.stop() : c.start()
                }
                .keyboardShortcut(.return)
                .buttonStyle(.borderedProminent)
                .tint(c.running ? .red : .accentColor)
                .disabled(!c.running && c.selected.isEmpty)
                if c.running { ProgressView().controlSize(.small) }
            }

            GroupBox("Log") {
                ScrollView {
                    Text(c.log)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(height: 110)
            }
        }
        .padding(16)
        .frame(width: 520)
        .task { await c.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            c.stop()
        }
    }
}
