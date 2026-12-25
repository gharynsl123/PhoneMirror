import Foundation
import SwiftUI

struct Device: Identifiable, Hashable {
    let id: String      // serial, atau ip:port
    let state: String   // device / unauthorized / offline
    let model: String
    var isWireless: Bool { id.contains(":") }
    var isReady: Bool { state == "device" }
}

enum Tools {
    static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]

    static func find(_ name: String) -> String? {
        for dir in searchPaths {
            let p = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    static var env: [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["PATH"] = (searchPaths + [e["PATH"] ?? ""]).joined(separator: ":")
        if let adb = find("adb") { e["ADB"] = adb }
        return e
    }

    /// Jalankan tool sampai selesai dan kembalikan output-nya (blocking, panggil dari background).
    static func run(_ tool: String, _ args: [String]) -> String {
        guard let path = find(tool) else {
            return "ERROR: \(tool) tidak ditemukan. Jalankan: brew install scrcpy android-platform-tools\n"
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return "ERROR: \(error.localizedDescription)\n" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

@MainActor
final class MirrorController: ObservableObject {
    @Published var devices: [Device] = []
    @Published var selected: String = ""
    @Published var log: String = ""
    @Published var running = false

    // Opsi mirroring
    @Published var audio = true
    @Published var maxSize = 1280      // 0 = resolusi asli
    @Published var bitrate = 8         // Mbps
    @Published var maxFps = 60
    @Published var stayAwake = true
    @Published var screenOff = false

    // Wi-Fi
    @Published var wifiAddress = ""    // IP:port untuk connect (port wireless debugging, BUKAN port pairing)
    @Published var pairAddress = ""    // IP:port dari dialog "Pair device with pairing code"
    @Published var pairCode = ""
    @Published var discovering = false

    private var process: Process?

    func append(_ text: String) {
        log += text
        if !text.hasSuffix("\n") { log += "\n" }
    }

    private func bg(_ tool: String, _ args: [String]) async -> String {
        await Task.detached { Tools.run(tool, args) }.value
    }

    private func logCommand(_ tool: String, _ args: [String]) {
        append("$ \(tool) \(args.joined(separator: " "))")
    }

    // MARK: - Perangkat

    func refresh() async {
        let out = await bg("adb", ["devices", "-l"])
        if out.hasPrefix("ERROR:") {
            append(out)
            devices = []
            return
        }
        var list: [Device] = []
        for line in out.split(separator: "\n") {
            if line.hasPrefix("List") || line.hasPrefix("*") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 2 else { continue }
            let model = parts.first(where: { $0.hasPrefix("model:") }).map { String($0.dropFirst(6)) } ?? "Android"
            list.append(Device(id: parts[0], state: parts[1], model: model))
        }
        devices = list
        if !list.contains(where: { $0.id == selected }) {
            selected = list.first(where: { $0.isReady })?.id ?? ""
        }
    }

    // MARK: - mDNS (adb wireless debugging)

    private struct Endpoints {
        var pairing: String?
        var connect: String?
    }

    /// Token berupa host:port (IPv4/hostname atau [IPv6]).
    private func isHostPort(_ s: String) -> Bool {
        if s.hasPrefix("[") { return s.contains("]:") }
        let parts = s.split(separator: ":")
        guard parts.count == 2, !parts[0].isEmpty, let port = Int(parts[1]), port > 0 else { return false }
        return true
    }

    /// Parse output `adb mdns services`.
    /// Contoh:
    ///   adb-XXXX._adb-tls-connect._tcp.   192.168.1.20:37123
    ///   adb-XXXX._adb-tls-pairing._tcp.   192.168.1.20:41235
    private func parseMdns(_ out: String) -> Endpoints {
        var e = Endpoints()
        for line in out.split(separator: "\n") {
            let s = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty || s.hasPrefix("List") { continue }
            let tokens = s.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let addr = tokens.last(where: { isHostPort($0) }) else { continue }
            if s.contains("_adb-tls-pairing") {
                e.pairing = addr
            } else if s.contains("_adb-tls-connect") {
                e.connect = addr
            }
        }
        return e
    }

    /// Cari endpoint pairing/connect lewat mDNS lalu isi otomatis kolomnya.
    /// Untuk pairing: buka dulu dialog "Pair device with pairing code" di HP.
    func discover() async {
        guard !discovering else { return }
        discovering = true
        defer { discovering = false }

        let out = await bg("adb", ["mdns", "services"])
        let e = parseMdns(out)

        if let p = e.pairing { pairAddress = p }
        if let c = e.connect { wifiAddress = c }

        if let p = e.pairing, let c = e.connect {
            append("Ditemukan: pairing \(p), connect \(c).")
        } else if let p = e.pairing {
            append("Ditemukan endpoint pairing \(p). Masukkan kode pairing dari HP lalu tekan Pair.")
        } else if let c = e.connect {
            append("Ditemukan endpoint connect \(c). Tekan Connect.")
        } else {
            append("Tidak ada layanan ADB ditemukan lewat mDNS.")
            append("Pastikan: Wireless debugging ON, HP & Mac satu jaringan, dan dialog pairing sedang terbuka.")
            append(out)
        }
    }

    // MARK: - Wi-Fi

    /// Ambil IP Wi-Fi HP dari output `ip route` (utamakan interface wlan*).
    private func wifiIP(from route: String) -> String? {
        var fallback: String?
        for line in route.split(separator: "\n") {
            let s = String(line)
            let tokens = s.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let i = tokens.firstIndex(of: "src"), i + 1 < tokens.count else { continue }
            let ip = tokens[i + 1]
            if s.contains("wlan") { return ip }
            if fallback == nil { fallback = ip }
        }
        return fallback
    }

    /// Pindahkan koneksi USB ke Wi-Fi (legacy `adb tcpip 5555`).
    func switchToWifi() async {
        guard !selected.isEmpty else { append("Pilih perangkat USB dulu."); return }

        let route = await bg("adb", ["-s", selected, "shell", "ip", "route"])
        guard let ip = wifiIP(from: route) else {
            append("Tidak menemukan IP Wi-Fi HP.")
            append("Pastikan Wi-Fi HP aktif dan tersambung ke jaringan yang sama dengan Mac.")
            return
        }
        append("IP Wi-Fi HP: \(ip)")

        logCommand("adb", ["-s", selected, "tcpip", "5555"])
        let tcpip = await bg("adb", ["-s", selected, "tcpip", "5555"])
        append(tcpip)
        if tcpip.lowercased().contains("error") {
            append("Perintah 'adb tcpip' gagal. Pakai metode pairing code (Wireless debugging).")
            return
        }

        let target = "\(ip):5555"
        wifiAddress = target

        // adbd butuh waktu restart; coba connect beberapa kali.
        for attempt in 1...8 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            logCommand("adb", ["connect", target])
            let out = await bg("adb", ["connect", target])
            append(out)
            if out.lowercased().contains("connected to") && !out.lowercased().contains("failed") {
                await refresh()
                append("Selesai. Kabel USB sekarang boleh dicabut.")
                return
            }
            if attempt == 4 {
                append("Masih mencoba... (kadang butuh ~5-10 detik)")
            }
        }

        await refresh()
        append("Gagal connect ke \(target).")
        append("Cek: HP & Mac satu jaringan, tidak ada AP/client isolation, firewall/VPN, atau coba metode pairing code.")
    }

    func connectWifi() async {
        let addr = wifiAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !addr.isEmpty else { append("Isi alamat Wi-Fi HP dulu (IP:port)."); return }
        guard isHostPort(addr) else {
            append("Format alamat harus IP:port, contoh 192.168.1.20:5555 atau 192.168.1.20:37123.")
            return
        }

        for attempt in 1...3 {
            logCommand("adb", ["connect", addr])
            let out = await bg("adb", ["connect", addr])
            append(out)
            let ok = out.lowercased().contains("connected to") && !out.lowercased().contains("failed")
            await refresh()
            if ok { return }
            if attempt < 3 { try? await Task.sleep(nanoseconds: 1_000_000_000) }
        }

        append("Gagal connect ke \(addr).")
        append("Tips: port untuk Connect BERBEDA dari port pairing. Lihat 'IP address & Port' di layar Wireless debugging.")
    }

    /// Pairing Wi-Fi tanpa kabel (Android 11+).
    /// Setelah pairing berhasil, app otomatis mencari port connect lewat mDNS.
    func pair() async {
        let addr = pairAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = pairCode.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !addr.isEmpty else {
            append("Isi alamat pairing (IP:port dari dialog 'Pair device with pairing code').")
            return
        }
        guard !code.isEmpty else { append("Isi kode pairing 6 digit dari HP."); return }
        guard isHostPort(addr) else {
            append("Format alamat pairing harus IP:port, contoh 192.168.1.20:41235.")
            return
        }

        logCommand("adb", ["pair", addr, code])
        let out = await bg("adb", ["pair", addr, code])
        append(out)

        let ok = out.lowercased().contains("successfully paired") || out.lowercased().contains("already paired")
        guard ok else {
            append("Pairing gagal. Pastikan alamat memakai port dari dialog pairing (bukan port connect) dan dialog masih terbuka.")
            return
        }

        pairCode = ""
        append("Pairing berhasil. Mencari port connect...")

        // Port connect biasanya muncul di mDNS tepat setelah pairing.
        for _ in 1...6 {
            let mdns = await bg("adb", ["mdns", "services"])
            if let c = parseMdns(mdns).connect {
                wifiAddress = c
                append("Port connect ditemukan: \(c)")
                await connectWifi()
                return
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }

        await refresh()
        append("Pairing berhasil, tapi port connect belum terdeteksi otomatis.")
        append("Buka 'Wireless debugging' di HP, salin 'IP address & Port' (BUKAN port pairing), tempel di kolom Connect, lalu tekan Connect.")
    }

    // MARK: - Mirroring

    func start() {
        guard !running else { return }
        guard !selected.isEmpty else { append("Belum ada perangkat yang dipilih."); return }

        if let d = devices.first(where: { $0.id == selected }), !d.isReady {
            append("Perangkat \(selected) berstatus '\(d.state)'.")
            if d.state == "unauthorized" {
                append("Buka layar HP, lalu setujui prompt 'Allow USB debugging'.")
            } else {
                append("Coba Refresh / Connect ulang dulu.")
            }
            return
        }

        guard let scrcpy = Tools.find("scrcpy") else {
            append("scrcpy belum terpasang. Jalankan: brew install scrcpy android-platform-tools")
            return
        }

        var args = ["-s", selected, "--window-title=Phone Mirror"]
        if audio { args.append("--audio-source=output") } else { args.append("--no-audio") }
        if maxSize > 0 { args.append("--max-size=\(maxSize)") }
        args.append("--video-bit-rate=\(bitrate)M")
        args.append("--max-fps=\(maxFps)")
        if stayAwake { args.append("--stay-awake") }
        if screenOff { args.append("--turn-screen-off") }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: scrcpy)
        p.arguments = args
        p.environment = Tools.env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            Task { @MainActor in self?.append(text) }
        }
        p.terminationHandler = { [weak self] _ in
            pipe.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor in
                self?.running = false
                self?.append("Mirroring berhenti.")
            }
        }
        do {
            try p.run()
            process = p
            running = true
            append("Mirroring dimulai: \(selected)")
            if audio { append("Audio diaktifkan (butuh Android 11+).") }
        } catch {
            append("Gagal menjalankan scrcpy: \(error.localizedDescription)")
        }
    }

    func stop() {
        process?.terminate()
        process = nil
    }
}
